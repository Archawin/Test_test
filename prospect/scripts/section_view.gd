extends Control
## Draws the cross-section (synthetic seismic or revealed geology), the
## surface with rigs, wells, and handles tapping to choose a well location.

signal target_changed
signal drill_finished(pts: PackedVector2Array)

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
# High-contrast log colours: fluids must jump out against rock and seismic.
const LOG_SHALE := Color("a3a8ad")
const LOG_WATER := Color("1f6bff")
const LOG_OIL := Color("00e05a")
const LOG_GAS := Color("ff1f3d")
const LOG_COAL := Color("000000")
const LOG_SOURCE := Color("5a3a24")
const LOG_LIME := Color("e9f1f5")
const LOG_BASE := Color("7a5a7a")
const LOG_COLS := [LOG_SHALE, LOG_WATER, LOG_SOURCE, LOG_LIME, LOG_BASE, LOG_COAL]

var basin: Basin
var reveal := false
var show_geology := false
var target := Vector2(-1, -1)  # TD in cell coordinates (col, row)
var surface_col := -1.0
var wells: Array = []          # {pts, fluid}
var drilling: PackedVector2Array = PackedVector2Array()
var drill_progress := 0.0
var _drag_rig := false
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
	target = Vector2(-1, -1)
	surface_col = -1.0
	wells.clear()
	drilling = PackedVector2Array()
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


func cell_to_px(p: Vector2) -> Vector2:
	return Vector2(col_to_x(p.x - 0.5), row_to_y(p.y))


func has_target() -> bool:
	return target.x >= 0.0


func is_drilling() -> bool:
	return not drilling.is_empty()


func planned_path() -> PackedVector2Array:
	return Basin.well_path(surface_col, target)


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

func start_drill() -> void:
	drilling = planned_path()
	drill_progress = 0.0
	var tw := create_tween()
	tw.tween_property(self, "drill_progress", 1.0, 1.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(func():
		var pts := drilling
		drilling = PackedVector2Array()
		drill_finished.emit(pts))


func add_well(pts: PackedVector2Array, fluid: String) -> void:
	wells.append({pts = pts, fluid = fluid})
	target = Vector2(-1, -1)
	surface_col = -1.0
	queue_redraw()


func _process(_d: float) -> void:
	if is_drilling():
		queue_redraw()


## Tap or drag in the section: set the target (TD). Drag the rig along the
## surface strip: move the surface location to deviate the well.
func _gui_input(event: InputEvent) -> void:
	if basin == null or reveal or is_drilling():
		return
	var pos := Vector2.ZERO
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if not event.pressed:
			return
		pos = event.position
		_drag_rig = pos.y < SKY_H and has_target()
	elif event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
		pos = event.position
	else:
		return
	var r := section_rect()
	var col := clampf((pos.x - r.position.x) / r.size.x * Basin.W, 1.0, Basin.W - 2.0)
	if _drag_rig:
		var lim := Basin.max_offset(target.y)
		surface_col = clampf(col, target.x - lim, target.x + lim)
	else:
		var row := clampf((pos.y - r.position.y) / r.size.y * Basin.H, 4.0, Basin.H - 0.5)
		var deviated := has_target() and absf(surface_col - target.x) >= 0.5
		target = Vector2(col, row)
		if not deviated:
			surface_col = col
		else:
			var lim := Basin.max_offset(row)
			surface_col = clampf(surface_col, col - lim, col + lim)
	target_changed.emit()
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
		var c := C_GAS if wl.fluid == "Gas" else (C_OIL if wl.fluid == "Oil" else Color("8a8f94"))
		_draw_well(wl.pts, 1.0, c, wl.fluid if wl.fluid != "" else "Dry")
	if is_drilling():
		_draw_well(drilling, drill_progress, C_ACCENT, "Drilling")
	elif has_target() and not reveal:
		_draw_plan()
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


## Point at fraction t of a path's length (in cell coordinates).
func _along(pts: PackedVector2Array, t: float) -> Array:
	var total := 0.0
	for i in range(1, pts.size()):
		total += cell_to_px(pts[i]).distance_to(cell_to_px(pts[i - 1]))
	var want := total * t
	var out := PackedVector2Array([pts[0]])
	for i in range(1, pts.size()):
		var seg := cell_to_px(pts[i]).distance_to(cell_to_px(pts[i - 1]))
		if want <= seg:
			out.append(pts[i - 1].lerp(pts[i], want / maxf(seg, 0.001)))
			return [out, out[-1]]
		want -= seg
		out.append(pts[i])
	return [out, pts[-1]]


func _draw_plan() -> void:
	var pts := planned_path()
	for i in range(1, pts.size()):
		var a := cell_to_px(pts[i - 1])
		var b := cell_to_px(pts[i])
		var n := int(a.distance_to(b) / 16.0) + 1
		for k in n:
			draw_line(a.lerp(b, float(k) / n), a.lerp(b, (k + 0.55) / n), C_ACCENT, 2.5)
	var t := cell_to_px(target)
	draw_arc(t, 8.0, 0, TAU, 24, C_ACCENT, 2.5)
	draw_line(t - Vector2(12, 0), t + Vector2(12, 0), C_ACCENT, 1.5)
	draw_line(t - Vector2(0, 12), t + Vector2(0, 12), C_ACCENT, 1.5)
	var sx := col_to_x(surface_col - 0.5)
	_draw_rig(sx, C_ACCENT)
	if absf(surface_col - target.x) >= 0.5:
		draw_line(Vector2(sx - 22, SKY_H - 22), Vector2(sx - 30, SKY_H - 18), C_ACCENT, 2.0)
		draw_line(Vector2(sx + 22, SKY_H - 22), Vector2(sx + 30, SKY_H - 18), C_ACCENT, 2.0)
	_label(Vector2(sx, 14), "Drill here?", C_ACCENT, 14, true)


## The bore drawn as a high-contrast log: what the bit saw, cell by cell.
func _draw_well(pts: PackedVector2Array, progress: float, c: Color, text: String) -> void:
	var cut: Array = _along(pts, progress)
	var done: PackedVector2Array = cut[0]
	var px := PackedVector2Array()
	for p in done:
		px.append(cell_to_px(p))
	if px.size() >= 2:
		draw_polyline(px, Color(0.05, 0.05, 0.06), 11.0)
	for i in range(1, done.size()):
		var a := done[i - 1]
		var b := done[i]
		var n := int(ceil((b - a).length() / 0.25)) + 1
		for k in n:
			var p0 := a.lerp(b, float(k) / n)
			var p1 := a.lerp(b, float(k + 1) / n)
			var m := (p0 + p1) * 0.5
			var cell := clampi(int(m.y), 0, Basin.H - 1) * Basin.W + clampi(int(m.x), 0, Basin.W - 1)
			var lc: Color = LOG_COLS[basin.lith[cell]]
			if basin.oil[cell] == Basin.GAS:
				lc = LOG_GAS
			elif basin.oil[cell] == Basin.OIL:
				lc = LOG_OIL
			draw_line(cell_to_px(p0), cell_to_px(p1), lc, 7.0)
	if progress < 1.0 and px.size() >= 1:
		draw_circle(px[-1], 5.0, c)
	var sx := col_to_x(pts[0].x - 0.5)
	_draw_rig(sx, c)
	_label(Vector2(sx, 14), text, c.darkened(0.25), 13, true)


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
