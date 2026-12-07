extends CanvasLayer
## Parchment-style info panels drawn on top of the world.

var clock
var npcs
var _top: Label
var _info_panel: PanelContainer
var _info: Label
var _help_panel: PanelContainer


func _ready() -> void:
	var top_panel := _make_panel()
	top_panel.position = Vector2(12, 12)
	add_child(top_panel)
	_top = _make_label(20)
	top_panel.add_child(_top)

	_info_panel = _make_panel()
	add_child(_info_panel)
	_info = _make_label(17)
	_info_panel.add_child(_info)
	_info_panel.visible = false

	_help_panel = _make_panel()
	add_child(_help_panel)
	var help := _make_label(15)
	help.text = "Pan: right-drag or WASD   Zoom: mouse wheel   Pause: Space   Speed: 1 / 2 / 3   New map: R"
	_help_panel.add_child(help)


func _process(_delta: float) -> void:
	var speed_text := "Paused" if clock.paused else "Speed x%d" % int(clock.speed)
	_top.text = "Day %d   %s   %s   |   %s   |   People out: %d / %d" % [
		clock.day, clock.time_text(), clock.period_text(), speed_text,
		npcs.visible_count(), npcs.people.size()]

	var text: String = npcs.hover_text()
	_info_panel.visible = text != ""
	if text != "":
		_info.text = text
		_info_panel.position = get_viewport().get_mouse_position() + Vector2(18, 18)

	var vp := get_viewport().get_visible_rect().size
	_help_panel.position = Vector2(12, vp.y - _help_panel.size.y - 12)


func _make_panel() -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("efe2bf")
	sb.border_color = Color("6b4a24")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(10)
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 4
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


func _make_label(size: int) -> Label:
	var l := Label.new()
	l.add_theme_color_override("font_color", Color("3b2611"))
	l.add_theme_font_size_override("font_size", size)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l
