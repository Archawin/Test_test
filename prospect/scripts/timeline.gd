extends Control
## Basin history strip: when the fold grew, when the fault moved, and when the
## source rock expelled most of its oil. Old on the left, today on the right.

const MAX_MA := 70.0

var basin: Basin
var font: Font
var font_bold: Font


func _ready() -> void:
	custom_minimum_size = Vector2(0, 98)


func set_basin(b: Basin) -> void:
	basin = b
	queue_redraw()


func _x(ma: float) -> float:
	return 16.0 + (1.0 - ma / MAX_MA) * (size.x - 32.0)


func _draw() -> void:
	if basin == null:
		return
	var y := 46.0
	draw_line(Vector2(_x(MAX_MA), y), Vector2(_x(0), y), Color("6f8b88"), 3.0)
	for ma in [60, 40, 20, 0]:
		var x := _x(ma)
		draw_line(Vector2(x, y - 5), Vector2(x, y + 5), Color("6f8b88"), 2.0)
		_text(Vector2(x, y - 10), "Today" if ma == 0 else "%d Ma" % ma, Color("9fb5b1"), 12, false)
	var cx := _x(basin.age_charge)
	draw_rect(Rect2(cx - 10, y - 9, 20, 18), Color(0.18, 0.75, 0.36, 0.35))
	_marker(basin.age_charge, y, 18.0, Color("2fbf5b"), "Peak oil charge %d Ma" % basin.age_charge)
	_marker(basin.age_fold, y, 70.0, Color("e7c46b"), "Fold grew %d Ma" % basin.age_fold)
	_marker(basin.age_fault, y, 92.0, Color("ff8a65"), "Fault moved %d Ma" % basin.age_fault)


func _marker(ma: float, y: float, ty: float, c: Color, text: String) -> void:
	var x := _x(ma)
	draw_line(Vector2(x, y), Vector2(x, ty - 12.0 if ty > y else ty + 4.0), Color(c, 0.6), 1.5)
	draw_circle(Vector2(x, y), 7.0, c)
	draw_circle(Vector2(x, y), 3.0, Color("10292b"))
	_text(Vector2(x, ty), text, c, 13, true)


func _text(pos: Vector2, s: String, c: Color, sz: int, bold: bool) -> void:
	var f: Font = font_bold if bold else font
	if f == null:
		f = ThemeDB.fallback_font
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
	var x := clampf(pos.x - w * 0.5, 2.0, size.x - w - 2.0)
	draw_string(f, Vector2(x, pos.y), s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, c)
