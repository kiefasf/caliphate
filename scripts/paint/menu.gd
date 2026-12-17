extends Control
## The Painted World's menu (a placeholder, 17 Dec 2026: "So you'll need to add a placeholder menu"). Your
## worlds, each saved: play one alone, or host it for a friend, who joins with your Radmin VPN address. Your
## friend can join, leave and join again whenever they like: their robot waits in your save. When a new version
## is out, the menu says so and puts it in (scripts/paint/pw_updater.gd).

const Updater = preload("res://scripts/paint/pw_updater.gd")

var status: Label
var list: VBoxContainer
var update_box: HBoxContainer
var update_text: Label
var update_btn: Button
var update_bar: ProgressBar
var updater: Node
var _update_url := ""


func _ready() -> void:
	get_window().title = "Warstrategy Painted World"
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.13, 0.14)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(centre)
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(720, 0)
	col.add_theme_constant_override("separation", 12)
	centre.add_child(col)

	var title := _label("Warstrategy  ·  Painted World", 40, Color(0.95, 0.78, 0.42))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)

	update_box = HBoxContainer.new()
	update_box.visible = false
	update_text = _label("", 18, Color(0.6, 1.0, 0.6))
	update_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	update_box.add_child(update_text)
	update_btn = _button("Update now", _update)
	update_box.add_child(update_btn)
	col.add_child(update_box)
	update_bar = ProgressBar.new()
	update_bar.visible = false
	update_bar.custom_minimum_size = Vector2(0, 22)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.95, 0.78, 0.42)
	fill.set_corner_radius_all(4)
	update_bar.add_theme_stylebox_override("fill", fill)
	col.add_child(update_bar)

	var name_row := HBoxContainer.new()
	name_row.add_child(_label("Your name", 18))
	var name_edit := LineEdit.new()
	name_edit.text = World.my_name
	name_edit.max_length = 20
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.text_changed.connect(func(t: String): World.set_name_to(t))
	name_row.add_child(name_edit)
	col.add_child(name_row)

	col.add_child(_label("Your worlds", 24, Color(0.95, 0.78, 0.42)))
	list = VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	col.add_child(list)
	var new_row := HBoxContainer.new()
	var new_name := LineEdit.new()
	new_name.placeholder_text = "A name for a new world"
	new_name.max_length = 30
	new_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	new_row.add_child(new_name)
	new_row.add_child(_button("Make a new world", func():
		World.new_save(new_name.text)
		new_name.text = ""
		_fill_list()))
	col.add_child(new_row)

	col.add_child(_label("Join a friend's world", 24, Color(0.95, 0.78, 0.42)))
	var join_row := HBoxContainer.new()
	var address := LineEdit.new()
	address.placeholder_text = "Their Radmin VPN address (26.x.x.x)"
	address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_row.add_child(address)
	join_row.add_child(_button("Join", func():
		var err: String = World.join(address.text)
		if err != "":
			status.text = err))
	col.add_child(join_row)

	status = _label(World.lost_text, 18, Color(1.0, 0.85, 0.5))
	status.autowrap_mode = TextServer.AUTOWRAP_WORD
	col.add_child(status)
	World.lost_text = ""
	World.changed.connect(func(t: String): status.text = t)

	col.add_child(_button("Quit", func(): get_tree().quit()))
	var ver := _label("Version %s (build %d)" % [Updater.current(), Updater.build()], 14, Color(0.6, 0.7, 0.7))
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	col.add_child(ver)
	_fill_list()

	updater = Updater.new()
	add_child(updater)
	updater.found.connect(_found)
	updater.fraction.connect(func(f: float):
		update_bar.visible = true
		update_bar.indeterminate = f < 0.0
		if f >= 0.0:
			update_bar.value = f * 100.0)
	updater.progress.connect(func(t: String): update_text.text = t)
	updater.failed.connect(func(t: String):
		update_text.text = t
		update_bar.visible = false
		update_btn.disabled = false)
	updater.check()


func _fill_list() -> void:
	for c in list.get_children():
		c.queue_free()
	var saves: Array = World.list_saves()
	if saves.is_empty():
		list.add_child(_label("No worlds yet: name one below and make it.", 16, Color(0.7, 0.8, 0.8)))
	for s in saves:
		var row := HBoxContainer.new()
		var h: float = s["hour"]
		var who: Array = s["players"]
		var text := "%s      seed %d   %02d:%02d" % [s["name"], s["seed"], int(h), int(fmod(h, 1.0) * 60.0)]
		if not who.is_empty():
			text += "   robots: " + ", ".join(who)
		var l := _label(text, 18)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		var slot: String = s["slot"]
		row.add_child(_button("Play", func(): World.play_alone(slot)))
		row.add_child(_button("Host for a friend", func():
			var err: String = World.host(slot)
			if err != "":
				status.text = err))
		list.add_child(row)


func _found(version: String, url: String, rebuild: bool) -> void:
	_update_url = url
	update_text.text = ("A new build of version %s is out." if rebuild else "Version %s is out.") % version
	update_box.visible = true


func _update() -> void:
	update_btn.disabled = true
	update_text.text = "Starting the download..."
	update_bar.visible = true
	update_bar.indeterminate = true
	updater.download(_update_url)


func _label(t: String, size: int, c: Color = Color(0.9, 0.92, 0.88)) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", c)
	return l


func _button(t: String, f: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.add_theme_font_size_override("font_size", 18)
	b.pressed.connect(f)
	return b
