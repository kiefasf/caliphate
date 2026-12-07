extends CanvasLayer
## The right sidebar for deployment, on parchment.
## - Time: the clock and how fast time runs (men take real time to move).
## - Army tab: troop types to place, and the settings of a new or selected group.
## - Formations tab: saved shapes, to deploy men already standing that way.
## The tab on its left edge (or the Tab key) tucks it away.

const Symbols = preload("res://scripts/deploy/symbols.gd")
const Deploy = preload("res://scripts/deploy/deploy.gd")
const Rules = preload("res://scripts/rules/rules.gd")
const Parchment = preload("res://scripts/ui/parchment.gd")
const WIDTH := 320.0
const INK := Color("3b2611")
const RED := Color("8f1d1d")

const HELP := """Click: place, or select a group
Drag: move the map.  Wheel: zoom
Right-click: march the selected group there
Q / E: turn.  Space: pause.  Tab: hide panel
F: back to the army.  M: map symbols on/off
Keep %d m clear between groups."""

var deploy

var _panel_node: PanelContainer
var _tab: Button
var _open := 1.0          # 1 = sidebar fully out, 0 = tucked away (animates between)
var _want_open := true

var _clock: Label
var _speed_buttons: Array = []
var _page_buttons: Array = []
var _army_page: VBoxContainer
var _formations_page: VBoxContainer
var _formation_list: VBoxContainer
var _formations_shown := -1

var _kind_buttons := {}
var _new_box: VBoxContainer
var _count_box: SpinBox
var _ranks_box: SpinBox
var _new_shape: Label
var _sel_box: VBoxContainer
var _sel_title: Label
var _sel_ranks: SpinBox
var _sel_shape: Label
var _sel_state: Label
var _message: Label
var _status: Label
var _cursor_panel: PanelContainer
var _cursor_label: Label


func _ready() -> void:
	_panel_node = _panel()
	_panel_node.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	_panel_node.offset_left = -WIDTH
	_panel_node.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_panel_node)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_panel_node.add_child(scroll)
	var box := _vbox(8)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)

	var title := _label("Deploy your army", 30)
	title.add_theme_font_override("font", Parchment.TITLE_FONT)
	box.add_child(title)

	# time
	_clock = _label("", 16)
	box.add_child(_clock)
	var time_row := HBoxContainer.new()
	for i in Deploy.SPEEDS.size():
		var sp: float = Deploy.SPEEDS[i]
		var b := _button("Pause" if sp == 0.0 else "x%d" % int(sp))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.toggle_mode = true
		b.pressed.connect(func() -> void: deploy.speed = sp)
		time_row.add_child(b)
		_speed_buttons.append(b)
	box.add_child(time_row)

	var home := _button("Back to the army  (F)")
	home.pressed.connect(func() -> void: deploy.focus_army())
	box.add_child(home)

	# page tabs
	var tabs := HBoxContainer.new()
	for name in ["Army", "Formations"]:
		var b := _button(name)
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_show_page.bind(name))
		tabs.add_child(b)
		_page_buttons.append(b)
	box.add_child(tabs)

	_army_page = _vbox(8)
	box.add_child(_army_page)
	_formations_page = _vbox(8)
	box.add_child(_formations_page)
	_build_army_page()
	_build_formations_page()
	_show_page("Army")

	_cursor_panel = _panel()
	_cursor_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_cursor_panel)
	_cursor_label = _label("", 17)
	_cursor_panel.add_child(_cursor_label)

	# the tab on the sidebar's left edge that tucks it away and brings it back
	_tab = Button.new()
	_tab.theme = Parchment.theme()
	var tab_style := Parchment.panel_style()
	tab_style.set_content_margin_all(4)
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		_tab.add_theme_stylebox_override(state, tab_style)
	_tab.custom_minimum_size = Vector2(30, 90)
	_tab.focus_mode = Control.FOCUS_NONE
	_tab.tooltip_text = "Hide or show the panel (Tab)"
	_tab.pressed.connect(toggle)
	_tab.draw.connect(_draw_tab)
	add_child(_tab)


func _build_army_page() -> void:
	for kind in Deploy.ORDER:
		var row := HBoxContainer.new()
		var icon := Control.new()
		icon.custom_minimum_size = Vector2(46, 34)
		icon.draw.connect(_draw_icon.bind(icon, kind))
		row.add_child(icon)
		var b := _button("")
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(_on_kind.bind(kind))
		row.add_child(b)
		_army_page.add_child(row)
		_kind_buttons[kind] = b
	_army_page.add_child(HSeparator.new())

	# settings of the new group on the cursor
	_new_box = _vbox(6)
	_army_page.add_child(_new_box)
	_new_box.add_child(_label("Men in this group", 17))
	var count_row := HBoxContainer.new()
	_count_box = _spin()
	_count_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_count_box.value_changed.connect(func(v: float) -> void: deploy.set_count(int(v)))
	count_row.add_child(_count_box)
	var all := _button("All left")
	all.pressed.connect(func() -> void:
		if deploy.active != "":
			deploy.set_count(deploy.remaining(deploy.active)))
	count_row.add_child(all)
	_new_box.add_child(count_row)
	_new_box.add_child(_label("Ranks deep", 17))
	_ranks_box = _spin()
	_ranks_box.value_changed.connect(func(v: float) -> void: deploy.set_ranks(int(v)))
	_new_box.add_child(_ranks_box)
	_new_shape = _label("", 16)
	_new_box.add_child(_new_shape)
	var save_new := _button("Save this shape as a formation")
	save_new.pressed.connect(func() -> void:
		if deploy.active != "":
			deploy.save_formation(deploy.active, deploy.count, deploy.ranks))
	_new_box.add_child(save_new)

	# settings of the selected group already on the field
	_sel_box = _vbox(6)
	_army_page.add_child(_sel_box)
	_sel_title = _label("", 19)
	_sel_box.add_child(_sel_title)
	_sel_box.add_child(_label("Ranks deep (changing it reforms them)", 16))
	_sel_ranks = _spin()
	_sel_ranks.value_changed.connect(func(v: float) -> void: deploy.order_ranks(int(v)))
	_sel_box.add_child(_sel_ranks)
	_sel_shape = _label("", 16)
	_sel_box.add_child(_sel_shape)
	var turn_row := HBoxContainer.new()
	var left := _button("Turn left (Q)")
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.pressed.connect(func() -> void: deploy.order_turn(-Deploy.TURN_STEP))
	turn_row.add_child(left)
	var right := _button("Turn right (E)")
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.pressed.connect(func() -> void: deploy.order_turn(Deploy.TURN_STEP))
	turn_row.add_child(right)
	_sel_box.add_child(turn_row)
	_sel_state = _label("", 16)
	_sel_box.add_child(_sel_state)
	var save_sel := _button("Save this shape as a formation")
	save_sel.pressed.connect(func() -> void:
		if deploy.selected != null:
			deploy.save_formation(deploy.selected.kind, deploy.selected.men, deploy.selected.ranks))
	_sel_box.add_child(save_sel)
	var back := _button("Send back to the reserve")
	back.pressed.connect(func() -> void: deploy.withdraw_selected())
	_sel_box.add_child(back)

	_message = _label("", 16)
	_message.add_theme_color_override("font_color", RED)
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.custom_minimum_size.x = WIDTH - 40
	_army_page.add_child(_message)

	_army_page.add_child(HSeparator.new())
	var help := _label(HELP % int(Deploy.GAP), 16)
	_army_page.add_child(help)
	_army_page.add_child(HSeparator.new())
	_status = _label("", 17)
	_army_page.add_child(_status)
	var clear := _button("Pick up everything")
	clear.pressed.connect(func() -> void: deploy.clear_all())
	_army_page.add_child(clear)


func _build_formations_page() -> void:
	var help := _label("Formations you have saved. Click one to place men standing in that shape straight away. They are kept between games.", 16)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.custom_minimum_size.x = WIDTH - 40
	_formations_page.add_child(help)
	_formation_list = _vbox(6)
	_formations_page.add_child(_formation_list)


## Rebuilds the list of saved formations (only when it has changed).
func _refresh_formations() -> void:
	if _formations_shown == deploy.formations.size():
		return
	_formations_shown = deploy.formations.size()
	for c in _formation_list.get_children():
		c.queue_free()
	if deploy.formations.is_empty():
		_formation_list.add_child(_label("None yet. Use \"Save this shape as a formation\" on the Army tab.", 16))
		_formation_list.get_child(-1).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_formation_list.get_child(-1).custom_minimum_size.x = WIDTH - 40
		return
	for i in deploy.formations.size():
		var f: Dictionary = deploy.formations[i]
		var row := HBoxContainer.new()
		var icon := Control.new()
		icon.custom_minimum_size = Vector2(40, 30)
		icon.draw.connect(_draw_icon.bind(icon, f["kind"]))
		row.add_child(icon)
		var b := _button(Deploy.formation_text(f))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void:
			deploy.begin_formation(f)
			_show_page("Army"))
		row.add_child(b)
		var del := _button("x")
		del.tooltip_text = "Delete this formation"
		del.pressed.connect(func() -> void: deploy.delete_formation(i))
		row.add_child(del)
		_formation_list.add_child(row)


func _show_page(name: String) -> void:
	_army_page.visible = name == "Army"
	_formations_page.visible = name == "Formations"
	_page_buttons[0].set_pressed_no_signal(name == "Army")
	_page_buttons[1].set_pressed_no_signal(name == "Formations")


func toggle() -> void:
	_want_open = not _want_open


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_TAB:
		toggle()
		get_viewport().set_input_as_handled()


func _on_kind(kind: String) -> void:
	if deploy.active == kind:
		deploy.cancel()
	else:
		deploy.begin(kind)


func _slide(delta: float) -> void:
	var target := 1.0 if _want_open else 0.0
	if _open != target:
		_open = move_toward(_open, target, delta * 5.0)
		var eased := _open * _open * (3.0 - 2.0 * _open)
		_panel_node.offset_left = -WIDTH * eased
		_panel_node.offset_right = WIDTH * (1.0 - eased)
		deploy.ui_width = WIDTH * eased
		if deploy.camera != null:
			deploy.camera.right_margin_px = WIDTH * eased
			deploy.camera._clamp()
	var vp := get_viewport().get_visible_rect().size
	_tab.queue_redraw()
	_tab.position = Vector2(vp.x + _panel_node.offset_left - _tab.size.x + 2.0, vp.y / 2.0 - _tab.size.y / 2.0)


func _process(delta: float) -> void:
	_slide(delta)

	_clock.text = "Time %s" % Rules.time_text(deploy.time)
	for i in _speed_buttons.size():
		_speed_buttons[i].set_pressed_no_signal(deploy.speed == Deploy.SPEEDS[i])

	for kind in Deploy.ORDER:
		var b: Button = _kind_buttons[kind]
		var left: int = deploy.remaining(kind)
		b.text = "%s\n%d of %d left to place" % [Deploy.KINDS[kind]["label"], left, Deploy.KINDS[kind]["total"]]
		b.disabled = left <= 0 and deploy.active != kind
		b.set_pressed_no_signal(deploy.active == kind)

	var sel = deploy.selected
	_sel_box.visible = sel != null
	_new_box.visible = sel == null
	if sel != null:
		_sel_title.text = "Selected: %d %s" % [sel.men, String(Deploy.KINDS[sel.kind]["label"]).to_lower()]
		_sel_ranks.max_value = sel.men
		if not _sel_ranks.get_line_edit().has_focus():
			_sel_ranks.set_value_no_signal(sel.ranks)
		_sel_shape.text = _shape_text(sel.kind, sel.men, sel.ranks)
		if not sel.moving:
			_sel_state.text = "In formation"
		elif sel.wait > 0.0:
			_sel_state.text = "Order received, about to move\nFormed in about %s" % Rules.time_text(sel.time_left())
		else:
			_sel_state.text = "Forming up: %s left" % Rules.time_text(sel.time_left())
	else:
		var placing: bool = deploy.active != ""
		_count_box.editable = placing
		_ranks_box.editable = placing
		if placing:
			_count_box.max_value = deploy.remaining(deploy.active)
			_ranks_box.max_value = deploy.count
			if not _count_box.get_line_edit().has_focus():
				_count_box.set_value_no_signal(deploy.count)
			if not _ranks_box.get_line_edit().has_focus():
				_ranks_box.set_value_no_signal(deploy.ranks)
			_new_shape.text = _shape_text(deploy.active, deploy.count, deploy.ranks)
		else:
			_new_shape.text = "Pick a troop type above, or click\na group on the field to change it."

	_message.text = deploy.message
	_message.visible = deploy.message != ""

	var total := 0
	for kind in Deploy.ORDER:
		total += int(Deploy.KINDS[kind]["total"])
	_status.text = "%d groups placed\n%d of %d men deployed" % [deploy.groups.size(), deploy.placed_men(), total]

	_refresh_formations()

	var info: String = deploy.info_text()
	_cursor_panel.visible = info != ""
	if info != "":
		_cursor_label.text = info
		_cursor_label.add_theme_color_override("font_color", INK if deploy.problem == "" else RED)
		_cursor_panel.reset_size()
		var vp := get_viewport().get_visible_rect().size
		var m := get_viewport().get_mouse_position()
		var p := m + Vector2(24, 24)
		if p.x + _cursor_panel.size.x > vp.x - deploy.ui_width:
			p.x = m.x - 24 - _cursor_panel.size.x   # flip to the left of the cursor
		if p.y + _cursor_panel.size.y > vp.y:
			p.y = m.y - 24 - _cursor_panel.size.y   # flip above the cursor
		_cursor_panel.position = p


static func _shape_text(kind: String, men: int, ranks: int) -> String:
	var s := Rules.size_of(kind, men, ranks)
	return "%d men wide x %d deep\n%s wide, %s deep" % [Rules.files_of(men, ranks), ranks,
		Rules.metres_text(s.x), Rules.metres_text(s.y)]


func _draw_icon(icon: Control, kind: String) -> void:
	var r := Rect2(Vector2(4, 4), icon.size - Vector2(8, 8))
	icon.draw_rect(r, Color(0.98, 0.95, 0.85))
	icon.draw_rect(r, INK, false, 2.0)
	Symbols.draw(icon, kind, r.grow(-4), INK, 2.0)


## The tab: aged edges and an arrow pointing the way the panel will move.
func _draw_tab() -> void:
	Parchment.draw_edges(_tab)
	var c := _tab.size / 2.0
	var d := 1.0 if _want_open else -1.0   # right when open (tuck away), left when closed
	var pts := PackedVector2Array([c + Vector2(-5 * d, -11), c + Vector2(6 * d, 0), c + Vector2(-5 * d, 11)])
	_tab.draw_polyline(pts, INK, 3.0, true)


func _panel() -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Parchment.panel_style())
	p.theme = Parchment.theme()
	p.draw.connect(Parchment.draw_edges.bind(p))
	return p


func _vbox(sep: int) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	return b


func _spin() -> SpinBox:
	var s := SpinBox.new()
	s.min_value = 1
	s.step = 1
	return s


func _label(text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", INK)
	l.add_theme_font_size_override("font_size", size)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l
