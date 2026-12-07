extends SceneTree
## The main menu: pictures as it opens, with an item hovered, with each sheet open; the film's
## loop and the frame rate. Run: --path . --script res://tests/menu_shots.gd -- <folder>

var out := ""


func _initialize() -> void:
	_run.call_deferred()
	create_timer(60.0).timeout.connect(quit)


func _shot(name: String) -> void:
	await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))


func _run() -> void:
	out = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	change_scene_to_file("res://scenes/start.tscn")
	await create_timer(1.2).timeout
	await _shot("menu_0_opening")
	await create_timer(2.5).timeout
	await _shot("menu_1")
	var m = current_scene
	print("film frames ", m._frames.size(), " showing ", m._shown)
	# frame rate over 4 s, and the loop coming round
	var frames := 0
	var t0 := Time.get_ticks_usec()
	var wrapped := false
	var last := float(m._shown)
	while Time.get_ticks_usec() - t0 < 4000000:
		await process_frame
		frames += 1
		if float(m._shown) < last - 50.0:
			wrapped = true
		last = float(m._shown)
	print("menu fps ", snappedf(frames / ((Time.get_ticks_usec() - t0) / 1e6), 1), " loop came round ", wrapped)
	await _shot("menu_2_drifted")
	var battle: Button = m.find_child("Battle", true, false)
	battle.mouse_entered.emit()
	await create_timer(0.4).timeout
	await _shot("menu_3_hover")
	battle.pressed.emit()
	await create_timer(1.2).timeout
	await _shot("menu_4_battle_sheet")
	(m.find_child("Settings", true, false) as Button).pressed.emit()
	await create_timer(1.2).timeout
	await _shot("menu_5_settings")
	m.find_child("Play a Friend".replace(" ", ""), true, false)
	for b in m.find_children("*", "Button", true, false):
		if b.text == "Play a Friend":
			b.pressed.emit()
	await create_timer(1.2).timeout
	await _shot("menu_6_friend")
	quit()
