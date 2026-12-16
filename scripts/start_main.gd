extends Control
## The main menu (Game Design, build step 1). The candle-lit room plays behind it, looping,
## the camera drifting slowly as in a film. The menu stands on the left; each choice opens its
## own page in the same place and style. Every button answers with a sound (cut from the weapon
## recordings: assets/sounds/LICENSES.md). The game's title is still to be decided: the space
## above the menu is kept for it.

const Parchment = preload("res://scripts/ui/parchment.gd")
const UnitTypes = preload("res://scripts/battle/unit_types.gd")
const Rules = preload("res://scripts/rules/rules.gd")
const Settings = preload("res://scripts/settings.gd")
const Hud = preload("res://scripts/battle/battle_hud.gd")   # (the bubble letters and papers)
const Guidebook = preload("res://scripts/ui/guidebook.gd")
const Updater = preload("res://scripts/updater.gd")
const BATTLE_SCENE := "res://scenes/battle.tscn"
## the film, frame by frame (Godot's own video player broke it into coloured blocks)
const FRAMES := 108
const FPS := 24.0
const FILM_SIZE := Vector2(1344, 768)
const OVERLAY = preload("res://shaders/menu_overlay.gdshader")
const ITALIC = preload("res://assets/fonts/IMFellEnglish-Italic.ttf")
const SOUNDS := {
	"hover": [preload("res://assets/sounds/ui/hover.wav"), -10.0],
	"click": [preload("res://assets/sounds/ui/click.wav"), -5.0],
	"start": [preload("res://assets/sounds/ui/start_battle.wav"), -2.0],
	"back": [preload("res://assets/sounds/ui/back.wav"), -6.0],
}
const CREAM := Color(0.94, 0.88, 0.76)
const GOLD := Color(0.98, 0.79, 0.43)

var _film: TextureRect
var _frames: Array[PackedByteArray] = []   # the film's frames as JPEG (kept as they are in the export)
var _tex: ImageTexture                      # the one picture on screen, each frame put into it
var _next_img: Image                        # the next frame, decoded by a helper thread
var _next_k := -1                           # which frame that is
var _task := -1                             # the helper's task, while it runs
var _shown := -1
var _overlay: ColorRect
var _t := 0.0
var _desc: Label
var _pages := {}
var _page_key := ""
var _deep := 0.0   # how far the shade behind the menu has darkened for an open page
var _fade: ColorRect
var _leaving := false
var _last_hover := 0
var _address: LineEdit
var _status: Label
var _setup: VBoxContainer   # the Play with Friends page before you are in a game: your name, Host, Join
var _lobby: VBoxContainer   # ... and once you are: who is on which side, and Start
var _cols: Array = []       # the two sides' lists
var _side_btn: Array = []   # "Join Army 1", "Join Army 2"
var _army_edit: Array = []  # the armies' names (the host can change them)
var _start_btn: Control
var _wait: Label


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_load_settings()

	# the room, looping, a little larger than the screen so the camera can drift
	# (as JPEG, a tenth of the download a GPU-ready picture took; each is decoded only when it
	# comes next, on a helper thread, into the one picture on screen)
	for i in FRAMES:
		_frames.append(FileAccess.get_file_as_bytes("res://assets/menu/frames/f_%03d.jpg" % i))
	var first := Image.new()
	first.load_jpg_from_buffer(_frames[0])
	_tex = ImageTexture.create_from_image(first)
	_decode_next(1)
	_film = TextureRect.new()
	_film.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_film.stretch_mode = TextureRect.STRETCH_SCALE
	_film.texture = _tex
	_film.name = "Film"
	_film.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_film)

	_overlay = ColorRect.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = OVERLAY
	_overlay.material = m
	add_child(_overlay)

	_build_pages()

	# the version, in the bottom right corner of the menu (your words, 17 Dec 2026: "make sure the version is included in
	# the menu screen"), with the build it is, so two builds of one version can be told apart
	var ver := Label.new()
	ver.name = "Version"
	ver.text = version_text()
	ver.add_theme_font_override("font", Parchment.BODY_FONT)
	ver.add_theme_font_size_override("font_size", 18)
	ver.add_theme_color_override("font_color", Color(CREAM, 0.7))
	ver.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	ver.add_theme_constant_override("shadow_offset_x", 1)
	ver.add_theme_constant_override("shadow_offset_y", 1)
	ver.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ver.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 18)
	ver.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	ver.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(ver)

	_fade = ColorRect.new()
	_fade.color = Color.BLACK
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fade)
	create_tween().tween_property(_fade, "color:a", 0.0, 1.6).set_trans(Tween.TRANS_SINE)
	if _page_key == "":
		_go("main", true)

	_wire_sounds(self)
	# a newer version on GitHub: the menu asks you (your words, 12 Dec 2026)
	var up := Updater.new()
	add_child(up)
	up.found.connect(_offer_update.bind(up))
	up.check()
	var net = _net()
	if net != null:
		net.changed.connect(func(t: String) -> void:
			_status.text = t
			_refresh_lobby())
		net.roster_changed.connect(_refresh_lobby)
		_refresh_lobby()
		if net.lost_text != "":
			_status.text = net.lost_text
			net.lost_text = ""
			_go("friend")


## Decode frame k of the film on a helper thread.
func _decode_next(k: int) -> void:
	_next_k = k
	var bytes: PackedByteArray = _frames[k]
	_task = WorkerThreadPool.add_task(func():
		var img := Image.new()
		img.load_jpg_from_buffer(bytes)
		_next_img = img)


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


# ---------------------------------------------------------------- the camera

## A slow film camera: drifting a little sideways and up and down, easing in and out, with
## the faintest roll. Never so far that an edge of the picture shows.
func _process(delta: float) -> void:
	_t += delta
	var k := int(_t * FPS) % FRAMES
	if k != _shown and _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		# the next frame is ready (a slow computer shows each a moment longer, never stalls)
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		if _next_img != null and not _next_img.is_empty():
			_tex.update(_next_img)
		_shown = k
		_decode_next((k + 1) % FRAMES)
	var vp := size
	var cover := maxf(vp.x / FILM_SIZE.x, vp.y / FILM_SIZE.y)
	var zoom := 1.075 + 0.02 * sin(_t * TAU / 47.0)
	var sz := FILM_SIZE * cover * zoom
	var off := Vector2(sin(_t * TAU / 31.0) * 0.012 * vp.x, sin(_t * TAU / 43.0 + 1.3) * 0.01 * vp.y)
	_film.size = sz
	_film.pivot_offset = sz * 0.5
	_film.position = (vp - sz) * 0.5 + off
	_film.rotation = deg_to_rad(0.25) * sin(_t * TAU / 59.0)
	(_overlay.material as ShaderMaterial).set_shader_parameter("res", vp)


# ---------------------------------------------------------------- the pages

## The menu column on the left. Each choice opens its own page in the same place and the same
## style (no boxes on top of the film); Back, or Esc, returns.
func _build_pages() -> void:
	var holder := Control.new()
	holder.name = "Pages"
	holder.anchor_top = 0.5
	holder.anchor_bottom = 0.5
	holder.offset_left = 120
	holder.offset_top = -290   # above the candle, which stays in sight; the title will go above it
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(holder)
	_pages["main"] = _main_page()
	_pages["battle"] = _battle_page()
	_pages["friend"] = _friend_page()
	_pages["settings"] = _settings_page()
	for k in _pages:
		holder.add_child(_pages[k])
		_pages[k].visible = false

	var hint := Label.new()
	hint.text = "In battle, F1 opens the guide."
	hint.add_theme_font_override("font", ITALIC)
	hint.add_theme_font_size_override("font_size", 16)
	hint.add_theme_color_override("font_color", Color(CREAM, 0.42))
	hint.anchor_top = 1.0
	hint.anchor_bottom = 1.0
	hint.offset_left = 120
	hint.offset_top = -56
	add_child(hint)


## "Version 0.6  ·  build of 17 Dec 2026, 00:52" (the build's time, on this computer's clock); the version alone in a
## build without a number.
static func version_text() -> String:
	var s := "Version " + Updater.current()
	var b := str(Updater.build())
	if b.length() == 12:
		var months := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
		var t := Time.get_unix_time_from_datetime_dict({"year": int(b.substr(0, 4)), "month": int(b.substr(4, 2)), "day": int(b.substr(6, 2)), "hour": int(b.substr(8, 2)), "minute": int(b.substr(10, 2)), "second": 0})
		var d := Time.get_datetime_dict_from_unix_time(t + int(Time.get_time_zone_from_system().get("bias", 0)) * 60)
		s += "  ·  build of %d %s %d, %02d:%02d" % [d["day"], months[clampi(int(d["month"]) - 1, 0, 11)], d["year"], d["hour"], d["minute"]]
	return s


## A newer version is out: a page asks whether to update now. On yes the game downloads its setup,
## which puts the new version in and opens the game again.
func _offer_update(v: String, url: String, rebuild: bool, up) -> void:
	if _page_key != "main" or url == "" or _pages.has("update"):
		return
	var p := _page()
	if rebuild:
		# (the same version built again with changes: your words, 17 Dec 2026, "even though it's the same version")
		_heading(p, "An update", "A newer build of version %s is out, with changes made since yours." % v)
	else:
		_heading(p, "A new version", "Version %s is out. You have %s." % [v, Updater.current()])
	var line := _text("Update now? The game downloads it, closes, puts it in and opens again. Your settings are kept.", 20, 0.8)
	p.add_child(line)
	p.add_child(_gap(16))
	var going := [false]
	p.add_child(_menu_item("Update now", 30, func() -> void:
		if going[0]:
			return
		going[0] = true
		line.text = "Starting the download..."
		up.download(url)))
	p.add_child(_menu_item("Later", 26, func() -> void: _go("main")))
	up.progress.connect(func(t: String) -> void: line.text = t)
	up.failed.connect(func(t: String) -> void:
		line.text = t
		going[0] = false)
	_pages["main"].get_parent().add_child(p)
	p.visible = false
	_pages["update"] = p
	_wire_sounds(p)
	_go("update")


func _page() -> VBoxContainer:
	var p := VBoxContainer.new()
	p.add_theme_constant_override("separation", 0)
	p.custom_minimum_size = Vector2(620, 0)
	return p


## A page's heading: its name, a line under it in italics, and a short gold rule.
func _heading(p: VBoxContainer, title: String, sub: String) -> void:
	var t := Label.new()
	t.text = title
	t.add_theme_font_override("font", Parchment.TITLE_FONT)
	t.add_theme_font_size_override("font_size", 54)
	t.add_theme_color_override("font_color", GOLD)
	t.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55))
	t.add_theme_constant_override("outline_size", 6)
	p.add_child(t)
	if sub != "":
		var s := _text(sub, 20, 0.72, ITALIC)
		p.add_child(s)
	p.add_child(_gap(10))
	var rule := ColorRect.new()
	rule.color = Color(GOLD, 0.5)
	rule.custom_minimum_size = Vector2(72, 1)
	rule.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	p.add_child(rule)
	p.add_child(_gap(18))


func _text(s: String, px: int, alpha: float, font: Font = null) -> Label:
	var l := Label.new()
	l.text = s
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(600, 0)
	l.add_theme_font_override("font", font if font != null else Parchment.BODY_FONT)
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", Color(CREAM, alpha))
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	l.add_theme_constant_override("shadow_offset_y", 1)
	return l


func _main_page() -> VBoxContainer:
	var p := _page()
	var items := [
		["Battle", "battle", "Two equal armies, man for man. Only your manoeuvres decide it."],
		["Play with Friends", "friend", "One of you hosts, the others join, all on Radmin VPN. Up to %d on each side." % 4],
		["Guide", "guide", "The Commander's Book: how the armies fight, and every order you can give."],
		["Settings", "settings", "The battle, the map, orders heard, sound and screen."],
		["Quit", "quit", "Leave the field."],
	]
	for it in items:
		var key: String = it[1]
		var item := _menu_item(it[0], 46, func() -> void: _choose(key), it[2])
		item.get_child(0).name = key.capitalize()
		if key == "quit":
			item.get_child(0).set_meta("sound", "none")   # it has its own, as the screen fades
		p.add_child(item)
	p.add_child(_gap(10))
	_desc = _text("", 19, 0.72, ITALIC)
	_desc.modulate.a = 0.0
	p.add_child(_desc)
	return p


func _battle_page() -> VBoxContainer:
	var p := _page()
	_heading(p, "Battle", "Against the AI")
	var t: Dictionary = UnitTypes.TYPES
	var foot: int = 6 * int(t["infantry"]["men"]) + int(t["archers"]["men"])
	p.add_child(_text("Two equal armies, man for man. Only your manoeuvres can decide it.", 20, 0.88))
	p.add_child(_gap(10))
	p.add_child(_text(("Each army:\n"
		+ "      Infantry 1 to 6, %s men each, in one line\n" % _thousands(int(t["infantry"]["men"]))
		+ "      Archers 1, %s men, behind the centre\n" % _thousands(int(t["archers"]["men"]))
		+ "      Mobile Unit, %s riders (one for every 8 foot)\n" % _thousands(foot / 8)
		+ "      Every group has its own general, riding behind it"), 19, 0.75))
	p.add_child(_gap(16))
	var how := _menu_item("Settings  ›", 26, func() -> void:
		_settings_from = "battle"
		_go("settings"))
	how.get_child(0).name = "BattleSettings"
	p.add_child(how)
	p.add_child(_text("Messengers, the enemy's danger bars, names and banners: kept for every battle.", 17, 0.6, ITALIC))
	p.add_child(_gap(16))
	var start := _menu_item("Start battle", 40, _start)
	start.get_child(0).name = "Start"
	start.get_child(0).set_meta("sound", "start")
	p.add_child(start)
	p.add_child(_menu_item("Back", 30, _back))
	return p


var _name_edit: LineEdit

func _friend_page() -> VBoxContainer:
	var p := _page()
	_heading(p, "Play with Friends", "Everyone on Radmin VPN")
	_setup = VBoxContainer.new()
	_setup.add_theme_constant_override("separation", 0)
	_setup.add_child(_text("One of you hosts and gives the others their address. They type it in and join. Then everyone picks a side, up to %d on each, and the host starts the battle." % 4, 19, 0.8))
	_setup.add_child(_gap(14))
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 18)
	var nl := _text("Your name", 21, 0.8)
	nl.custom_minimum_size = Vector2(130, 0)
	name_row.add_child(nl)
	_name_edit = _line_edit("Your name", 260)
	_name_edit.name = "PlayerName"
	_name_edit.max_length = 20
	_name_edit.text = _net().my_name if _net() != null else "Player"
	name_row.add_child(_name_edit)
	_setup.add_child(name_row)
	_setup.add_child(_gap(10))
	var host := _menu_item("Host", 40, _host)
	host.get_child(0).name = "Host"
	_setup.add_child(host)
	_setup.add_child(_gap(6))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	_address = _line_edit("Host's address, e.g. 26.12.34.56", 380)
	_address.name = "Address"
	_address.text_submitted.connect(func(_t: String) -> void: _join())
	row.add_child(_address)
	var join := _menu_item("Join", 40, _join)
	join.get_child(0).name = "Join"
	join.custom_minimum_size.x = 160
	row.add_child(join)
	_setup.add_child(row)
	p.add_child(_setup)

	# once you are in a game: the two sides, side by side
	_lobby = VBoxContainer.new()
	_lobby.add_theme_constant_override("separation", 0)
	_lobby.visible = false
	var sides := HBoxContainer.new()
	sides.add_theme_constant_override("separation", 40)
	_cols = []
	_side_btn = []
	for side in 2:
		var col := VBoxContainer.new()
		col.custom_minimum_size = Vector2(280, 0)
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 10)
		var army := _line_edit("Army %d" % (side + 1), 200)
		army.name = "ArmyName%d" % side
		army.max_length = 20
		army.add_theme_font_override("font", Parchment.TITLE_FONT)
		army.add_theme_font_size_override("font_size", 30)
		army.add_theme_color_override("font_color", GOLD)
		army.add_theme_color_override("font_uneditable_color", GOLD)
		army.tooltip_text = "Name this army whatever you like"
		army.text_submitted.connect(func(t: String) -> void: _net().name_army(side, t))
		army.focus_exited.connect(func() -> void:
			if _net() != null and _net().is_host:
				_net().name_army(side, army.text))
		head.add_child(army)
		_army_edit.append(army)
		var title := _text("", 21, 0.75)
		title.custom_minimum_size = Vector2(60, 0)
		title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head.add_child(title)
		col.add_child(head)
		var b := _menu_item("Join", 26, func() -> void: _net().choose_side(side))
		b.custom_minimum_size.x = 280
		b.get_child(0).size.x = 280
		b.get_child(0).name = "Side%d" % side
		col.add_child(b)
		var names := _text("", 21, 0.9)
		names.custom_minimum_size = Vector2(280, 4 * 30)
		col.add_child(names)
		_cols.append([title, names])
		_side_btn.append(b)
		sides.add_child(col)
	_lobby.add_child(sides)
	_lobby.add_child(_gap(12))
	_wait = _text("", 19, 0.8, ITALIC)
	_lobby.add_child(_wait)
	_lobby.add_child(_gap(8))
	_start_btn = _menu_item("Start the battle", 40, func() -> void:
		_leave(func() -> void: _net().start_battle(), "start"))
	_start_btn.get_child(0).name = "StartBattle"
	_start_btn.get_child(0).set_meta("sound", "none")
	_lobby.add_child(_start_btn)
	p.add_child(_lobby)

	p.add_child(_gap(10))
	_status = _text("", 19, 0.85, ITALIC)
	_status.name = "Status"
	p.add_child(_status)
	p.add_child(_gap(14))
	p.add_child(_menu_item("Back", 30, _back))
	return p


func _line_edit(hint: String, w: float) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = hint
	e.custom_minimum_size = Vector2(w, 44)
	e.add_theme_font_override("font", Parchment.BODY_FONT)
	e.add_theme_font_size_override("font_size", 21)
	e.add_theme_color_override("font_color", CREAM)
	e.add_theme_color_override("font_placeholder_color", Color(CREAM, 0.4))
	e.add_theme_color_override("caret_color", GOLD)
	e.add_theme_color_override("selection_color", Color(GOLD, 0.3))
	for s in ["normal", "focus", "read_only"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0, 0, 0, 0.28)
		sb.border_color = Color(GOLD, 0.85 if s == "focus" else 0.45)
		sb.border_width_bottom = 1
		sb.content_margin_left = 10
		sb.content_margin_right = 10
		e.add_theme_stylebox_override(s, sb)
	return e


## The Play with Friends page as the game stands: who is on which side, what you can do.
func _refresh_lobby() -> void:
	if not is_inside_tree():
		return   # (the menu closing: the battle is starting)
	var net = _net()
	if _lobby == null or net == null:
		return
	var inside: bool = net.connected()
	_setup.visible = not inside
	_lobby.visible = inside
	if not inside:
		return
	var my_id: int = 1 if net.is_host else multiplayer.get_unique_id()
	var mine = net._entry(my_id)
	var in_battle: bool = mine != null and int(mine["seat"]) >= 0
	for side in 2:
		var on: Array = net.on_side(side)
		_cols[side][0].text = "%d/%d" % [on.size(), net.MAX_PER_SIDE]
		var ed: LineEdit = _army_edit[side]
		ed.editable = net.is_host
		if not ed.has_focus():
			ed.text = net.army_names[side]
		var sb := ed.get_theme_stylebox("normal").duplicate() as StyleBoxFlat
		sb.border_width_bottom = 1 if net.is_host else 0
		sb.bg_color = Color(0, 0, 0, 0.28 if net.is_host else 0.0)
		ed.add_theme_stylebox_override("read_only", sb)
		var lines := []
		for e in on:
			var t: String = e["name"]
			if int(e["id"]) == my_id:
				t += "  (you)"
			elif int(e["id"]) == 1:
				t += "  (host)"
			if not bool(e["here"]):
				t += "  (left)"
			lines.append(t)
		if lines.is_empty():
			lines = ["The AI"]
		_cols[side][1].text = "\n".join(lines)
		_side_btn[side].visible = not in_battle and net.me != side and on.size() < net.MAX_PER_SIDE
		(_side_btn[side].get_child(0) as Button).text = "Join %s" % net.army_names[side]
	_start_btn.visible = net.is_host
	if net.is_host:
		_wait.text = "Click an army's name to rename it. When everyone is on a side, start the battle. A side with nobody on it is the AI's. Two or more on a side share its army: the first takes the left wing, the next the part to their right."
	elif in_battle:
		_wait.text = "A battle is under way."
	else:
		_wait.text = "Waiting for the host to start the battle. Two or more on a side share its army: the first takes the left wing, the next the part to their right."


## Every setting in one place (Game Design 15), in four parts. The list scrolls where it stands,
## in the menu's own column, with no box: the lines fade out at its top and bottom edges, a
## thin gold mark on its right shows how far down you are, and the line under it says what the
## setting under the mouse does. The same settings are kept for every battle, and alone against
## the AI each can be changed in the battle too (its Settings panel, or the keys).
const SECTIONS := [
	["The battle", [
		["messengers", "Messengers carry orders", ["Off", "On"],
			"Your orders ride to each general and take time to arrive; a rider can be caught on the way. Off: orders arrive at once."],
		["enemy_bars", "The enemy's danger bars", ["Hidden", "Shown"],
			"How near each enemy group is to falling back or fleeing. Hidden by default: a general can only guess. Never shown against a friend."],
		["news", "Battle news", ["Hidden", "Shown"],
			"The list of what has happened, at the bottom right of the battle screen."],
	]],
	["The map", [
		["names", "Group names", ["Hidden", "Shown"], "Each group's name over its symbol. The symbols are enough once you know them. (N in battle)"],
		["banners", "Banners", ["Hidden", "Shown"], "The generals' banners. A banner fades where it lies over men and under the mouse. (B in battle)"],
		["commander_names", "Commanders' names", ["Hidden", "Shown"], "Each general's name on a small plaque on his banner's crossbar."],
		["tilted", "Camera", ["Straight down", "Tilted"], "Tilted: looking across the field as a man on a rise would. Straight down: a plan of the field. (V in battle)"],
		["worn", "Group look", ["Plain colours", "Worn paint"], "Worn paint: each group a solid block of old, chipped painted metal, deep green and deep maroon. Plain colours: flat, bright and clean."],
		["see_through", "Symbols", ["Solid", "See-through"], "Solid: each group a solid block until you zoom in far enough to see its men. See-through: as you zoom in, the blocks fade and the men show beneath them."],
		["rounded", "Piece edges", ["Sharp", "Rounded"], "Sharp: each group's pieces are crisp blocks with a narrow bevel. Rounded: their corners and edges are smoothed into soft, noticeably curved shapes."],
		["move_marks", "Where your groups are going", ["Hidden", "Shown"], "A soft glowing outline of the place each of your groups was ordered to, and a fainter way to it from the group, until it stands there. Helps you line the next group up beside it."],
	]],
	["Orders heard", [
		["speech", "Generals' words", ["Not shown", "Speech bubbles"], "What the generals say as orders reach them and as the fight goes, in bubbles over their banners."],
		["bubble_font", "Bubble letters", [], "The hand the bubbles are written in."],
		["bubble_paper", "Bubble paper", [], "Clean white, or parchment."],
	]],
	["Sound and screen", [
		["master", "Sound", [], "Every sound in the game."],
		["ui", "Menu sounds", [], "The ticks and knocks of the menus and buttons."],
		["battle", "Battle sounds", [], "The fighting, the hooves, the arrows and the marching, heard where you look."],
		["full", "Full screen", ["Off", "On"], "The game fills the whole screen."],
	]],
]
const SCROLL_TOP := 160.0   # the list starts this far below the top of the page (under the heading)
var _set_desc: Label
var _set_scroll: ScrollContainer
var _set_mask: TextureRect
var _settings_from := "main"   # the page Settings was opened from, which Back returns to


func _settings_page() -> VBoxContainer:
	var p := _page()
	_heading(p, "Settings", "Kept for every battle")
	# the list, masked so its lines fade out at the top and bottom edges (the mask's alpha cuts
	# what is drawn inside it; the film behind stays untouched)
	_set_mask = TextureRect.new()
	_set_mask.name = "SettingsList"
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.07, 0.9, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 0), Color.WHITE, Color.WHITE, Color(1, 1, 1, 0)])
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(0, 1)
	gt.width = 4
	gt.height = 256
	_set_mask.texture = gt
	_set_mask.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_set_mask.stretch_mode = TextureRect.STRETCH_SCALE
	_set_mask.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	_set_mask.custom_minimum_size = Vector2(660, 400)
	p.add_child(_set_mask)
	_set_scroll = ScrollContainer.new()
	_set_scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	_set_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_style_scroll(_set_scroll.get_v_scroll_bar())
	_set_mask.add_child(_set_scroll)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 0)
	list.custom_minimum_size = Vector2(640, 0)
	_set_scroll.add_child(list)
	list.add_child(_gap(18))   # (so the first heading starts clear of the faded edge)
	for sec in SECTIONS:
		_section(list, sec[0])
		for row in sec[1]:
			list.add_child(_setting_row(row))
		list.add_child(_gap(16))
	list.add_child(_gap(30))
	# what the setting under the mouse does
	_set_desc = _text("", 18, 0.72, ITALIC)
	_set_desc.custom_minimum_size = Vector2(600, 64)
	_set_desc.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	p.add_child(_gap(6))
	p.add_child(_set_desc)
	p.add_child(_menu_item("Back", 30, _back))
	resized.connect(_fit_settings)
	_fit_settings.call_deferred()
	return p


## The list is as tall as the screen allows: from under the heading to above the line that
## explains, the Back button and the hint at the bottom.
func _fit_settings() -> void:
	if _set_mask == null:
		return
	var page_top := size.y * 0.5 - 290.0
	var h := size.y - page_top - SCROLL_TOP - 64.0 - 6.0 - 42.0 - 78.0
	_set_mask.custom_minimum_size.y = clampf(h, 220.0, 620.0)


## A part's name in gold small capitals, a gilt rule fading to the right under it.
func _section(list: VBoxContainer, title: String) -> void:
	var t := Label.new()
	t.text = title.to_upper()
	t.add_theme_font_override("font", Parchment.TITLE_FONT)
	t.add_theme_font_size_override("font_size", 21)
	t.add_theme_color_override("font_color", Color(GOLD, 0.92))
	t.add_theme_constant_override("outline_size", 4)
	t.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.5))
	# letter-spaced, as small capitals on a title page
	var fv := FontVariation.new()
	fv.base_font = Parchment.TITLE_FONT
	fv.spacing_glyph = 3
	t.add_theme_font_override("font", fv)
	list.add_child(t)
	list.add_child(_gap(4))
	var rule := TextureRect.new()
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	g.colors = PackedColorArray([Color(GOLD, 0.75), Color(GOLD, 0.3), Color(GOLD, 0.0)])
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.width = 256
	gt.height = 2
	rule.texture = gt
	rule.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rule.stretch_mode = TextureRect.STRETCH_SCALE
	rule.custom_minimum_size = Vector2(560, 1)
	rule.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	list.add_child(rule)
	list.add_child(_gap(8))


## One setting: its name, then ‹ its value ›. Its value is read from the settings kept for
## every battle and written back the moment it changes.
func _setting_row(spec: Array) -> Control:
	var key: String = spec[0]
	var about: String = spec[3]
	var options: Array = (spec[2] as Array).duplicate()
	var now := 0
	var changed: Callable
	var font_for := Callable()
	match key:
		"master", "ui", "battle":
			for v in range(0, 101, 10):
				options.append("%d%%" % v)
			now = clampi(roundi(float(Settings.get_v("sound", key)) / 10.0), 0, 10)
			changed = func(i: int) -> void:
				Settings.put("sound", key, i * 10)
				_apply_settings()
		"full":
			now = 1 if bool(Settings.get_v("screen", "full")) else 0
			changed = func(i: int) -> void:
				Settings.put("screen", "full", i == 1)
				_apply_settings()
		"speech":
			now = 0 if String(Settings.get_v("battle", "speech")) == "off" else 1
			changed = func(i: int) -> void: Settings.put("battle", "speech", "bubbles" if i == 1 else "off")
		"bubble_font", "bubble_paper":
			var list: Array = Hud.BUBBLE_FONTS if key == "bubble_font" else Hud.BUBBLE_PAPERS
			var held := String(Settings.get_v("battle", key))
			for i in list.size():
				options.append(list[i]["name"])
				if list[i]["name"] == held:
					now = i
			changed = func(i: int) -> void: Settings.put("battle", key, list[i]["name"])
			if key == "bubble_font":   # each hand shown in itself
				font_for = func(i: int) -> Font: return load(Hud.BUBBLE_FONTS[i]["path"])
		_:
			now = 1 if bool(Settings.get_v("battle", key)) else 0
			changed = func(i: int) -> void: Settings.put("battle", key, i == 1)
	var row := _choice(spec[1], options, now, changed, font_for)
	row.name = key.capitalize().replace(" ", "")
	# the line under the list says what it does; its name brightens
	var name_l: Label = row.get_child(0)
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	var on := func(yes: bool) -> void:
		name_l.add_theme_color_override("font_color", Color(1.0, 0.9, 0.7) if yes else Color(CREAM, 0.85))
		if yes:
			_set_desc.text = about
	row.mouse_entered.connect(func() -> void: on.call(true))
	row.mouse_exited.connect(func() -> void: on.call(false))
	for c in row.get_children():
		if c is Button:
			c.mouse_entered.connect(func() -> void: on.call(true))
	return row


## The scroll mark: a hair-thin gold line, brighter where you are.
func _style_scroll(bar: VScrollBar) -> void:
	bar.custom_minimum_size.x = 5
	var track := StyleBoxFlat.new()
	track.bg_color = Color(GOLD, 0.12)
	track.content_margin_left = 3
	track.content_margin_right = 3
	track.set_expand_margin_all(0)
	var grab := StyleBoxFlat.new()
	grab.bg_color = Color(GOLD, 0.6)
	grab.set_corner_radius_all(2)
	var grab_hi := grab.duplicate()
	grab_hi.bg_color = Color(GOLD, 0.95)
	bar.add_theme_stylebox_override("scroll", track)
	bar.add_theme_stylebox_override("scroll_focus", track)
	bar.add_theme_stylebox_override("grabber", grab)
	bar.add_theme_stylebox_override("grabber_highlight", grab_hi)
	bar.add_theme_stylebox_override("grabber_pressed", grab_hi)


## A setting in the menu's own style: its name, then ‹ the choice › with arrows either side
## (clicking the choice itself moves on to the next).
func _choice(text: String, options: Array, now: int, changed: Callable, font_for := Callable()) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.custom_minimum_size = Vector2(0, 46)
	var l := _text(text, 20, 0.85)
	l.custom_minimum_size = Vector2(290, 0)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	var value := Button.new()
	var at := [now]
	var show := func() -> void:
		value.text = options[at[0]]
		if font_for.is_valid():   # (a choice of letters, shown in itself)
			value.add_theme_font_override("font", font_for.call(at[0]))
	var step := func(by: int) -> void:
		at[0] = posmod(at[0] + by, options.size())
		show.call()
		changed.call(at[0])
	var left := _arrow("‹", func() -> void: step.call(-1))
	row.add_child(left)
	_style_plain(value, 22, GOLD, Color(1.0, 0.88, 0.6))
	value.custom_minimum_size = Vector2(210, 40)
	value.alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.pressed.connect(func() -> void: step.call(1))
	row.add_child(value)
	row.add_child(_arrow("›", func() -> void: step.call(1)))
	show.call()
	return row


func _arrow(t: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = t
	_style_plain(b, 40, Color(CREAM, 0.75), GOLD)
	b.custom_minimum_size = Vector2(34, 40)
	b.pressed.connect(cb)
	return b


func _style_plain(b: Button, px: int, col: Color, hover: Color) -> void:
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", Parchment.TITLE_FONT)
	b.add_theme_font_size_override("font_size", px)
	for c in ["font_color", "font_focus_color"]:
		b.add_theme_color_override(c, col)
	for c in ["font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(c, hover)
	b.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55))
	b.add_theme_constant_override("outline_size", 5)
	for s in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		b.add_theme_stylebox_override(s, StyleBoxEmpty.new())


## One line of the menu: large type, and on hover it turns gold and steps right while a gold
## rule draws in at its left.
func _menu_item(text: String, px: int, cb: Callable, about := "") -> Control:
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(440, px * 1.4)
	var b := Button.new()
	b.text = text
	_style_plain(b, px, CREAM, GOLD)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.size = Vector2(440, px * 1.4)
	if text == "Back":
		b.set_meta("sound", "none")   # _back plays its own
	holder.add_child(b)
	var rule := ColorRect.new()
	rule.color = GOLD
	rule.position = Vector2(-34, px * 0.72)
	rule.size = Vector2(0, 1.5)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(rule)
	b.mouse_entered.connect(func() -> void:
		_hover_item(b, rule, true)
		if about != "":
			_desc.text = about
			create_tween().tween_property(_desc, "modulate:a", 1.0, 0.2))
	b.mouse_exited.connect(func() -> void:
		_hover_item(b, rule, false)
		if about != "":
			create_tween().tween_property(_desc, "modulate:a", 0.0, 0.25))
	b.pressed.connect(cb)
	return holder


func _hover_item(b: Button, rule: ColorRect, on: bool) -> void:
	var tw := create_tween().set_parallel()
	tw.tween_property(b, "position:x", 14.0 if on else 0.0, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(rule, "size:x", 24.0 if on else 0.0, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _choose(key: String) -> void:
	_settings_from = "main"
	if key == "guide":
		_open_guide()
	elif key == "quit":
		_leave(func() -> void: get_tree().quit(), "back")
	else:
		_go(key)


## The guidebook, open over the menu (Game Design 13.1).
func _open_guide() -> void:
	if find_child("Guidebook", false, false) != null:
		return
	var g := Guidebook.new()
	g.name = "Guidebook"
	add_child(g)


func _back() -> void:
	_play("back")
	if _page_key == "friend" and _net() != null and _net().active:
		_net().stop()   # leaving the game
		_status.text = ""
		_refresh_lobby()
	_go(_settings_from if _page_key == "settings" else "main")


## Shows a page: the one open fades out, then the new one's lines come in one after another.
func _go(key: String, first := false) -> void:
	var old: Control = _pages.get(_page_key)
	var mat := _overlay.material as ShaderMaterial
	create_tween().tween_method(func(v: float) -> void:
		_deep = v
		mat.set_shader_parameter("deep", v), _deep, 0.0 if key == "main" else 1.0, 0.5).set_trans(Tween.TRANS_SINE)
	_page_key = key
	var p: VBoxContainer = _pages[key]
	var tw := create_tween()
	if old != null and old != p:
		tw.tween_property(old, "modulate:a", 0.0, 0.14)
		tw.tween_callback(func() -> void: old.visible = false)
	tw.tween_callback(func() -> void:
		p.visible = true
		p.modulate.a = 1.0
		var i := 0
		for c in p.get_children():
			if not (c is CanvasItem) or c == _desc:
				continue
			# every line comes in: a little from the left, fading up
			c.modulate.a = 0.0
			var t2 := create_tween().set_parallel()
			var d := (0.6 if first else 0.0) + i * (0.1 if first else 0.035)
			t2.tween_property(c, "modulate:a", 1.0, 0.5 if first else 0.3).set_delay(d)
			for b in ([] if c is Container else c.get_children()):
				if b is Button:
					b.position.x = -16.0
					t2.tween_property(b, "position:x", 0.0, 0.7 if first else 0.4).set_delay(d).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			i += 1)


func _thousands(n: int) -> String:
	return "%d,%03d" % [n / 1000, n % 1000] if n >= 1000 else str(n)


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_pressed() and (event as InputEventKey).keycode == KEY_ESCAPE and _page_key != "main":
		_back()
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- sound

## Every button in the menu: a soft tick when the mouse comes onto it, a knock when pressed
## (or its own sound, set as the "sound" meta).
func _wire_sounds(n: Node) -> void:
	for c in n.get_children():
		_wire_sounds(c)
	if n is BaseButton:
		var b := n as BaseButton
		b.mouse_entered.connect(func() -> void:
			if not b.disabled:
				_play("hover"))
		var snd: String = b.get_meta("sound", "click")
		if snd != "none":
			b.pressed.connect(func() -> void: _play(snd))


func _play(key: String) -> void:
	if key == "hover":
		if Time.get_ticks_msec() - _last_hover < 60:
			return
		_last_hover = Time.get_ticks_msec()
	var p := AudioStreamPlayer.new()
	p.stream = SOUNDS[key][0]
	p.volume_db = SOUNDS[key][1]
	p.bus = "UI"
	# on the root, so a sound carries on when the scene changes
	get_tree().root.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


func _load_settings() -> void:
	for bus in ["UI", "Battle"]:
		if AudioServer.get_bus_index(bus) == -1:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, bus)
			AudioServer.set_bus_send(i, "Master")
	_apply_settings()


func _apply_settings() -> void:
	for pair in [["Master", "master"], ["UI", "ui"], ["Battle", "battle"]]:
		var i := AudioServer.get_bus_index(pair[0])
		var v: float = float(Settings.get_v("sound", pair[1])) / 100.0
		AudioServer.set_bus_mute(i, v <= 0.0)
		AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.0001)))
	var full: bool = Settings.get_v("screen", "full")
	var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if full else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.window_get_mode() != mode and DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(mode)


# ---------------------------------------------------------------- leaving

func _gap(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


func _net():
	return get_node_or_null("/root/Net")


## Fades to black, then does what was chosen.
func _leave(then: Callable, snd := "") -> void:
	if _leaving:
		return
	_leaving = true
	if snd != "":
		_play(snd)
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0, 0.7).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(then)


func _start() -> void:
	_leave(func() -> void:
		if _net() != null:
			_net().stop()   # alone, against the AI
		get_tree().change_scene_to_file(BATTLE_SCENE))


func _host() -> void:
	_net().set_name_to(_name_edit.text)
	var err: String = _net().host()
	if err != "":
		_status.text = err
		return
	var where: Array = _net().my_addresses()
	_status.text = ("Give the others your address: %s\n(If Windows asks, let the game through its firewall.)"
		% (where[0] if not where.is_empty() else "your Radmin VPN address"))
	_refresh_lobby()


func _join() -> void:
	_net().set_name_to(_name_edit.text)
	var err: String = _net().join(_address.text)
	_status.text = err if err != "" else "Joining %s ..." % _address.text.strip_edges()
