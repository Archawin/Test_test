extends Control
## Draws the cross-section (synthetic seismic or revealed geology), the
## surface with rigs, wells, and handles tapping to choose a well location.

signal target_changed(col: int)
signal drill_finished(col: int)

const SX := 2   # image samples per column
const SZ := 3   # image samples per row
const SKY_H := 58.0
const AXIS_W := 38.0

const C_SHALE := Color("7d847c")
const C_SAND := Color("e7c46b")
const C_SOURCE := Color("3b2f2a")
const C_LIME := Color("a9c3cf")
const C_BASE := Color("5a4658")
const C_OIL := Color("2fbf5b")
const C_LATE := Color("9b6bd6")
const C_GAS := Color("e5484d")
const C_COAL := Color("161616")
const C_PATH := Color("b6d77a")
const C_ACCENT := Color("ff6b3d")
const C_INK := Color("eef3ee")

var basin: Basin
var reveal := false
var show_geology := false
var target_col := -1
var wells: Array = []          # {col, discovery}
var drilling_col := -1
var drill_progress := 0.0
var font: Font
var font_bold: Font

var _seis_tex: ImageTexture
var _geo_tex: ImageTexture


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	resized.connect(queue_redraw)


func set_basin(b: Basin) -> void:
	basin = b
	reveal = false
	show_geology = false
	target_col = -1
	wells.clear()
	drilling_col = -1
	_seis_tex = ImageTexture.create_from_image(_make_seismic())
	_geo_tex = null
	queue_redraw()


func set_reveal(on: bool) -> void:
	reveal = on
	if on and _geo_tex == null:
		_geo_tex = ImageTexture.create_from_image(_make_geology())
	show_geology = on
	queue_redraw()


func section_rect() -> Rect2:
	return Rect2(AXIS_W, SKY_H, size.x - AXIS_W - 8.0, size.y - SKY_H - 22.0)


func col_to_x(col: float) -> float:
	var r := section_rect()
	return r.position.x + (col + 0.5) / Basin.W * r.size.x


func row_to_y(row: float) -> float:
	var r := section_rect()
	return r.position.y + row / Basin.H * r.size.y


# ---------------------------------------------------------------- images

func _impedance(l: int, fluid: int) -> float:
	match l:
		Basin.SAND: return 6.3 if fluid == Basin.GAS else (7.12 if fluid == Basin.OIL else 7.3)
		Basin.COAL: return 4.3
		Basin.SOURCE: return 5.3
		Basin.LIME: return 9.6
		Basin.BASE: return 11.5
	return 6.1


func _make_seismic() -> Image:
	var w := Basin.W * SX
	var h := Basin.H * SZ
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = basin.seed_value * 7 + 1
	# Ricker wavelet.
	var wav := []
	var f := 0.16
	for k in range(-7, 8):
		var a := PI * PI * f * f * k * k
		wav.append((1.0 - 2.0 * a) * exp(-a))
	var noise_prev := PackedFloat32Array()
	noise_prev.resize(h)
	var traces := []
	var peak := 0.0
	for sx in w:
		var x := (sx + 0.5) / SX
		var imp := PackedFloat32Array()
		imp.resize(h)
		for sz in h:
			var z := (sz + 0.5) / SZ
			var l := basin.lith_at(x, z)
			var cell := int(z) * Basin.W + int(x)
			imp[sz] = _impedance(l, basin.oil[cell])
		var refl := PackedFloat32Array()
		refl.resize(h)
		for sz in range(1, h):
			refl[sz] = (imp[sz] - imp[sz - 1]) / (imp[sz] + imp[sz - 1])
		var tr := PackedFloat32Array()
		tr.resize(h)
		for sz in h:
			var s := 0.0
			for k in wav.size():
				var j := sz + k - 7
				if j >= 0 and j < h:
					s += refl[j] * wav[k]
			# Lateral-coherent noise, stronger with depth.
			var n := rng.randf_range(-1.0, 1.0) * (0.012 + 0.02 * sz / h)
			noise_prev[sz] = noise_prev[sz] * 0.6 + n * 0.4
			s += noise_prev[sz]
			tr[sz] = s
			peak = maxf(peak, absf(s))
		traces.append(tr)
	var neg := Color("1d4f9a")
	var mid := Color("f3f1ec")
	var pos := Color("b3202e")
	for sx in w:
		var tr: PackedFloat32Array = traces[sx]
		for sz in h:
			var a := clampf(tr[sz] / (peak * 0.55), -1.0, 1.0)
			var t := pow(absf(a), 0.8)
			var c := mid.lerp(pos if a > 0.0 else neg, t)
			img.set_pixel(sx, sz, c)
	return img


func _make_geology() -> Image:
	var w := Basin.W * SX
	var h := Basin.H * SZ
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var cols := [C_SHALE, C_SAND, C_SOURCE, C_LIME, C_BASE, C_COAL]
	for sx in w:
		var x := (sx + 0.5) / SX
		for sz in h:
			var z := (sz + 0.5) / SZ
			var l := basin.lith_at(x, z)
			var c: Color = cols[l]
			var cell := int(z) * Basin.W + int(x)
			if l == Basin.SAND and basin.lith[cell] == Basin.SAND:
				var pid := basin.pool_of[cell]
				if basin.oil[cell] == Basin.GAS:
					c = C_GAS
				elif basin.oil[cell] == Basin.OIL:
					c = C_OIL
				elif pid >= 0 and basin.pools[pid].late and basin.pools[pid].reached:
					c = c.lerp(C_LATE, 0.55)
				elif basin.path[cell] == 1:
					c = c.lerp(C_PATH, 0.6)
			# Thin bedding texture.
			if (sz % 3) == 0:
				c = c.darkened(0.06)
			img.set_pixel(sx, sz, c)
	return img


# ---------------------------------------------------------------- drilling

func start_drill(col: int) -> void:
	drilling_col = col
	drill_progress = 0.0
	var tw := create_tween()
	tw.tween_property(self, "drill_progress", 1.0, 1.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(func():
		drilling_col = -1
		drill_finished.emit(col))


func add_well(col: int, discovery: bool) -> void:
	wells.append({col = col, discovery = discovery})
	if target_col == col:
		target_col = -1
	queue_redraw()


func _process(_d: float) -> void:
	if drilling_col >= 0:
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if basin == null or reveal or drilling_col >= 0:
		return
	var pressed := false
	var pos := Vector2.ZERO
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		pressed = true
		pos = event.position
	elif event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
		pressed = true
		pos = event.position
	if not pressed:
		return
	var r := section_rect()
	var col := int((pos.x - r.position.x) / r.size.x * Basin.W)
	col = clampi(col, 2, Basin.W - 3)
	for wl in wells:
		if absi(col - wl.col) < 2:
			return
	if col != target_col:
		target_col = col
		target_changed.emit(col)
		queue_redraw()
	accept_event()


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	if basin == null:
		return
	var r := section_rect()
	# Sky and ground strip.
	var top := Color("cfe3e6")
	var bottom := Color("f6efe0")
	draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(size.x, 0), Vector2(size.x, SKY_H), Vector2(0, SKY_H)]),
		PackedColorArray([top, top, bottom, bottom]))
	# Section.
	var tex: Texture2D = _geo_tex if (show_geology and _geo_tex) else _seis_tex
	draw_texture_rect(tex, r, false)
	draw_rect(Rect2(r.position.x, r.position.y - 4, r.size.x, 4), Color("8a7a5c"))
	draw_rect(r, Color(0, 0, 0, 0.35), false, 1.0)
	_draw_axis(r)
	_draw_oil_window(r)
	_draw_tags(r)
	for wl in wells:
		_draw_well(wl.col, 1.0, C_OIL if wl.discovery else C_LATE, "Oil" if wl.discovery else "Dry", true)
	if drilling_col >= 0:
		_draw_well(drilling_col, drill_progress, C_ACCENT, "Drilling", true)
	elif target_col >= 0 and not reveal:
		var x := col_to_x(target_col)
		var y := r.position.y
		while y < r.end.y:
			draw_line(Vector2(x, y), Vector2(x, minf(y + 10, r.end.y)), C_ACCENT, 2.5)
			y += 18
		_draw_rig(x, C_ACCENT)
		_label(Vector2(x, 16), "Drill here?", C_ACCENT, 15, true)
	if reveal:
		_draw_pool_labels()


func _draw_tags(r: Rect2) -> void:
	var placed: Array = []
	for t in basin.tags():
		var x := col_to_x(t.x - 0.5)
		var y := maxf(row_to_y(t.z), r.position.y) + 4.0
		var fault: bool = t.kind == "fault"
		var bg := Color("2b2f33") if fault else (Color("4b3d7a") if t.kind == "block" else Color("8a6d1f"))
		var f: Font = font_bold if font_bold else ThemeDB.fallback_font
		var w := f.get_string_size(t.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		var box := Rect2(x - w * 0.5 - 5, y, w + 10, 18)
		for k in 4:
			var hit := false
			for o in placed:
				if box.grow(1).intersects(o):
					hit = true
			if not hit:
				break
			box.position.y += 21
		placed.append(box)
		draw_rect(box, Color(bg, 0.85))
		draw_string(f, Vector2(box.position.x + 5, box.position.y + 14), t.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)


func _draw_axis(r: Rect2) -> void:
	var km := 0
	while km * 1000.0 <= Basin.H * Basin.DZ:
		var y := row_to_y(km * 1000.0 / Basin.DZ)
		draw_line(Vector2(r.position.x - 6, y), Vector2(r.position.x, y), Color("c9d4cf"), 1.5)
		if km > 0:
			_label(Vector2(r.position.x - 20, y + 5), "%d km" % km, Color("c9d4cf"), 12, false)
		km += 1


func _draw_oil_window(r: Rect2) -> void:
	var y := row_to_y(basin.oil_window_row)
	var x := r.position.x
	while x < r.end.x:
		draw_line(Vector2(x, y), Vector2(minf(x + 8, r.end.x), y), Color(0.12, 0.6, 0.3, 0.9), 2.0)
		x += 14
	_label(Vector2(r.position.x + 40, y - 5), "Oil window", Color("1e7d3e") if not show_geology else Color("d6f5de"), 12, true)


func _draw_rig(x: float, c: Color) -> void:
	var g := SKY_H - 4.0
	var t := g - 34.0
	var legs := [Vector2(x - 11, g), Vector2(x, t), Vector2(x + 11, g)]
	draw_polyline(PackedVector2Array(legs), c, 2.5, true)
	for k in 3:
		var y0 := g - 9.0 * (k + 1)
		var hw := 11.0 * (1.0 - (k + 1) / 3.8)
		draw_line(Vector2(x - hw, y0), Vector2(x + hw, y0), c, 1.5)
	draw_rect(Rect2(x - 15, g - 3, 30, 4), c.darkened(0.3))
	draw_circle(Vector2(x, t), 2.5, c)


func _draw_well(col: int, progress: float, c: Color, text: String, rig: bool) -> void:
	var x := col_to_x(col)
	var r := section_rect()
	var bottom_row := Basin.H * progress
	# Lithology strip beside the bore, from what the bit has seen.
	var cols := [C_SHALE, C_SAND, C_SOURCE, C_LIME, C_BASE, C_COAL]
	for z in int(ceil(bottom_row)):
		var i := z * Basin.W + col
		var lc: Color = cols[basin.lith[i]]
		if basin.oil[i] == Basin.GAS:
			lc = C_GAS
		elif basin.oil[i] == Basin.OIL:
			lc = C_OIL
		var y0 := row_to_y(z)
		var y1 := row_to_y(minf(z + 1, bottom_row))
		draw_rect(Rect2(x + 3, y0, 7, y1 - y0), lc)
	draw_line(Vector2(x, r.position.y - 4), Vector2(x, row_to_y(bottom_row)), Color(0.08, 0.08, 0.08), 3.0)
	if progress < 1.0:
		draw_circle(Vector2(x, row_to_y(bottom_row)), 4.5, c)
	if rig:
		_draw_rig(x, c)
		_label(Vector2(x, 14), text, c.darkened(0.25), 13, true)


func _draw_pool_labels() -> void:
	var boxes: Array = []
	var order := basin.pools.duplicate()
	order.sort_custom(func(a, b): return a.oil_cells * 1000 + a.cells.size() > b.oil_cells * 1000 + b.cells.size())
	var empties := 0
	for p in order:
		if p.cells.size() < 6 or (p.charged and p.oil_cells < 3):
			continue
		var crest: int = p.crest
		var pos := Vector2(col_to_x(crest % Basin.W), row_to_y(crest / Basin.W) - 6)
		var txt := ""
		var fg := Color.WHITE
		var bg := Color.BLACK
		if p.charged:
			var full: bool = p.oil_cells >= p.cells.size()
			var gas: bool = p.gas_cells * 2 >= p.oil_cells
			txt = "%s %d MMboe%s" % ["Gas" if gas else "Oil", int(basin.pool_mmbbl(p)), "" if full else " · underfilled"]
			fg = Color("fff0f0") if gas else Color("eafff0")
			bg = C_GAS.darkened(0.45) if gas else C_OIL.darkened(0.45)
		elif p.late and p.reached:
			txt = "Too late"
			fg = Color("ffe1da")
			bg = C_LATE.darkened(0.35)
		elif p.reached and p.cells.size() >= 10 and empties < 3:
			empties += 1
			txt = "Charge ran out"
			fg = Color("e8f0ff")
			bg = Color("3a5a8a")
		else:
			continue
		var f: Font = font_bold if font_bold else ThemeDB.fallback_font
		var w := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		var r := section_rect()
		var box := Rect2(clampf(pos.x - w * 0.5 - 6, r.position.x + 2, r.end.x - w - 14), pos.y - 18, w + 12, 20)
		var moved := true
		var guard := 0
		while moved and guard < 8:
			moved = false
			guard += 1
			for o in boxes:
				if box.grow(2).intersects(o):
					box.position.y = o.end.y + 3
					moved = true
		if box.end.y > r.end.y:
			continue
		boxes.append(box)
		draw_rect(box, Color(bg, 0.92))
		draw_string(f, Vector2(box.position.x + 6, box.position.y + 15), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, fg)


func _label(pos: Vector2, text: String, c: Color, sz: int, bold: bool) -> void:
	var f: Font = font_bold if bold else font
	if f == null:
		f = ThemeDB.fallback_font
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
	draw_string(f, Vector2(pos.x - w * 0.5, pos.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, c)


func _label_box(pos: Vector2, text: String, c: Color, bg: Color) -> void:
	var f: Font = font_bold if font_bold else ThemeDB.fallback_font
	var sz := 12
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
	var r := section_rect()
	var x := clampf(pos.x - w * 0.5 - 6, r.position.x + 2, r.end.x - w - 14)
	var box := Rect2(x, pos.y - 18, w + 12, 20)
	draw_rect(box, Color(bg, 0.92))
	draw_string(f, Vector2(box.position.x + 6, box.position.y + 15), text, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, c)
