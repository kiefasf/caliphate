extends SceneTree
## The Settings panel with Quit to main menu, and the start screen after it.
## Run: --path . --script res://tests/quit_shot.gd -- <folder>

func _initialize() -> void:
	_run.call_deferred()
	create_timer(60.0).timeout.connect(quit)


func _shot(out: String, name: String) -> void:
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 30:
		await process_frame
	var hud = null
	for n in current_scene.get_children():
		if "_set_panel" in n:
			hud = n
	hud._set_button.pressed.emit()
	await _shot(out, "q1_settings")
	var quit_b: Button = null
	for c in hud._set_panel.get_child(0).get_children():
		if c is Button:
			quit_b = c
	quit_b.pressed.emit()
	await _shot(out, "q2_click_again")
	quit_b.pressed.emit()
	for i in 20:
		await process_frame
	await _shot(out, "q3_start")
	quit()
