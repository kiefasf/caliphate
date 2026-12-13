extends PanelContainer
## While you choose the parts of a foot group (6.6b): what to do, and Finalize selection and
## Re-select once you let go of the mouse (your words, 13 Dec 2026: "Finalizing a selection
## selection means you must click finalize selection which appears after you're done clicking and
## dragging and leaving the mouse click. So you click finalize selection, or re-select, which undoes
## your finalization."). Beside where you let go; at the top of the screen while you drag.

const Parchment = preload("res://scripts/ui/parchment.gd")
const INK := Color("3b2611")
const FootSplit = preload("res://scripts/battle/foot_split.gd")

var battle
var _title: Label
var _line: Label
var _finalize: Button
var _reselect: Button
var _separate: Button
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
	_line.custom_minimum_size = Vector2(340, 0)
	box.add_child(_line)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	box.add_child(row)
	_finalize = _button("Finalize selection", func() -> void: battle.finalize_split())
	_reselect = _button("Re-select", func() -> void: battle.reselect_split())
	_separate = _button("Confirm split", func() -> void: battle.separate_split())
	_cancel = _button("Cancel", func() -> void: battle.cancel_split())
	for b in [_finalize, _reselect, _separate, _cancel]:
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
	if visible != (battle != null and battle.splitting()):
		refresh()


func refresh() -> void:
	if battle == null or not battle.splitting():
		visible = false
		return
	var m: Dictionary = battle.order_mode
	var u = m["unit"]
	var g: Vector3i = m["snap"]["g"]
	var n: int = m["parts"].size()
	var want: int = m["want"]
	var has: bool = not m["cand"].is_empty()
	var dragging: bool = m["drag"]
	_title.text = "Split %s" % u.name
	var left := 0
	for b in m["left"]:
		left += FootSplit.men_in(b, g.x, g.z)
	var part := "Part %d of %d" % [n + 1, want] if want > 0 else "Part %d" % (n + 1)
	if has and not dragging:
		if m["why"] == "":
			_line.text = "%s: %d men. Finalize selection, or Re-select." % [part, FootSplit.men_in(m["cand"], g.x, g.z)]
		else:
			_line.text = "Not a part: %s. Re-select, or drag again." % m["why"]
	elif dragging:
		_line.text = "%s: across the front for columns, front to back for rows." % part
	else:
		_line.text = "%s: drag across the men, whole rows or whole columns. %d men left to choose from." % [part, left]
		if want == 0 and n > 0:
			_line.text += " Or Confirm split: the men left over form the last group."
	_finalize.visible = has and not dragging
	_finalize.disabled = m["why"] != ""
	_reselect.visible = (has and not dragging) or n > 0
	_separate.visible = want == 0 and n > 0 and not dragging
	visible = true
	reset_size()
	# under where you let go of the mouse, just clear of the group (never over its men); else at the
	# top of the screen
	var vs := get_viewport_rect().size
	var at := Vector2((vs.x - size.x) * 0.5, 72.0)   # (under the top bar)
	if has and not dragging:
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
