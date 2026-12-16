extends SceneTree
## A picture of the menu with its version in the corner (17 Dec 2026).
func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	change_scene_to_file("res://scenes/start.tscn")
	for i in 150:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join("menu_version.png"))
	print("shot")
	quit()
