extends Control
## Career run: a small exploration company moving from prospect to prospect.
## Money carries over; going broke ends the run.

const START_CASH := 60.0   # $M
const REGIONS := {
	classic = {name = "Rift & fold belt", cash = 60.0, fee = 2.0, well = 12.0, rig = 4.0, per_km = 2.0, oil = 0.5, gas = 0.3},
	# Gulf of Thailand: ~$3M wells, break-even ~160 Mboe or 0.8 Bcf (~$18.75/boe net).
	got = {name = "Gulf of Thailand", cash = 20.0, fee = 0.5, well = 3.0, rig = 1.2, per_km = 0.5, oil = 18.75, gas = 18.75},
}

const BG := Color("10292b")
const PANEL := Color("173d3f")
const INK := Color("eef3ee")
const MUTED := Color("9fb5b1")
const ACCENT := Color("ff6b3d")
const OIL := Color("2fbf5b")
const BAD := Color("e2553f")

var region := "classic"
var DATA_FEE := 2.0      # $M per prospect (seismic licence)
var WELL_COST := 12.0    # $M for a typical 4 km vertical well
var RIG_COST := 4.0      # $M fixed per well
var PER_KM := 2.0        # $M per km drilled (measured depth)
var last_cost := 0.0
var OIL_VALUE := 0.5     # $M net per MMbbl of oil
var GAS_VALUE := 0.3     # $M net per MMboe of gas
var value_here := 0.0
var cash := START_CASH
var total_oil := 0.0
var prospect_n := 0
var best := 0.0
var run_seed := 0
var basin: Basin
var wells_here := 0
var found_here := 0.0
var spent_here := 0.0
var dry_streak := 0      # consecutive dry holes; 3 and the board fires you
const MAX_DRY := 3

var f_reg: Font
var f_semi: Font
var f_bold: Font

var view
var timeline
var lbl_cash: Label
var lbl_oil: Label
var lbl_prospect: Label
var lbl_hint: Label
var lbl_facts: Label
var btn_drill: Button
var btn_finish: Button
var btn_seismic: Button
var btn_geology: Button
var overlay: Control
var card_title: Label
var card_body: Label
var card_stats: Label
var card_btn: Button
var card_btn2: Button
var _card_action2: Callable
var _card_action: Callable

var _shot_dir := ""
var _start_at := 1
var _region_arg := ""


func _ready() -> void:
	f_reg = load("res://fonts/Barlow-Regular.ttf")
	f_semi = load("res://fonts/Barlow-SemiBold.ttf")
	f_bold = load("res://fonts/Barlow-Bold.ttf")
	theme = _make_theme()
	_build_ui()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			_shot_dir = a.substr(8)
		if a.begins_with("--region="):
			_region_arg = a.substr(9)
		if a.begins_with("--block="):
			Basin.force_block = a.substr(8)
		if a.begins_with("--prospect="):
			_start_at = int(a.substr(11))
	run_seed = 1000 if _shot_dir != "" else int(Time.get_unix_time_from_system()) % 100000
	_new_run()
	if _shot_dir != "":
		_run_shots()


# ---------------------------------------------------------------- UI build

func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font = f_reg
	t.default_font_size = 17
	t.set_color("font_color", "Label", INK)
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = {normal = ACCENT, hover = ACCENT.lightened(0.08), pressed = ACCENT.darkened(0.15),
			disabled = Color("3c5a5b"), focus = ACCENT}[state]
		sb.set_corner_radius_all(14)
		sb.content_margin_left = 18
		sb.content_margin_right = 18
		sb.content_margin_top = 12
		sb.content_margin_bottom = 12
		if state == "focus":
			sb.draw_center = false
			sb.border_color = Color.WHITE
			sb.set_border_width_all(2)
		t.set_stylebox(state, "Button", sb)
	t.set_font("font", "Button", f_bold)
	t.set_font_size("font_size", "Button", 18)
	t.set_color("font_color", "Button", Color.WHITE)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color("8fa9a6"))
	return t


func _ghost(b: Button) -> void:
	for state in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = PANEL if state != "pressed" else PANEL.lightened(0.1)
		sb.border_color = Color("3f6b6c")
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(14)
		sb.content_margin_left = 16
		sb.content_margin_right = 16
		sb.content_margin_top = 12
		sb.content_margin_bottom = 12
		b.add_theme_stylebox_override(state, sb)


func _label(text: String, font: Font, size: int, color := INK) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)

	# Header.
	var head := MarginContainer.new()
	for side in ["left", "right"]:
		head.add_theme_constant_override("margin_" + side, 14)
	head.add_theme_constant_override("margin_top", 12)
	head.add_theme_constant_override("margin_bottom", 8)
	root.add_child(head)
	var hrow := HBoxContainer.new()
	head.add_child(hrow)
	var titlebox := VBoxContainer.new()
	titlebox.add_theme_constant_override("separation", -4)
	titlebox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hrow.add_child(titlebox)
	titlebox.add_child(_label("Prospect", f_bold, 28))
	lbl_prospect = _label("", f_semi, 16, MUTED)
	titlebox.add_child(lbl_prospect)
	var stats := HBoxContainer.new()
	stats.add_theme_constant_override("separation", 16)
	hrow.add_child(stats)
	lbl_cash = _stat(stats, "Cash")
	lbl_oil = _stat(stats, "Found")

	# Section view.
	view = Control.new()
	view.set_script(load("res://scripts/section_view.gd"))
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.custom_minimum_size = Vector2(0, 400)
	view.font = f_semi
	view.font_bold = f_bold
	root.add_child(view)
	view.target_changed.connect(_on_target)
	view.drill_finished.connect(_on_drilled)

	# Lower panel.
	var low := PanelContainer.new()
	var lsb := StyleBoxFlat.new()
	lsb.bg_color = PANEL
	lsb.content_margin_left = 14
	lsb.content_margin_right = 14
	lsb.content_margin_top = 10
	lsb.content_margin_bottom = 16
	low.add_theme_stylebox_override("panel", lsb)
	root.add_child(low)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 6)
	low.add_child(lv)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	lv.add_child(tabs)
	btn_seismic = Button.new()
	btn_seismic.text = "Seismic"
	btn_geology = Button.new()
	btn_geology.text = "Geology"
	for b in [btn_seismic, btn_geology]:
		_ghost(b)
		b.add_theme_font_size_override("font_size", 16)
		b.custom_minimum_size = Vector2(0, 44)
		tabs.add_child(b)
	btn_seismic.pressed.connect(_set_mode.bind(false))
	btn_geology.pressed.connect(_set_mode.bind(true))
	lbl_hint = _label("", f_semi, 14, MUTED)
	lbl_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lbl_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tabs.add_child(lbl_hint)

	lv.add_child(_label("Basin history", f_bold, 16))
	timeline = Control.new()
	timeline.set_script(load("res://scripts/timeline.gd"))
	timeline.font = f_reg
	timeline.font_bold = f_semi
	lv.add_child(timeline)
	lbl_facts = _label("", f_reg, 14, MUTED)
	lbl_facts.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lv.add_child(lbl_facts)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	lv.add_child(actions)
	btn_finish = Button.new()
	_ghost(btn_finish)
	btn_finish.custom_minimum_size = Vector2(110, 52)
	btn_finish.pressed.connect(_finish_prospect)
	actions.add_child(btn_finish)
	btn_drill = Button.new()
	btn_drill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_drill.custom_minimum_size = Vector2(0, 52)
	btn_drill.pressed.connect(_drill)
	actions.add_child(btn_drill)

	_build_card()


func _set_mode(geo: bool) -> void:
	view.show_geology = geo
	view.queue_redraw()
	_update()


func _stat(parent: Control, name: String) -> Label:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", -4)
	parent.add_child(box)
	box.add_child(_label(name, f_semi, 14, MUTED))
	var v := _label("", f_bold, 23)
	box.add_child(v)
	return v


func _build_card() -> void:
	overlay = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.visible = false
	add_child(overlay)
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.08, 0.09, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(dim)
	var center := MarginContainer.new()
	center.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	center.anchor_top = 1.0
	center.grow_vertical = Control.GROW_DIRECTION_BEGIN
	for side in ["left", "right", "bottom"]:
		center.add_theme_constant_override("margin_" + side, 16)
	overlay.add_child(center)
	var card := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("f6f3ea")
	sb.set_corner_radius_all(22)
	sb.content_margin_left = 26
	sb.content_margin_right = 26
	sb.content_margin_top = 24
	sb.content_margin_bottom = 24
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 18
	card.add_theme_stylebox_override("panel", sb)
	center.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	card.add_child(v)
	card_title = _label("", f_bold, 30, Color("14302f"))
	v.add_child(card_title)
	card_body = _label("", f_reg, 17, Color("2c3b3a"))
	card_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(card_body)
	card_stats = _label("", f_semi, 17, Color("14302f"))
	card_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(card_stats)
	card_btn = Button.new()
	card_btn.custom_minimum_size = Vector2(0, 52)
	card_btn.pressed.connect(_on_card_btn)
	v.add_child(card_btn)
	card_btn2 = Button.new()
	card_btn2.custom_minimum_size = Vector2(0, 52)
	card_btn2.pressed.connect(_on_card_btn2)
	card_btn2.visible = false
	v.add_child(card_btn2)


func _on_card_btn() -> void:
	overlay.visible = false
	if _card_action.is_valid():
		_card_action.call()


func _on_card_btn2() -> void:
	overlay.visible = false
	if _card_action2.is_valid():
		_card_action2.call()


func _show_card(title: String, title_color: Color, body: String, stats: String, button: String, action: Callable) -> void:
	card_title.text = title
	card_title.add_theme_color_override("font_color", title_color)
	card_body.text = body
	card_stats.text = stats
	card_stats.visible = stats != ""
	card_btn.text = button
	_card_action = action
	card_btn2.visible = false
	overlay.visible = true


# ---------------------------------------------------------------- game flow

func _new_run() -> void:
	if _region_arg != "":
		_start_region(_region_arg)
		_region_arg = ""
		return
	_show_card("Start a company", Color("14302f"),
		"Pick the basin you'll explore. Rift & fold belt: big folds, few faults, erosion, oil. Gulf of Thailand: a hot, densely faulted rift with stacked thin channel sands, coals, and gas as well as oil. Wells are cheaper, fields are smaller.",
		"", "Rift & fold belt", _start_region.bind("classic"))
	card_btn2.text = "Gulf of Thailand"
	_card_action2 = _start_region.bind("got")
	card_btn2.visible = true
	_update()


func _start_region(r: String) -> void:
	region = r
	var cfg: Dictionary = REGIONS[r]
	DATA_FEE = cfg.fee
	WELL_COST = cfg.well
	RIG_COST = cfg.rig
	PER_KM = cfg.per_km
	OIL_VALUE = cfg.oil
	GAS_VALUE = cfg.gas
	cash = cfg.cash
	total_oil = 0.0
	prospect_n = _start_at - 1
	_start_at = 1
	best = 0.0
	dry_streak = 0
	_next_prospect()


func _next_prospect() -> void:
	if cash < DATA_FEE + _min_well():
		_game_over()
		return
	prospect_n += 1
	cash -= DATA_FEE
	wells_here = 0
	found_here = 0.0
	value_here = 0.0
	spent_here = DATA_FEE
	# Pick a seed that makes a fair, interesting puzzle (some dry-run prospects
	# with nothing to find are allowed, so passing is a real decision).
	var pick := RandomNumberGenerator.new()
	pick.seed = run_seed * 131 + prospect_n
	var allow_barren := pick.randf() < 0.12
	var lvl := mini(prospect_n, 5)
	for tries in 12:
		var b := Basin.new()
		b.generate(run_seed * 1000 + prospect_n * 37 + tries, lvl, region)
		var sc := b.puzzle_score()
		if sc >= 1.0 or (allow_barren and sc > 0.0 and lvl > 1) or tries == 11:
			basin = b
			break
	view.set_basin(basin)
	timeline.set_basin(basin)
	if region == "got":
		lbl_facts.text = ("Hot basin: oil window from %s m, gas window from %s m. Source: %s. Stacked thin channel sands; coals are bright on seismic too. Faults seal where shale gouge is high. Wells $%.1fM + $%.2fM/km · nets $%.2f/boe oil, $%.2f/Mcf gas."
			% [_fmt(basin.oil_window_row * Basin.DZ), _fmt(basin.gas_window_row * Basin.DZ), basin.source_quality(), RIG_COST, PER_KM, OIL_VALUE, GAS_VALUE / Basin.MCF_PER_BOE])
	else:
		lbl_facts.text = ("Oil window today: %s m and deeper. Source rock: %s. No wells yet: your first well is your first look at the rocks. Faults seal where shale gouge is high. Wells $%.0fM + $%.0fM/km · oil nets $%.1fM/MMbbl."
			% [_fmt(basin.oil_window_row * Basin.DZ), basin.source_quality(), RIG_COST, PER_KM, OIL_VALUE])
	_update()


func _on_target() -> void:
	_update()


func _money(v: float) -> String:
	return ("$%.1fM" % v) if absf(v) < 10.0 else ("$%dM" % int(round(v)))


func _min_well() -> float:
	return RIG_COST + PER_KM * 2.0


func _plan_cost() -> float:
	if not view.has_target():
		return WELL_COST
	return RIG_COST + PER_KM * Basin.md_m(view.planned_path()) / 1000.0


func _drill() -> void:
	if not view.has_target() or view.is_drilling():
		return
	var cost := _plan_cost()
	if cash < cost:
		return
	last_cost = cost
	cash -= cost
	spent_here += cost
	wells_here += 1
	view.start_drill()
	_update()


func _on_drilled(pts: PackedVector2Array) -> void:
	var res := basin.drill(Basin.path_cells(pts))
	view.add_well(pts, res.fluid)
	dry_streak = 0 if res.discovery else dry_streak + 1
	if dry_streak >= MAX_DRY:
		_fired(res.reason)
		return
	if res.discovery and not res.repeat:
		var value: float = (res.mmbbl - res.gas) * OIL_VALUE + res.gas * GAS_VALUE
		cash += value
		value_here += value
		found_here += res.mmbbl
		total_oil += res.mmbbl
		best = maxf(best, res.mmbbl)
		var parts := []
		for p in res.pools:
			parts.append("%s in a %s (%s)" % [basin.fluid_text(p), p.kind.to_lower(), basin.pool_vol_text(p)])
		var stacked := " Stacked pay: %d reservoirs." % res.pools.size() if res.pools.size() > 1 else ""
		_show_card("Discovery", Color("17803d"),
			"; ".join(parts) + "." + stacked,
			"%s  ·  +%s" % [Basin.fmt_boe(res.mmbbl), _money(value)], "Keep exploring", Callable())
	elif res.discovery:
		_show_card("Same field", Color("6b5a1d"),
			"This well hit a field you already found. Good appraisal, but no new oil.",
			"−$%.1fM" % last_cost, "Keep exploring", Callable())
	else:
		var warn := "" if dry_streak < MAX_DRY - 1 else "\n\nThat's %d dry holes in a row. One more and the board fires you." % dry_streak
		_show_card("Dry hole", BAD, res.reason + warn, "−$%.1fM  ·  dry holes in a row %d/%d" % [last_cost, dry_streak, MAX_DRY], "Keep exploring", Callable())
	_update()


func _finish_prospect() -> void:
	if view.is_drilling():
		return
	view.set_reveal(true)
	var missed := 0.0
	for p in basin.pools:
		if p.charged and not p.found:
			missed += basin.pool_mmbbl(p)
	var body := ""
	if wells_here == 0:
		body = "You passed. " + ("Good call: nothing here was charged." if missed == 0 else "%s was waiting in the basin." % Basin.fmt_boe(missed))
	elif missed > 0:
		body = "Left in the ground: %s." % Basin.fmt_boe(missed)
	else:
		body = "You found every accumulation in this basin."
	var net := value_here - spent_here
	_show_card("Prospect %d closed" % prospect_n, Color("14302f"), body,
		"Wells %d  ·  Found %s  ·  Net %s%s" % [wells_here, Basin.fmt_boe(found_here), "+" if net >= 0 else "−", _money(absf(net))],
		"See the geology", _after_reveal)
	_update()


func _after_reveal() -> void:
	_update()


func _game_over() -> void:
	view.set_reveal(true)
	_show_card("Out of money", BAD,
		"Your company can't fund another well. The run is over.",
		"Prospects explored %d  ·  Found %s  ·  Best well %s" % [prospect_n, Basin.fmt_boe(total_oil), Basin.fmt_boe(best)],
		"Start a new company", _restart)


func _fired(reason: String) -> void:
	view.set_reveal(true)
	_show_card("You're fired!", BAD,
		"Three dry holes in a row. The board has lost confidence in your exploration program.\n\nLast well: " + reason,
		"Prospects explored %d  ·  Found %s  ·  Best well %s" % [prospect_n, Basin.fmt_boe(total_oil), Basin.fmt_boe(best)],
		"Start a new company", _restart)
	_update()


func _restart() -> void:
	run_seed += 1
	_new_run()


func _update() -> void:
	lbl_cash.text = _money(cash)
	lbl_cash.add_theme_color_override("font_color", INK if cash >= _min_well() else BAD)
	lbl_oil.text = Basin.fmt_boe(total_oil)
	lbl_prospect.text = "%s · prospect %d · level %d" % [REGIONS[region].name, prospect_n, basin.level if basin else 1]
	if dry_streak > 0:
		lbl_prospect.text += " · dry %d/%d" % [dry_streak, MAX_DRY]
	lbl_prospect.add_theme_color_override("font_color", BAD if dry_streak >= MAX_DRY - 1 else MUTED)
	var revealed: bool = view.reveal
	btn_geology.disabled = not revealed
	btn_seismic.modulate = Color.WHITE if not view.show_geology else Color(1, 1, 1, 0.6)
	btn_geology.modulate = Color.WHITE if view.show_geology else Color(1, 1, 1, 0.6)
	if revealed:
		lbl_hint.text = "Green oil · red gas · violet too late"
		btn_drill.text = "Next prospect"
		btn_drill.disabled = false
		if btn_drill.pressed.is_connected(_drill):
			btn_drill.pressed.disconnect(_drill)
			btn_drill.pressed.connect(_next_prospect)
		btn_finish.visible = false
	else:
		if btn_drill.pressed.is_connected(_next_prospect):
			btn_drill.pressed.disconnect(_next_prospect)
			btn_drill.pressed.connect(_drill)
		btn_finish.visible = true
		btn_finish.text = "Pass" if wells_here == 0 else "Done here"
		if not view.has_target():
			lbl_hint.text = "Tap to set TD · drag the rig to deviate"
			btn_drill.text = "Drill"
			btn_drill.disabled = true
		else:
			var pts: PackedVector2Array = view.planned_path()
			var cost := _plan_cost()
			var inc := Basin.inclination_deg(pts)
			lbl_hint.text = ("TD %s m · %s · MD %.1f km" % [_fmt(view.target.y * Basin.DZ),
				"vertical" if inc < 1.0 else "%d° deviated" % int(round(inc)), Basin.md_m(pts) / 1000.0])
			btn_drill.text = "Drill · $%.1fM" % cost
			btn_drill.disabled = cash < cost or view.is_drilling()


func _fmt(m: float) -> String:
	var s := str(int(m))
	if s.length() > 3:
		s = s.substr(0, s.length() - 3) + "," + s.substr(s.length() - 3)
	return s


# ---------------------------------------------------------------- screenshots

func _run_shots() -> void:
	DirAccess.make_dir_recursive_absolute(_shot_dir)
	await _wait(10)
	_shot("01_prospect")
	# Pick a column over the biggest charged pool to show a discovery.
	var target := 60
	var target_row := 40
	var bestn := 0
	for p in basin.pools:
		if p.oil_cells > bestn:
			bestn = p.oil_cells
			target = p.crest % Basin.W
			target_row = p.crest / Basin.W
	var crest_row := float(target_row) + 3.0
	view.target = Vector2(target + 0.5, crest_row)
	var off := minf(8.0, Basin.max_offset(crest_row) - 0.5)
	view.surface_col = clampf(target + 0.5 + (off if target < Basin.W / 2 else -off), 0.5, Basin.W - 0.5)
	view.queue_redraw()
	_update()
	await _wait(4)
	_shot("02_target")
	_drill()
	await get_tree().create_timer(3.0).timeout
	await _wait(4)
	_shot("03_discovery")
	overlay.visible = false
	_finish_prospect()
	await _wait(6)
	overlay.visible = false
	await _wait(4)
	_shot("04_reveal")
	get_tree().quit()


func _wait(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame


func _shot(name: String) -> void:
	var img := get_viewport().get_texture().get_image()
	img.save_png(_shot_dir.path_join(name + ".png"))
