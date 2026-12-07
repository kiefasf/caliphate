extends SceneTree
## Screenshots of a wood at real tree sizes: close, middle, far.
func _initialize() -> void:
	change_scene_to_file("res://scenes/battle.tscn")
	_run.call_deferred()

func _run() -> void:
	for i in 10:
		await process_frame
	var battle
	for c in current_scene.get_children():
		if "units" in c: battle = c
	var f = battle.field
	var cam: Camera2D = current_scene.get_viewport().get_camera_2d()
	var out: String = OS.get_cmdline_user_args()[0]
	var wood: Array = f.forests[0]
	for z in [2.0, 0.6, 0.18, 0.1]:
		cam.position = wood[0] + Vector2(wood[1], 0) * (0.0 if z < 1.0 else 0.9)
		cam.zoom = Vector2(z, z)
		for i in 30:
			await process_frame
		await RenderingServer.frame_post_draw
		var p := out + "/trees_zoom_%s.png" % str(z)
		root.get_texture().get_image().save_png(p)
		print("saved ", p)
	quit()
