extends Control
## Basin history strip: folds, faults, erosion and peak charge on one time
## axis. Old on the left, today on the right.

const MAX_MA := 70.0
const AXIS_Y := 40.0
const LANE_H := 19.0
const COLORS := {fold = Color("e7c46b"), fault = Color("ff8a65"), unconf = Color("b9a6ff"), charge = Color("2fbf5b")}

var basin: Basin
var font: Font
var font_bold: Font


func _ready() -> void:
	custom_minimum_size = Vector2(0, AXIS_Y + 20.0 + 2 * LANE_H)
	resized.connect(_fit)


func set_basin(b: Basin) -> void:
	basin = b
	_fit()
	queue_redraw()


func _fit() -> void:
	if basin == null or size.x <= 0.0:
		return
	var h := AXIS_Y + 20.0 + maxf(_layout().size(), 1) * LANE_H
	if absf(custom_minimum_size.y - h) > 0.5:
		custom_minimum_size = Vector2(0, h)


func _x(ma: float) -> float:
	return 14.0 + (1.0 - ma / MAX_MA) * (size.x - 28.0)


func _f(bold: bool) -> Font:
	var f: Font = font_bold if bold else font
	return f if f else ThemeDB.fallback_font


## Greedy lanes below the axis so labels never overlap.
func _layout() -> Array:
	var lanes: Array = []   # each: array of [x0, x1]
	var placed := []
	if basin == null:
		return lanes
	for e in basin.events():
		if e.kind == "charge":
			continue
		var text := "%s %d–%d Ma" % [e.text, e.age, e.age2] if e.has("age2") else "%s %d Ma" % [e.text, e.age]
		var w := _f(true).get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		var x := clampf(_x(_mid(e)) - w * 0.5, 2.0, maxf(size.x - w - 2.0, 2.0))
		var lane := 0
		while true:
			if lane >= lanes.size():
				lanes.append([])
			var ok := true
			for span in lanes[lane]:
				if x < span[1] + 8.0 and x + w > span[0] - 8.0:
					ok = false
					break
			if ok:
				break
			lane += 1
		lanes[lane].append([x, x + w])
		placed.append({e = e, text = text, x = x, lane = lane})
	return _pack(lanes, placed)


func _mid(e: Dictionary) -> float:
	return (e.age + e.age2) * 0.5 if e.has("age2") else float(e.age)


func _pack(lanes: Array, placed: Array) -> Array:
	var out := []
	for i in lanes.size():
		out.append([])
	for p in placed:
		out[p.lane].append(p)
	return out


func _draw() -> void:
	if basin == null:
		return
	var y := AXIS_Y
	var axis_c := Color("6f8b88")
	draw_line(Vector2(_x(MAX_MA), y), Vector2(_x(0), y), axis_c, 3.0)
	for ma in [60, 40, 20, 0]:
		var x := _x(ma)
		draw_line(Vector2(x, y - 5), Vector2(x, y + 5), axis_c, 2.0)
		var t := "Today" if ma == 0 else "%d Ma" % ma
		var w := _f(false).get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		draw_string(_f(false), Vector2(clampf(x - w * 0.5, 2.0, size.x - w - 2.0), y - 10), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("9fb5b1"))
	# Peak charge above the axis.
	var cx := _x(basin.age_charge)
	draw_rect(Rect2(cx - 10, y - 9, 20, 18), Color(0.18, 0.75, 0.36, 0.35))
	var ct := "Peak oil charge %d Ma" % basin.age_charge
	var cw := _f(true).get_string_size(ct, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	draw_string(_f(true), Vector2(clampf(cx - cw * 0.5, 2.0, size.x - cw - 2.0), 12), ct, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, COLORS.charge)
	draw_circle(Vector2(cx, y), 7.0, COLORS.charge)
	draw_circle(Vector2(cx, y), 3.0, Color("10292b"))
	# Everything else below, one lane per row.
	var lanes := _layout()
	for lane in lanes.size():
		for p in lanes[lane]:
			var c: Color = COLORS[p.e.kind]
			var ex := _x(_mid(p.e))
			if p.e.has("age2"):
				draw_line(Vector2(_x(p.e.age), y), Vector2(_x(p.e.age2), y), c, 8.0)
			var ty := y + 14.0 + (lane + 1) * LANE_H - 4.0
			draw_line(Vector2(ex, y), Vector2(ex, ty - 13.0), Color(c, 0.5), 1.5)
			draw_circle(Vector2(ex, y), 6.0, c)
			draw_circle(Vector2(ex, y), 2.5, Color("10292b"))
			draw_string(_f(true), Vector2(p.x, ty), p.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, c)
