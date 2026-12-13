extends PanelContainer
## While you choose the groups to join (6.6c): what to do, and the buttons of your words (13 Dec
## 2026): "Clicking an eligible colored 3D box highlights/adds it to the join list; clicking a
## highlighted box again (or clicking `Cancel selection`) clears the selection", "click `Finalize
## selection`, then click `Join groups` to dispatch the order via messenger". At the top of the
## screen, under the top bar.

const Parchment = preload("res://scripts/ui/parchment.gd")
const FootJoin = preload("res://scripts/battle/foot_join.gd")
const INK := Color("3b2611")

var battle
var _title: Label
var _line: Label
var _finalize: Button
var _clear: Button
var _join: Button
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
	_finalize = _button("Finalize selection", func() -> void: battle.finalize_join())
	_clear = _button("Cancel selection", func() -> void: battle.clear_join())
	_join = _button("Join groups", func() -> void: battle.send_join())
	_cancel = _button("Cancel", func() -> void: battle.cancel_join())
	for b in [_finalize, _clear, _join, _cancel]:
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
	if visible != (battle != null and battle.joining()):
		refresh()


func refresh() -> void:
	if battle == null or not battle.joining():
		visible = false
		return
	var m: Dictionary = battle.order_mode
	var u = m["unit"]
	var chosen: Array = m["chosen"]
	var final: bool = m["final"]
	var men: int = u.count()
	for x in chosen:
		men += x.count()
	_title.text = "Join %s" % u.name
	if final:
		_line.text = "%d groups, %d men, become one group: %s. Join groups sends the order." % [chosen.size() + 1, men, u.name]
	elif chosen.is_empty():
		var can: int = FootJoin.choosable(battle, u, chosen).size()
		_line.text = "Click the groups to join: the lit boxes, %s whose ranks touch this one's." % u.label().to_lower() if can > 0 \
			else "No group to join: none of the same kind stands with its ranks touching this one's."
	else:
		_line.text = "%d groups chosen, %d men in all. Click more, or Finalize selection." % [chosen.size() + 1, men]
	_finalize.visible = not chosen.is_empty() and not final
	_clear.visible = not chosen.is_empty()
	_join.visible = final
	visible = true
	reset_size()
	var vs := get_viewport_rect().size
	position = Vector2((vs.x - size.x) * 0.5, 72.0)   # (under the top bar)
