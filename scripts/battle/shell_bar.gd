extends PanelContainer
## While you draw a shield selection (7.4, Part 4): what to do, and once you let go, Outward, Lock to closest enemy, Confirm,
## Re-draw and Cancel (a click on an enemy group: Focus Selected Enemy).
## At the top of the screen while you drag; beside where you let go after.

const Parchment = preload("res://scripts/ui/parchment.gd")
const INK := Color("3b2611")
const Shell = preload("res://scripts/battle/shell.gd")
const FootSplit = preload("res://scripts/battle/foot_split.gd")

var battle
var _title: Label
var _line: Label
var _outward: Button
var _closest: Button
var _confirm: Button
var _redraw: Button
var _cancel: Button


func _ready() -> void:
	theme = Parchment.theme()
	add_theme_stylebox_override("panel", Parchment.panel_style())
	mouse_filter = Control.MOUSE_FILTER_STOP
	draw.connect(func() -> void: Parchment.draw_edges(self))
	visible = false
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	add_child(box)
	_title = Label.new()
	_title.add_theme_font_override("font", Parchment.TITLE_FONT)
	_title.add_theme_font_size_override("font_size", 22)
	box.add_child(_title)
	_line = Label.new()
	_line.add_theme_font_size_override("font_size", 15)
	_line.add_theme_color_override("font_color", Color(INK, 0.8))
	_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_line.custom_minimum_size = Vector2(360, 0)
	box.add_child(_line)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	box.add_child(row)
	_outward = _button("Outward", func() -> void: battle.shell_outward())
	_outward.toggle_mode = true
	_closest = _button("Lock to closest enemy", func() -> void: battle.shell_closest())
	_closest.toggle_mode = true
	_confirm = _button("Confirm", func() -> void: battle.confirm_shell())
	_redraw = _button("Re-draw", func() -> void: battle.redraw_shell())
	_cancel = _button("Cancel", func() -> void: battle.cancel_shell())
	for b in [_outward, _closest, _confirm, _redraw, _cancel]:
		row.add_child(b)


func _button(t: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 34)
	b.add_theme_font_size_override("font_size", 15)
	b.pressed.connect(cb)
	return b


func _process(_delta: float) -> void:
	if visible != (battle != null and battle.shelling()):
		refresh()


func refresh() -> void:
	if battle == null or not battle.shelling():
		visible = false
		return
	var m: Dictionary = battle.order_mode
	var u = m["unit"]
	var drawn: bool = m["phase"] == "face"
	_title.text = "Shield selection: %s" % u.name
	if m["drag"]:
		_line.text = "Along the row or file. Right-click (still holding) to turn there, at any man." + ((" %s." % String(m["why"]).capitalize()) if m["why"] != "" else "")
	elif not drawn:
		_line.text = "Drag along any row or file of the group, from any man."
	elif m["why"] != "":
		_line.text = "Not yet: %s. Re-draw, or drag again." % m["why"]
	else:
		var e = battle.unit_by_id(m["target"]) if m["target"] >= 0 else null
		if m["mode"] == "closest":
			_line.text = "Turning to the closest enemy group, whichever it is. Click an enemy group to face it alone, or Outward; then Confirm."
		elif e != null:
			_line.text = "Facing %s, even if another comes closer. Click another enemy group, Outward or Lock to closest enemy; then Confirm." % e.name
		else:
			_line.text = "Facing outward. Click an enemy group to face it, or Lock to closest enemy; then Confirm."
	_outward.visible = drawn
	_outward.set_pressed_no_signal(m["mode"] == "out")
	_closest.visible = drawn
	_closest.set_pressed_no_signal(m["mode"] == "closest")
	_confirm.visible = drawn
	_confirm.disabled = m["why"] != ""
	_redraw.visible = drawn
	visible = true
	reset_size()
	var vs := get_viewport_rect().size
	var at := Vector2((vs.x - size.x) * 0.5, 72.0)
	if drawn:
		var g: Vector3i = m["snap"]["g"]
		var ct: Transform2D = battle.get_viewport().get_canvas_transform()
		var r := Rect2(ct * (m["snap"]["pos"] as Vector2), Vector2.ZERO)
		for p in FootSplit.corners(m["snap"], [0, g.x, 0, g.y]):
			r = r.expand(ct * p)
		r = r.grow(18.0)
		at.x = (m["at"] as Vector2).x - size.x * 0.5
		if r.end.y + size.y < vs.y - 8.0:
			at.y = r.end.y
		elif r.position.y - size.y > 8.0:
			at.y = r.position.y - size.y
		else:
			at.y = vs.y - size.y - 8.0
		at.x = clampf(at.x, 8.0, vs.x - size.x - 8.0)
	position = at
