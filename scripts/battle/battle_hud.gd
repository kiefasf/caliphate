extends CanvasLayer
## Battle interface: status bar, selected units, hover info, battle reports, map scale, help.

const Rules = preload("res://scripts/rules/rules.gd")
const DangerBar = preload("res://scripts/ui/danger_bar.gd")
const Guidebook = preload("res://scripts/ui/guidebook.gd")

var battle
var minimap   # the help panel goes below it
var _top: Label
var _sel_panel: PanelContainer
var _sel: Label
var _hover_panel: PanelContainer
var _hover: Label
var _log_panel: PanelContainer
var _log: Label
var _banner_panel: PanelContainer
var _banner: Label
var _scale: Control


func _ready() -> void:
	_speech_layer = Control.new()
	_speech_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speech_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_speech_layer.draw.connect(_draw_speech)
	add_child(_speech_layer)
	_bubble_text = Control.new()
	_bubble_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bubble_text.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bubble_text.draw.connect(_draw_bubble_text)
	_speech_layer.add_child(_bubble_text)
	speech_mode = String(Rules.Settings.get_v("battle", "speech"))
	if speech_mode == "subtitles":   # set aside for now (Game Design 5.1)
		speech_mode = "bubbles"
	var fname := String(Rules.Settings.get_v("battle", "bubble_font"))
	var fi := 0
	for i in BUBBLE_FONTS.size():
		if BUBBLE_FONTS[i]["name"] == fname:
			fi = i
	set_bubble_font(fi)
	var pname := String(Rules.Settings.get_v("battle", "bubble_paper"))
	for i in BUBBLE_PAPERS.size():
		if BUBBLE_PAPERS[i]["name"] == pname:
			set_bubble_paper(i)
	var top_panel := _panel()
	top_panel.position = Vector2(12, 12)
	add_child(top_panel)
	_top = _label(18)
	top_panel.add_child(_top)
	_make_settings()

	_sel_panel = _panel()
	add_child(_sel_panel)
	_sel = _label(15)
	_sel_panel.add_child(_sel)

	_hover_panel = _panel()
	add_child(_hover_panel)
	_hover = _label(15)
	_hover_panel.add_child(_hover)

	_log_panel = _panel()
	add_child(_log_panel)
	_log = _label(14)
	_log_panel.add_child(_log)

	_banner_panel = _panel()
	add_child(_banner_panel)
	_banner = _label(20)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_panel.add_child(_banner)

	_scale = Control.new()
	_scale.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scale.draw.connect(_draw_scale)
	add_child(_scale)
	_make_sidebar()


## F1 opens the guidebook (Game Design 13.1), in place of the old help panel. Alone against the
## AI the battle waits while it is open; against a friend it runs on.
var _book: Control = null
var _was_paused := false


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_F1 and _book == null:
		open_book()


func open_book() -> void:
	if _book != null:
		return
	_book = Guidebook.new()
	if battle.net == null:
		_was_paused = battle.paused
		battle.paused = true
	# its own layer, over the minimap and every panel
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	_book.closed.connect(func() -> void:
		if battle.net == null:
			battle.paused = _was_paused
		_book = null
		layer.queue_free())
	layer.add_child(_book)


func _process(_delta: float) -> void:
	var vp := get_viewport().get_visible_rect().size
	_update_end(_delta)

	var speed_text: String = "PAUSED" if battle.paused else "Speed x%d" % int(battle.speed)
	_place_settings(_top.get_parent())
	# the enemy's numbers stay (Game Design 14a: "keep the number of enemies as scouts are
	# usually used in battle.")
	_top.text = "Battle time %s   |   %s   |   Messengers %s   |   Your men %d / %d   |   Enemy men %d / %d   |   F1 guide" % [
		battle.time_text(), speed_text, "ON" if battle.messengers else "OFF",
		battle.men_total(battle.me), battle.men_start(battle.me), battle.men_total(1 - battle.me), battle.men_start(1 - battle.me)]
	if battle.net != null:
		# (online the bar is shorter by the guide key: the pause notice gives it)
		_top.text = _top.text.trim_suffix("   |   F1 guide") + "   |   " + battle.net.status_text()
	if battle.winner != -1:
		_top.text = "Battle time %s   |   ENDED" % battle.time_text()   # (8.7)

	var sel: Array = battle.selected_units()
	_sel_panel.visible = not sel.is_empty() and battle.winner == -1
	if not sel.is_empty():
		var lines := PackedStringArray()
		for i in mini(sel.size(), 4):
			lines.append(battle.unit_status(sel[i]))
		if sel.size() > 4:
			lines.append("... and %d more" % (sel.size() - 4))
		_sel.text = "\n\n".join(lines)
		_sel_panel.position = Vector2(12, vp.y - _sel_panel.size.y - 12)
		_sel_panel.reset_size()

	var h = battle.hovered
	_hover_panel.visible = h != null and not h.selected and not battle.splitting() and not battle.joining() and battle.winner == -1   # (choosing a split's parts or the groups to join: nothing over the men)
	if _hover_panel.visible:
		_hover.text = battle.unit_status(h)
		_hover_panel.reset_size()
		var hp := get_viewport().get_mouse_position() + Vector2(18, 18)
		# kept on the screen: left of the mouse, or above it, near the edges
		if hp.x + _hover_panel.size.x > vp.x - 8.0:
			hp.x = hp.x - 36.0 - _hover_panel.size.x
		if hp.y + _hover_panel.size.y > vp.y - 8.0:
			hp.y = hp.y - 36.0 - _hover_panel.size.y
		_hover_panel.position = hp

	_log_panel.visible = not battle.events.is_empty() and bool(Rules.Settings.get_v("battle", "news")) and battle.winner == -1   # (hidden from Settings: your words, 12 Dec 2026)
	_log.text = "\n".join(PackedStringArray(battle.events))
	_log_panel.reset_size()
	_log_panel.position = Vector2(vp.x - _log_panel.size.x - 12, vp.y - _log_panel.size.y - 12)


	_banner_panel.visible = battle.winner == -1 and battle.paused and battle.time == 0.0   # (the end: its own screen, 8.7)
	_banner.text = "Paused: plan your moves, then press Space.    F1 guide"
	_banner_panel.reset_size()
	_banner_panel.position = Vector2((vp.x - _banner_panel.size.x) / 2.0, 70.0 if battle.winner == -1 else (vp.y - _banner_panel.size.y) / 2.0)

	_update_sidebar(vp)
	_scale.queue_redraw()
	_speech_layer.queue_redraw()
	_update_bubbles()


func _draw_scale() -> void:
	var vp := get_viewport().get_visible_rect().size
	var z := get_viewport().get_canvas_transform().get_scale().x
	var metres := 2000.0
	for m in [5.0, 10.0, 25.0, 50.0, 100.0, 250.0, 500.0, 1000.0, 2000.0]:
		if m * z >= 90.0:   # the first round length at least 90 px long
			metres = m
			break
	var px := metres * z
	var origin := Vector2(vp.x / 2.0 - px / 2.0, vp.y - 24)
	_scale.draw_rect(Rect2(origin - Vector2(8, 26), Vector2(px + 16, 36)), Color(0.94, 0.89, 0.75, 0.85))
	_scale.draw_line(origin, origin + Vector2(px, 0), Color("3b2611"), 3.0)
	_scale.draw_line(origin, origin - Vector2(0, 8), Color("3b2611"), 2.0)
	_scale.draw_line(origin + Vector2(px, 0), origin + Vector2(px, -8), Color("3b2611"), 2.0)
	var text := "%d m" % int(metres) if metres < 1000.0 else "%d km" % int(metres / 1000.0)
	_scale.draw_string(ThemeDB.fallback_font, origin + Vector2(px / 2.0 - 16, -8), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("3b2611"))


func _panel() -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.94, 0.89, 0.75, 0.94)
	sb.border_color = Color("6b4a24")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(10)
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 4
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


func _label(size: int) -> Label:
	var l := Label.new()
	l.add_theme_color_override("font_color", Color("3b2611"))
	l.add_theme_font_size_override("font_size", size)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## The settings (Game Design 4.8.9): a button at the end of the top bar opens a panel of
## switches. Each also has its key. Names start off.
var cam
var _set_button: Button
var _set_panel: PanelContainer
var _checks := {}   # what it switches -> CheckBox


func _make_settings() -> void:
	_set_button = Button.new()
	_set_button.text = "Settings"
	_set_button.focus_mode = Control.FOCUS_NONE
	_set_button.add_theme_font_size_override("font_size", 16)
	_style_button(_set_button)
	_set_button.pressed.connect(func(): _set_panel.visible = not _set_panel.visible)
	add_child(_set_button)
	_set_panel = _panel()
	_set_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_set_panel.visible = false
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	_set_panel.add_child(box)
	var title := _label(17)
	title.text = "Settings"
	box.add_child(title)
	for row in [["group_names", "Group names on the map   (N)"],
			["commander_names", "Commanders' names on their banners"],
			["banners", "Banners   (B)"],
			["messengers", "Messengers carry orders   (M)"],
			["enemy_bars", "The enemy's danger bars"],
			["news", "Battle news (bottom right)"],
			["tilted", "Tilted camera   (V)"],
			["worn", "Groups in worn paint"],
			["see_through", "See-through symbols (men beneath)"],
			["rounded", "Pieces with rounded edges"],
			["move_marks", "Where your groups are going"]]:
		var c := CheckBox.new()
		c.text = row[1]
		c.focus_mode = Control.FOCUS_NONE
		c.add_theme_font_size_override("font_size", 15)
		for k in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
			c.add_theme_color_override(k, Color("3b2611"))
		var what: String = row[0]
		c.toggled.connect(func(on: bool): _apply_setting(what, on))
		box.add_child(c)
		_checks[what] = c
	# how orders are heard (5.1): speech bubbles, subtitles or not at all
	var sp := Button.new()
	sp.focus_mode = Control.FOCUS_NONE
	sp.add_theme_font_size_override("font_size", 15)
	_style_button(sp)
	sp.text = _speech_text()
	sp.pressed.connect(func():
		# subtitles are set aside for now (Game Design 5.1); their code stays for later
		var order := ["bubbles", "off"]
		speech_mode = order[(order.find(speech_mode) + 1) % order.size()]
		sp.text = _speech_text()
		Rules.Settings.put("battle", "speech", speech_mode))
	box.add_child(sp)
	var fb := Button.new()
	fb.focus_mode = Control.FOCUS_NONE
	fb.add_theme_font_size_override("font_size", 15)
	_style_button(fb)
	fb.text = "Bubble letters:  " + BUBBLE_FONTS[bubble_font]["name"]
	fb.pressed.connect(func():
		set_bubble_font(bubble_font + 1)
		fb.text = "Bubble letters:  " + BUBBLE_FONTS[bubble_font]["name"]
		Rules.Settings.put("battle", "bubble_font", BUBBLE_FONTS[bubble_font]["name"])
		# show it at once: a line from your nearest general
		if battle != null:
			battle.preview_speech())
	box.add_child(fb)
	var pb := Button.new()
	pb.focus_mode = Control.FOCUS_NONE
	pb.add_theme_font_size_override("font_size", 15)
	_style_button(pb)
	pb.text = "Bubble paper:  " + BUBBLE_PAPERS[bubble_paper]["name"]
	pb.pressed.connect(func():
		set_bubble_paper(bubble_paper + 1)
		pb.text = "Bubble paper:  " + BUBBLE_PAPERS[bubble_paper]["name"]
		Rules.Settings.put("battle", "bubble_paper", BUBBLE_PAPERS[bubble_paper]["name"])
		if battle != null:
			battle.preview_speech())
	box.add_child(pb)
	# how loud (your words, 13 Dec 2026: "also add settings where you can change volume of sounds"): the
	# same three as on the main menu's Settings page, kept in the same store
	for row in [["master", "Sound"], ["ui", "Menu sounds"], ["battle", "Battle sounds"]]:
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 8)
		var name_l := _label(15)
		name_l.text = row[1]
		name_l.custom_minimum_size = Vector2(120, 0)
		line.add_child(name_l)
		var sl := HSlider.new()
		sl.min_value = 0
		sl.max_value = 100
		sl.step = 10
		sl.focus_mode = Control.FOCUS_NONE
		sl.custom_minimum_size = Vector2(170, 22)
		sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(sl)
		var pct := _label(15)
		pct.custom_minimum_size = Vector2(46, 0)
		line.add_child(pct)
		var key: String = row[0]
		sl.value_changed.connect(func(v: float):
			pct.text = "%d%%" % roundi(v)
			Rules.Settings.put("sound", key, roundi(v))
			apply_volumes())
		box.add_child(line)
		_volumes[key] = [sl, pct]
	# leaving the battle for the main menu: asked twice, as the battle is lost (no saves yet)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 6)
	box.add_child(gap)
	var quit := Button.new()
	quit.text = "Quit to main menu"
	quit.focus_mode = Control.FOCUS_NONE
	quit.add_theme_font_size_override("font_size", 15)
	_style_button(quit)
	quit.pressed.connect(func():
		if quit.text == "Quit to main menu":
			quit.text = "Click again to leave: this battle will be lost"
			return
		get_node("/root/Net").stop()
		get_tree().change_scene_to_file("res://scenes/start.tscn"))
	_set_panel.visibility_changed.connect(func(): quit.text = "Quit to main menu")
	box.add_child(quit)
	add_child(_set_panel)


var _volumes := {}   # sound key -> [its slider, its percent label]


## Each sound bus as loud as its setting (as the main menu does).
static func apply_volumes() -> void:
	for pair in [["Master", "master"], ["UI", "ui"], ["Battle", "battle"]]:
		var i := AudioServer.get_bus_index(pair[0])
		if i == -1:
			continue
		var v: float = float(Rules.Settings.get_v("sound", pair[1])) / 100.0
		AudioServer.set_bus_mute(i, v <= 0.0)
		AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.0001)))


func _apply_setting(what: String, on: bool) -> void:
	match what:
		"group_names":
			Rules.set_show_names(on)
		"commander_names":
			battle.commander_names = on
		"banners":
			battle.banners = on
		"messengers":
			battle.set_messengers(on)
		"enemy_bars":
			Rules.set_show_enemy_bars(on)
		"tilted":
			if cam != null:
				cam.set_tilted(on)
		"worn":
			battle.worn = on
		"see_through":
			battle.see_through = on
		"rounded":
			battle.rounded = on
		"move_marks":
			battle.move_marks = on
		"news":
			Rules.Settings.put("battle", "news", on)


## What each switch shows right now (keys change them too).
func _now(what: String) -> bool:
	match what:
		"group_names":
			return Rules.show_names()
		"commander_names":
			return battle.commander_names
		"banners":
			return battle.banners
		"messengers":
			return battle.messengers
		"enemy_bars":
			return Rules.show_enemy_bars()
		"tilted":
			return cam != null and cam.tilt < 0.999
		"worn":
			return battle.worn
		"see_through":
			return battle.see_through
		"rounded":
			return battle.rounded
		"move_marks":
			return battle.move_marks
		"news":
			return bool(Rules.Settings.get_v("battle", "news"))
	return false


func _place_settings(top_panel: Control) -> void:
	_set_button.position = Vector2(top_panel.position.x + top_panel.size.x + 10.0, top_panel.position.y)
	_set_button.size = Vector2(_set_button.size.x, top_panel.size.y)
	_set_panel.position = Vector2(12, top_panel.position.y + top_panel.size.y + 10.0)
	if _set_panel.visible:
		_checks["enemy_bars"].visible = battle.net == null   # (against a friend: always hidden, for both)
		for what in _checks:
			_checks[what].set_pressed_no_signal(_now(what))
		for key in _volumes:
			var v: int = int(Rules.Settings.get_v("sound", key))
			_volumes[key][0].set_value_no_signal(v)
			_volumes[key][1].text = "%d%%" % v
		_set_panel.reset_size()


func _style_button(b: Button) -> void:
	for state in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = {"normal": Color(0.94, 0.89, 0.75, 0.94), "hover": Color(1.0, 0.95, 0.82, 0.97),
			"pressed": Color(0.84, 0.77, 0.6, 0.97)}[state]
		sb.border_color = Color("6b4a24")
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(4)
		sb.set_content_margin_all(8)
		sb.shadow_color = Color(0, 0, 0, 0.35)
		sb.shadow_size = 4
		b.add_theme_stylebox_override(state, sb)
	for k in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(k, Color("3b2611"))


# ---------------------------------------------------------------- what is said (Game Design 5.1)

# how long each line shows is the time it takes to say, in battle time (battle.gd say_life)
var speech_mode := "bubbles"   # "bubbles", "subtitles" or "off" (a setting)
var _speech_layer: Control


func _speech_text() -> String:
	return "Orders heard as:  " + {"bubbles": "speech bubbles", "subtitles": "subtitles", "off": "nothing"}[speech_mode]


## How much a line still shows (1 new, 0 gone).
## In battle time: given while paused, a line shows at once and stays until the battle runs on.
func _say_alpha(s: Dictionary, now: float) -> float:
	var age := now - float(s["at"])
	return clampf((float(s.get("life", 4.5)) - age) / battle.SAY_FADE, 0.0, 1.0)


## Drops lines said long enough ago (bubbles and subtitles are laid out by _update_bubbles).
func _draw_speech() -> void:
	if battle == null or not _far_subs:
		return
	var now: float = battle.time
	_forget_old(now)
	if not battle.speech.is_empty():
		_draw_subtitles(now)


func _forget_old(now: float) -> void:
	for s in battle.speech.duplicate():
		if now - float(s["at"]) > float(s.get("life", 4.5)):
			battle.speech.erase(s)


## Speech bubbles (your picture, 6 Dec 2026): a white oval with a thick dark rim, soft grey
## shade inside along the rim, a faint shadow and a tail to the speaker, all one smooth shape
## drawn by shaders/bubble.gdshader (never jagged); the words centred over it in hand-lettered
## Comic Neue. A general's sits above his banner. Each stays clear of the others, fades under the
## mouse, and none is drawn for a speaker off the screen.
## The bubble letters you can choose (a setting; all free fonts under the SIL Open Font License,
## each with its OFL.txt). Each is tuned to look the same size: its letter size, how much
## bolder it is drawn, and how close its lines stand.
const BUBBLE_FONTS := [
	{"name": "Patrick Hand", "path": "res://assets/fonts/patrickhand/PatrickHand-Regular.ttf", "size": 23, "bold": 0.45, "lines": -3},
	{"name": "Comic Neue", "path": "res://assets/fonts/comicneue/ComicNeue-Bold.ttf", "size": 20, "bold": 0.25, "lines": -1},
	{"name": "Gochi Hand", "path": "res://assets/fonts/gochihand/GochiHand-Regular.ttf", "size": 22, "bold": 0.2, "lines": -3},
	{"name": "Kalam", "path": "res://assets/fonts/kalam/Kalam-Bold.ttf", "size": 18, "bold": 0.0, "lines": -9},
	{"name": "Short Stack", "path": "res://assets/fonts/shortstack/ShortStack-Regular.ttf", "size": 17, "bold": 0.3, "lines": -2},
]
# The bubble's paper (a setting): clean white, or parchment that keeps the same dark rim and the
# shade inside it, only warm and faintly mottled. The letters take a matching ink.
const BUBBLE_PAPERS := [
	{"name": "White", "paper": Color(1.0, 1.0, 1.0), "shade": Color(0.70, 0.70, 0.69), "rim": Color(0.05, 0.05, 0.05), "grain": 0.0, "ink": Color(0.04, 0.04, 0.04)},
	{"name": "Parchment", "paper": Color(0.96, 0.90, 0.75), "shade": Color(0.70, 0.58, 0.40), "rim": Color(0.16, 0.11, 0.06), "grain": 0.16, "ink": Color(0.13, 0.08, 0.04)},
	{"name": "Old parchment", "paper": Color(0.90, 0.80, 0.60), "shade": Color(0.60, 0.46, 0.28), "rim": Color(0.15, 0.10, 0.05), "grain": 0.28, "ink": Color(0.12, 0.07, 0.03)},
]
var bubble_paper := 0


func set_bubble_paper(i: int) -> void:
	bubble_paper = posmod(i, BUBBLE_PAPERS.size())


var bubble_font := 0
var say_font: Font


func set_bubble_font(i: int) -> void:
	bubble_font = posmod(i, BUBBLE_FONTS.size())
	var spec: Dictionary = BUBBLE_FONTS[bubble_font]
	var v := FontVariation.new()
	v.base_font = load(spec["path"])
	v.variation_embolden = spec["bold"]
	v.spacing_bottom = spec["lines"]
	say_font = v
	say_fs = spec["size"]
const BUBBLE_SHADER := preload("res://shaders/bubble.gdshader")
var say_fs := 19
const BUBBLE_PAD := 10.0   # room round the oval in its rect, for the shadow
const BUBBLE_FULL_ZOOM := 2.0   # zoomed in this far or more, bubbles are their full size; out from it they shrink with the men
const SAY_MIN_PX := 12.0        # bubble words smaller than this cannot be read: subtitles instead
var _bubble_k := 1.0            # this frame's bubble size (1 full)
var _far_subs := false          # this frame: too far out for bubbles, subtitles shown
var _bubble_rects: Array = []   # the pool of bubble bodies (ColorRects with the shader)
var _bubble_text: Control       # the words, drawn over the bodies
var _bubbles: Array = []        # this frame: {text, w, size, centre, a}


func _update_bubbles() -> void:
	_bubbles.clear()
	_bubble_k = 1.0
	_far_subs = false
	if battle != null and speech_mode == "bubbles":
		var now: float = battle.time
		_forget_old(now)
		# the bubbles shrink as you zoom out, as the men do; once their words would be too
		# small to read, the lines show as subtitles instead
		var z: float = battle.get_viewport().get_canvas_transform().x.length()
		_bubble_k = clampf(z / BUBBLE_FULL_ZOOM, 0.0, 1.0)
		if say_fs * _bubble_k < SAY_MIN_PX:
			_far_subs = true
		else:
			_layout_bubbles(now)
	while _bubble_rects.size() < _bubbles.size():
		var r := ColorRect.new()
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var m := ShaderMaterial.new()
		m.shader = BUBBLE_SHADER
		r.material = m
		_speech_layer.add_child(r)
		_speech_layer.move_child(_bubble_text, -1)   # the words stay on top
		_bubble_rects.append(r)
	for i in _bubble_rects.size():
		var r: ColorRect = _bubble_rects[i]
		r.visible = i < _bubbles.size()
		if not r.visible:
			continue
		var b: Dictionary = _bubbles[i]
		r.position = b["rect"].position
		r.size = b["rect"].size
		var m: ShaderMaterial = r.material
		var o: Vector2 = b["rect"].position
		m.set_shader_parameter("size", b["rect"].size)
		m.set_shader_parameter("centre", b["centre"] - o)
		m.set_shader_parameter("rad", b["rad"])
		m.set_shader_parameter("tail_a", b["tail"][0] - o)
		m.set_shader_parameter("tail_b", b["tail"][1] - o)
		m.set_shader_parameter("tail_tip", b["tail"][2] - o)
		m.set_shader_parameter("alpha", b["a"])
		m.set_shader_parameter("rim", maxf(3.2 * _bubble_k, 1.6))
		m.set_shader_parameter("shade", 16.0 * _bubble_k)
		var pp: Dictionary = BUBBLE_PAPERS[bubble_paper]
		m.set_shader_parameter("paper_col", pp["paper"])
		m.set_shader_parameter("shade_col", pp["shade"])
		m.set_shader_parameter("rim_col", pp["rim"])
		m.set_shader_parameter("grain", pp["grain"])
	_bubble_text.queue_redraw()


func _layout_bubbles(now: float) -> void:
	var font: Font = say_font
	var vp := _speech_layer.get_viewport_rect().size
	var ct: Transform2D = battle.get_viewport().get_canvas_transform()
	var mouse := _speech_layer.get_viewport().get_mouse_position()
	var taken: Array = []
	var k := _bubble_k
	var fs := maxi(roundi(say_fs * k), 1)
	for s in battle.speech:
		var u = s["unit"]
		var c = s["courier"]
		var a := _say_alpha(s, now)
		if a <= 0.0:
			continue
		var foot: Vector2 = ct * ((c["pos"] + c.get("draw_off", Vector2.ZERO)) if c != null else u.gen_pos)
		if c == null:
			foot.y -= battle.banner_px(u) + 4.0 * k
		else:
			foot.y -= 10.0 * k
		if foot.x < -100.0 or foot.x > vp.x + 100.0 or foot.y < -40.0 or foot.y > vp.y + 100.0:
			continue
		var text: String = s["text"]
		var w := minf(font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x, 200.0 * k)
		var size := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, w + 1.0, fs)
		var rad := Vector2(size.x * 0.5 * 1.22 + 16.0 * k, size.y * 0.5 * 1.25 + 13.0 * k)
		var box := Rect2(foot.x - rad.x + 30.0 * k, foot.y - rad.y * 2.0 - 24.0 * k, rad.x * 2.0, rad.y * 2.0)
		box.position.x = clampf(box.position.x, 6.0, vp.x - box.size.x - 6.0)
		box.position.y = maxf(box.position.y, 50.0)
		# clear of the bubbles already placed: step up past any it would cover
		for tries in 6:
			var hit := false
			for r in taken:
				if (r as Rect2).grow(4.0).intersects(box):
					box.position.y = r.position.y - box.size.y - 8.0 * k
					hit = true
			if not hit:
				break
		taken.append(box)
		if box.grow(8.0).has_point(mouse):
			a *= 0.25
		var centre := box.get_center()
		# the tail: from the lower left of the oval, curving down to the speaker
		var base := centre + Vector2(-rad.x * 0.38, rad.y * 0.55)
		var tip := foot
		if tip.distance_to(base) > rad.y + 50.0 * k:
			tip = base + (tip - base).normalized() * (rad.y + 50.0 * k)
		var dir := (tip - base).normalized()
		var across := dir.orthogonal()
		var tail := [base - across * 13.0 * k, base + across * 4.0 * k, tip]
		var rect := box
		for q in tail:
			rect = rect.expand(q)
		rect = rect.grow(BUBBLE_PAD)
		_bubbles.append({"text": text, "w": w, "size": size, "centre": centre, "rad": rad, "tail": tail, "rect": rect, "a": a, "fs": fs})


func _draw_bubble_text() -> void:
	var font: Font = say_font
	for b in _bubbles:
		var size: Vector2 = b["size"]
		var w: float = b["w"]
		var c: Vector2 = b["centre"]
		var fs: int = b["fs"]
		_bubble_text.draw_multiline_string(font, Vector2(c.x - w * 0.5, c.y - size.y * 0.5 + font.get_ascent(fs)), b["text"],
			HORIZONTAL_ALIGNMENT_CENTER, w + 1.0, fs, -1, Color(BUBBLE_PAPERS[bubble_paper]["ink"], b["a"]))


## Subtitles (your words, of your picture: "I like how these subtitles look... When the text is
## too far away to be seen, then the subtitles must appear. exactly as in the image. Scrap any
## other type of subtitles."): when you are zoomed out so far that a bubble's words would be too
## small to read, the lines show here instead: the last three, low in the middle of the screen
## above the scale, the newest at the bottom, each on a dark strip, who speaks in gold, the words
## in white.
func _draw_subtitles(now: float) -> void:
	var font := ThemeDB.fallback_font
	var fs := 19
	var vp := _speech_layer.get_viewport_rect().size
	var y := vp.y - 70.0
	var shown := 0
	for i in range(battle.speech.size() - 1, -1, -1):
		var s: Dictionary = battle.speech[i]
		var a := _say_alpha(s, now)
		if a <= 0.0:
			continue
		var who: String = ("Messenger at %s" % s["unit"].name) if s["courier"] != null else ("Commander of %s" % s["unit"].name)
		var line := "%s:  %s" % [who, s["text"]]
		var w := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var box := Rect2(vp.x * 0.5 - w * 0.5 - 10.0, y - 24.0, w + 20.0, 26.0)
		_speech_layer.draw_rect(box, Color(0.1, 0.07, 0.04, 0.55 * a))
		var wx := font.get_string_size(who + ":  ", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		_speech_layer.draw_string(font, box.position + Vector2(10.0, 18.0), who + ":  ", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.98, 0.79, 0.43, a))
		_speech_layer.draw_string(font, box.position + Vector2(10.0 + wx, 18.0), s["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.96, 0.93, 0.85, a))
		y -= 30.0
		shown += 1
		if shown >= 3:
			break


# ================================================================ the danger sidebar (8.5)
## On the left, under the top bar: each of your groups with its danger bar, left to right as
## they stand. Click a group to glide the camera to it. The heading folds it away.
var _side: PanelContainer
var _side_head: Button
var _side_list: VBoxContainer
var _side_open := true
var _side_rows := {}   # group id -> {row, word, bar}


func _make_sidebar() -> void:
	_side = _panel()
	_side.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_side)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	_side.add_child(box)
	_side_head = Button.new()
	_side_head.flat = true
	_side_head.focus_mode = Control.FOCUS_NONE
	_side_head.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_side_head.add_theme_font_size_override("font_size", 16)
	for c in ["font_color", "font_hover_color", "font_pressed_color"]:
		_side_head.add_theme_color_override(c, Color("3b2611"))
	_side_head.tooltip_text = "Each group's danger: past the mark they fall back and re-form; at the end they rout."
	_side_head.pressed.connect(func() -> void:
		_side_open = not _side_open
		_side_list.visible = _side_open)
	box.add_child(_side_head)
	_side_list = VBoxContainer.new()
	_side_list.add_theme_constant_override("separation", 2)
	box.add_child(_side_list)


func _side_row(u) -> Dictionary:
	var row := Button.new()
	row.focus_mode = Control.FOCUS_NONE
	row.custom_minimum_size = Vector2(234, 50)
	for state in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = {"normal": Color(0, 0, 0, 0), "hover": Color(0.42, 0.29, 0.14, 0.12), "pressed": Color(0.42, 0.29, 0.14, 0.22)}[state]
		sb.set_corner_radius_all(3)
		row.add_theme_stylebox_override(state, sb)
	row.pressed.connect(func() -> void:
		if cam != null and is_instance_valid(u) and u.state != "gone":
			create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT).tween_property(cam, "position", u.pos, 0.35))
	var name_l := _label(14)
	name_l.text = u.name
	name_l.position = Vector2(6, 2)
	row.add_child(name_l)
	var word := _label(13)
	word.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	word.position = Vector2(110, 3)
	word.size = Vector2(112, 18)
	row.add_child(word)
	var bar = DangerBar.new()
	bar.detailed = false
	bar.unit = u
	bar.position = Vector2(4, 22)
	bar.size = Vector2(226, 26)
	row.add_child(bar)
	return {"row": row, "word": word, "bar": bar}


var _side_t := 0

func _update_sidebar(vp: Vector2) -> void:
	var now := Time.get_ticks_msec()
	if now - _side_t < 100 and not (_side.visible and _set_panel.visible):
		return
	_side_t = now
	var own: Array = battle.units.filter(func(u): return battle.mine(u) and u.state != "gone")
	var fl: float = battle._flip()
	own.sort_custom(func(a, b): return a.pos.x * fl < b.pos.x * fl)
	# the rows follow the groups: new ones (a split) added, gone ones taken away, in line order
	var ids := {}
	for u in own:
		ids[u.id] = true
		if not _side_rows.has(u.id):
			_side_rows[u.id] = _side_row(u)
			_side_list.add_child(_side_rows[u.id]["row"])
	for id in _side_rows.keys():
		if not ids.has(id):
			_side_rows[id]["row"].queue_free()
			_side_rows.erase(id)
	var worst := 0
	for i in own.size():
		var r: Dictionary = _side_rows[own[i].id]
		if r["row"].get_index() != i:
			_side_list.move_child(r["row"], i)
		var w: String = DangerBar.word(own[i])
		if r["word"].text != w:
			r["word"].text = w
		var hot: bool = DangerBar.fill_of(own[i]) >= DangerBar.mark() or own[i].state == "routing"
		if r.get("hot", null) != hot:
			r["hot"] = hot
			r["word"].add_theme_color_override("font_color", DangerBar.DANGER.darkened(0.2) if hot else Color("3b2611", 0.7))
		if hot:
			worst += 1
	var head: String = ("▾  Danger" if _side_open else "▸  Danger") + ("   (%d in danger)" % worst if worst > 0 else "")
	if _side_head.text != head:
		_side_head.text = head
	_side.reset_size()
	_side.position = Vector2(12, 70)
	# it never runs under the selection panel at the bottom
	var room: float = vp.y - 70.0 - (_sel_panel.size.y + 24.0 if _sel_panel.visible else 12.0)
	_side.visible = room > 60.0 and not own.is_empty() and not _set_panel.visible   # (the settings open in its place)


# ---------------------------------------------------------------- the end screen (Game Design 8.7)
# Your words, 15 Dec 2026: the victory and defeat screens. Once one side has no group standing the battle
# slows to a stop (battle.gd END_SLOW); the roster and the minimap fade, the top bar says ENDED, the field
# dims and a ledger shows each side's men by kind and the spoils (or the baggage lost), counted up over
# 1.5 s; a click on it shows them all at once. Made the same day, your words "yes, make them" and "like a
# rolled paper that has been opened": an opened roll of the guidebook's stained parchment, its rolled ends
# left and right, the old-book letters for its titles and numbers, a gold ornament under the title, and
# your men and the enemy's side by side.
const EndPaper = preload("res://assets/book/parchment/stained-old-parchment-2k.jpg")
const EndOrnament = preload("res://assets/book/ornament/gold-victorian-ornament.png")
const EndParchment = preload("res://scripts/ui/parchment.gd")
const END_BOX := Color("d8c7a0")
const END_INK := Color("2a1a0c")
const END_LINE := Color("3b2611")
const END_WON := Color("2d5a27")
const END_LOST := Color("8b2626")
const TALLY_S := 1.5
const ROLL_W := 52.0      # a roll's thickness on screen
const ROLL_OVER := 10.0   # how far a roll stands past the sheet, left and right
var _end_layer: Control = null
var _end_faded := false
var _tally: Array = []   # [label, final number]
var _tally_t := 0.0


func _update_end(delta: float) -> void:
	if battle.winner == -1:
		if _end_layer != null:
			_end_layer.queue_free()
			_end_layer = null
		if _end_faded:
			_end_faded = false
			for c in _fading():
				c.modulate.a = 1.0
		return
	if not _end_faded:
		_end_faded = true
		for c in _fading():
			create_tween().tween_property(c, "modulate:a", 0.0, 0.6)
	if _end_layer == null and battle.ended():
		_make_end()
	if _end_layer != null and _tally_t < TALLY_S:
		_tally_t = minf(_tally_t + delta, TALLY_S)
		_show_tally()


## What fades at the end: the roster on the left and the minimap (its own layer: what is drawn on it).
func _fading() -> Array:
	var out: Array = [_side]
	if minimap != null:
		for c in minimap.get_children():
			if c is CanvasItem:
				out.append(c)
	return out


func _show_tally() -> void:
	var f: float = ease(_tally_t / TALLY_S, 0.5)
	for x in _tally:
		(x[0] as Label).text = _thousands(floori(int(x[1]) * f) if _tally_t < TALLY_S else int(x[1]))


static func _thousands(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out


## Ink on the roll: titles and numbers in the old-book letters, the rest in the guidebook's body letters.
func _ink(text: String, size: int, color := END_INK, align := HORIZONTAL_ALIGNMENT_LEFT, old := false) -> Label:
	var l := _label(size)
	l.text = text
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_override("font", EndParchment.TITLE_FONT if old else EndParchment.BODY_FONT)
	l.horizontal_alignment = align
	return l


func _box() -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(END_BOX, 0.45)   # (the paper shows through)
	sb.border_color = Color(END_LINE, 0.55)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(0)
	sb.set_content_margin_all(12)
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


func _make_end() -> void:
	var won: bool = battle.winner == battle.me
	var accent: Color = END_WON if won else END_LOST
	_end_layer = Control.new()
	_end_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_end_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_end_layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.35)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_end_layer.add_child(dim)
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_end_layer.add_child(centre)
	# the opened roll: a rolled end, the sheet, a rolled end
	var roll := VBoxContainer.new()
	roll.add_theme_constant_override("separation", -14)
	roll.mouse_filter = Control.MOUSE_FILTER_STOP
	roll.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed:
			_tally_t = TALLY_S   # (a click shows every number at once)
			_show_tally())
	centre.add_child(roll)
	var sheet := PanelContainer.new()
	var paper := StyleBoxEmpty.new()   # (the paper is drawn by the sheet itself, its torn sides and its tones by SHEET_SHADER)
	paper.content_margin_left = 56
	paper.content_margin_right = 56
	paper.content_margin_top = 34
	paper.content_margin_bottom = 30
	sheet.add_theme_stylebox_override("panel", paper)
	sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var look := ShaderMaterial.new()
	look.shader = Shader.new()
	look.shader.code = SHEET_SHADER
	sheet.material = look
	var left_end := _roll_end(true)   # (the top roll; your words: "the rolled ends to be up and down")
	var right_end := _roll_end(false)   # (the bottom roll)
	left_end.z_index = 1   # (the rolls lie over the paper's ends)
	right_end.z_index = 1
	roll.add_child(left_end)
	roll.add_child(sheet)
	roll.add_child(right_end)
	sheet.draw.connect(func() -> void:
		look.set_shader_parameter("size", sheet.size)
		sheet.draw_texture_rect(EndPaper, Rect2(Vector2.ZERO, sheet.size), false))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sheet.add_child(col)
	# the title, the gold ornament under it, the length of the battle
	col.add_child(_ink("VICTORY" if won else "DEFEAT", 52, accent, HORIZONTAL_ALIGNMENT_CENTER, true))
	var orn := Control.new()
	orn.custom_minimum_size = Vector2(0, 20)
	orn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	orn.draw.connect(func() -> void: _draw_ornament(orn))
	var gold := ShaderMaterial.new()   # (the ornament stands on black: only its gold is laid on the paper)
	gold.shader = Shader.new()
	gold.shader.code = "shader_type canvas_item;\nvoid fragment() { vec4 t = texture(TEXTURE, UV); float a = clamp((max(t.r, max(t.g, t.b)) - 0.08) * 2.2, 0.0, 1.0); COLOR = vec4(t.rgb * 1.05, a * t.a); }"
	orn.material = gold
	col.add_child(orn)
	col.add_child(_ink("Battle Duration: %s" % battle.time_text(), 19, END_INK, HORIZONTAL_ALIGNMENT_CENTER))
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 14)
	cols.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(cols)
	# left: the force summary, your men and the enemy's side by side
	var left := _box()
	cols.add_child(left)
	var lbox := VBoxContainer.new()
	lbox.add_theme_constant_override("separation", 4)
	left.add_child(lbox)
	lbox.add_child(_ink("Force Summary", 24, END_INK, HORIZONTAL_ALIGNMENT_LEFT, true))
	var mine: Dictionary = battle.force_summary(battle.me)
	var theirs: Dictionary = battle.force_summary(1 - battle.me)
	var g := GridContainer.new()
	g.columns = 8
	g.add_theme_constant_override("h_separation", 16)
	g.add_theme_constant_override("v_separation", 1)
	lbox.add_child(g)
	var heads := HBoxContainer.new()   # (each side's name over its own three columns: placed once the table is laid out)
	heads.custom_minimum_size = Vector2(0, 24)
	lbox.add_child(heads)
	lbox.move_child(heads, g.get_index())
	var yours := _ink("Your Men", 19, accent, HORIZONTAL_ALIGNMENT_CENTER, true)
	var foe := _ink("Enemy Men", 19, END_INK, HORIZONTAL_ALIGNMENT_CENTER, true)
	var head_box := Control.new()
	head_box.custom_minimum_size = Vector2(0, 24)
	head_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heads.add_child(head_box)
	head_box.add_child(yours)
	head_box.add_child(foe)
	g.sort_children.connect(func() -> void:
		var c := g.get_children()
		for pair in [[yours, 1, 3], [foe, 5, 7]]:
			var a: Control = c[8 + pair[1]]
			var b: Control = c[8 + pair[2]]
			pair[0].position = Vector2(a.position.x, 0)
			pair[0].size = Vector2(b.position.x + b.size.x - a.position.x, 24))
	for h in ["", "Deployed", "Surviving", "Fallen", "", "Deployed", "Surviving", "Fallen"]:
		g.add_child(_ink(h, 14, END_LINE, HORIZONTAL_ALIGNMENT_RIGHT))
	for k in [["inf", "Infantry"], ["arch", "Archers"], ["cav", "Mobile Unit"], ["total", "Total Men"]]:
		var size := 19 if k[0] == "total" else 18
		g.add_child(_ink(k[1], size - 1, END_INK, HORIZONTAL_ALIGNMENT_LEFT, k[0] == "total"))
		for s in [mine, theirs]:
			if s == theirs:
				var gap := Control.new()
				gap.custom_minimum_size = Vector2(10, 0)
				g.add_child(gap)
			for x in ["deployed", "surviving", "fallen"]:
				g.add_child(_ink(_thousands(int(s[k[0]][x])), size, END_INK, HORIZONTAL_ALIGNMENT_RIGHT))
	var dw := "Of the fallen: yours %s dead, %s wounded; the enemy's %s dead, %s wounded." % [
		_thousands(roundi(mine["total"]["dead"])), _thousands(roundi(mine["total"]["wounded"])),
		_thousands(roundi(theirs["total"]["dead"])), _thousands(roundi(theirs["total"]["wounded"]))]
	var foot_l := _ink(dw, 15, END_LINE)
	lbox.add_child(foot_l)
	# right: the spoils of war, or the baggage lost, from the beaten side's men at the start
	var right := _box()
	cols.add_child(right)
	var rbox := VBoxContainer.new()
	rbox.add_theme_constant_override("separation", 4)
	right.add_child(rbox)
	rbox.add_child(_ink("Spoils of War" if won else "Baggage & Supplies Lost", 24, END_INK, HORIZONTAL_ALIGNMENT_LEFT, true))
	var sg := GridContainer.new()
	sg.columns = 2
	sg.add_theme_constant_override("h_separation", 26)
	sg.add_theme_constant_override("v_separation", 3)
	rbox.add_child(sg)
	_tally.clear()
	_tally_t = 0.0
	for item in battle.spoils_of(battle.deployed[1 - battle.winner]):
		var name_box := VBoxContainer.new()
		name_box.add_theme_constant_override("separation", -4)
		name_box.add_child(_ink(item[0], 18))
		if String(item[2]) != "":
			name_box.add_child(_ink(item[2], 14, END_LINE))
		sg.add_child(name_box)
		var n := _ink("0", 19, END_INK, HORIZONTAL_ALIGNMENT_RIGHT)
		n.custom_minimum_size = Vector2(76, 0)
		n.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		sg.add_child(n)
		_tally.append([n, item[1]])
	# the footer: Continue (a new battle, as R: no campaign map or battle setup yet), and after a defeat
	# against the computer, Retry Battle (the same battle again)
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override("separation", 14)
	col.add_child(foot)
	if battle.net != null and not battle.net.is_host:
		foot.add_child(_ink("The host starts the next battle.", 17, END_LINE))
	else:
		foot.add_child(_end_button("Continue", func() -> void:
			if battle.net != null:
				battle.net.new_battle()
			else:
				battle.start(randi())))
		if not won and battle.net == null:
			foot.add_child(_end_button("Retry Battle", func() -> void: battle.start(battle.battle_seed)))
	_show_tally()


func _end_button(text: String, on: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 19)
	b.add_theme_font_override("font", EndParchment.TITLE_FONT)
	_style_button(b)
	b.pressed.connect(on)
	return b



## Your words, 15 Dec 2026: "try to inspire the design from the images I sent. The full design." (old scrolls:
## thick rolls top and bottom on wooden rods, torn sides, golden paper lighter in the middle, darker and burnt
## toward its edges, shaded under the rolls); then, of this one: "use this one. make the paer brighter, That's all."
## The sheet: its torn sides cut out by noise down each side.
const SHEET_SHADER := "shader_type canvas_item;
uniform vec2 size = vec2(900.0, 500.0);
float h1(float x) { return fract(sin(x * 127.1) * 43758.5453); }
float n1(float x) { float i = floor(x); float f = fract(x); f = f * f * (3.0 - 2.0 * f); return mix(h1(i), h1(i + 1.0), f); }
void fragment() {
	vec2 p = UV * size;
	float o = UV.x < 0.5 ? 0.0 : 57.0;
	float xs = UV.x < 0.5 ? p.x : size.x - p.x;
	float m = 3.0 + 9.0 * n1(p.y / 37.0 + o) + 6.0 * n1(p.y / 11.0 + o + 13.0) + 3.0 * n1(p.y / 3.5 + o + 29.0) + 16.0 * pow(n1(p.y / 53.0 + o + 71.0), 5.0);
	if (xs < m) discard;
	vec3 c = texture(TEXTURE, UV * vec2(0.6, 0.55) + vec2(0.2, 0.22)).rgb * vec3(1.08, 0.95, 0.74);
	c = mix(c, vec3(0.99, 0.95, 0.84), 0.38);
	vec2 q = (UV - 0.5) * vec2(1.0, 1.2);
	c = mix(c, vec3(0.98, 0.92, 0.77), 0.45 * (1.0 - smoothstep(0.0, 0.65, length(q))));
	float e = xs - m;
	c *= mix(0.62, 1.0, smoothstep(0.0, 46.0, e));
	c = mix(c, vec3(0.5, 0.29, 0.1), 0.55 * (1.0 - smoothstep(0.0, 4.0, e)));
	float ys = min(p.y, size.y - p.y);
	c *= mix(0.55, 1.0, smoothstep(10.0, 34.0, ys));
	COLOR = vec4(c, 1.0);
}"
const ROD_OUT := 22.0   # how far a rod stands out past its roll, each end


## A rolled end of the paper, above or below the sheet: the parchment wound thick round a wooden rod, lit from
## above, a little wider than the sheet; the rod's knobbed ends stand out past it.
func _roll_end(top_roll: bool) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, ROLL_W)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.draw.connect(func() -> void:
		var w: float = c.size.x + ROLL_OVER * 2.0
		var left := -ROLL_OVER
		var cap := ROLL_W * 0.26   # (the ends seen a little from the side: half ellipses)
		var th: float = EndPaper.get_height()
		var mid := ROLL_W * 0.5
		# the paper wound round: each row lit by how it faces you, warm and darker at its rims
		for y in int(ROLL_W):
			var v: float = (y + 0.5) / ROLL_W
			var lit: float = 0.5 + 0.62 * sin(PI * v) - 0.3 * absf(v - 0.32)
			var src := Rect2(300, fmod(y * 29.0 + (0.0 if top_roll else 700.0), th - 4.0), 1400, 2)
			c.draw_texture_rect_region(EndPaper, Rect2(left + cap * 0.5, y, w - cap, 1), src, Color(lit * 1.08, lit * 0.95, lit * 0.74))
			# (your words: "the scroll rolls must also be the same colour almost": the paper's own wash of cream)
			c.draw_line(Vector2(left + cap * 0.5, y + 0.5), Vector2(left + w - cap * 0.5, y + 0.5), Color(0.99 * lit, 0.95 * lit, 0.84 * lit, 0.38))
		# the two ends of the roll: the paper's turns wound round the rod
		for end in [left + cap * 0.5, left + w - cap * 0.5]:
			var pts := PackedVector2Array()
			for i in 33:
				var a: float = TAU * i / 32.0
				pts.append(Vector2(end + cos(a) * cap * 0.5, mid + sin(a) * mid))
			c.draw_colored_polygon(pts, Color(0.88, 0.8, 0.64))
			for r in [0.42, 0.32, 0.23]:
				var ring := PackedVector2Array()
				for i in 33:
					var a: float = TAU * i / 32.0
					ring.append(Vector2(end + cos(a) * cap * r, mid + sin(a) * ROLL_W * r))
				c.draw_polyline(ring, Color(0.42, 0.27, 0.12, 0.75), 1.0, true)
			c.draw_polyline(pts, Color(0.36, 0.22, 0.09), 1.3, true)
		# the rod: a turned wooden pin through the middle of the roll, coming out of the centre of each end (your
		# words: "looks off. Doesn't look aligned": it came out from behind the end), a knob at each end
		var rr := ROLL_W * 0.2
		for s in [-1.0, 1.0]:
			var x0: float = left + cap * 0.5 if s < 0.0 else left + w - cap * 0.5
			var x1: float = x0 + s * ROD_OUT
			for y in range(int(mid - rr), int(mid + rr) + 1):
				var v: float = (y - (mid - rr)) / (2.0 * rr)
				var lit: float = 0.45 + 0.75 * sin(PI * v) - 0.3 * absf(v - 0.3)
				c.draw_line(Vector2(minf(x0, x1), y + 0.5), Vector2(maxf(x0, x1), y + 0.5), Color(0.46 * lit, 0.29 * lit, 0.15 * lit))
			# the collar where the rod leaves the roll, and the knob at its end
			for knob in [[x0 + s * 2.0, rr * 1.2, 2.5], [x1, rr * 1.45, 6.0]]:
				var kx: float = knob[0]
				var ky: float = knob[1]
				for y in range(int(mid - ky), int(mid + ky) + 1):
					var v: float = (y - (mid - ky)) / (2.0 * ky)
					var lit: float = 0.45 + 0.75 * sin(PI * v) - 0.3 * absf(v - 0.3)
					var hw: float = knob[2] * sqrt(maxf(1.0 - pow(2.0 * v - 1.0, 2.0), 0.0))
					c.draw_line(Vector2(kx - hw, y + 0.5), Vector2(kx + hw, y + 0.5), Color(0.5 * lit, 0.32 * lit, 0.16 * lit))
		c.draw_line(Vector2(left + cap * 0.5, 0.5), Vector2(left + w - cap * 0.5, 0.5), Color(0.36, 0.22, 0.09, 0.8), 1.0)
		c.draw_line(Vector2(left + cap * 0.5, ROLL_W - 0.5), Vector2(left + w - cap * 0.5, ROLL_W - 0.5), Color(0.3, 0.18, 0.07, 0.9), 1.4))
	return c


## The gold ornament under the title: a band of the guidebook's gold ring, laid straight and repeated.
func _draw_ornament(c: Control) -> void:
	var src := Rect2(8, 236, 56, 128)   # (a straight stretch of the ring's left side)
	var th := 18.0                      # the band's height on screen
	var seg: float = src.size.y * th / src.size.x
	var w: float = minf(c.size.x * 0.62, 460.0)
	var x0: float = (c.size.x - w) * 0.5
	var n := maxi(int(w / seg), 1)
	seg = w / n
	for i in n:
		c.draw_set_transform(Vector2(x0 + i * seg, (c.size.y + th) * 0.5), -PI / 2.0, Vector2.ONE)
		c.draw_texture_rect_region(EndOrnament, Rect2(0, 0, th, seg), src)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
