extends SceneTree
## A picture of the Battle page of the start screen (its settings). Run: --path . --script res://tests/battle_page_shot.gd -- <file>

func _initialize() -> void:
	_run.call_deferred()
	create_timer(30.0).timeout.connect(quit)

func _run() -> void:
	change_scene_to_file("res://scenes/start.tscn")
	for i in 10:
		await process_frame
	current_scene._go("battle")
	for i in 90:
		await process_frame
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0])
	quit()
