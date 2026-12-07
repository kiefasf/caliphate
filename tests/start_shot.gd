extends SceneTree
## A picture of the Start screen, after pressing Host. Run: --path . --script res://tests/start_shot.gd -- <file>

func _initialize() -> void:
	_run.call_deferred()
	create_timer(30.0).timeout.connect(quit)

func _run() -> void:
	change_scene_to_file("res://scenes/start.tscn")
	for i in 10:
		await process_frame
	if OS.get_cmdline_user_args().size() < 2:
		current_scene.find_child("Host", true, false).pressed.emit()
	for i in 10:
		await process_frame
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0])
	root.get_node("Net").stop()
	quit()
