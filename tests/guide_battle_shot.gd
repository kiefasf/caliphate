extends SceneTree
## The guidebook opened in battle with F1: the battle waits while it is open, and runs on
## (as it was) once it is closed. Run: --path . --script res://tests/guide_battle_shot.gd -- <folder>

func _initialize() -> void:
	_run.call_deferred()
	create_timer(60.0).timeout.connect(quit)

func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 30:
		await process_frame
	var hud = null
	var b = null
	for n in current_scene.get_children():
		if n is CanvasLayer and "_set_panel" in n:
			hud = n
		if "units" in n:
			b = n
	b.paused = false
	var ev := InputEventKey.new()
	ev.keycode = KEY_F1
	ev.pressed = true
	root.push_input(ev)
	await create_timer(2.0).timeout
	print("book open: ", hud._book != null, "  battle paused: ", b.paused)
	root.get_texture().get_image().save_png(out.path_join("battle_book.png"))
	var ev2 := InputEventKey.new()
	ev2.keycode = KEY_F1
	ev2.pressed = true
	root.push_input(ev2)
	await create_timer(0.8).timeout
	print("book closed: ", hud._book == null, "  battle paused: ", b.paused)
	quit()
