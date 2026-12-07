extends SceneTree
## Zooms the deployment camera all the way out and into a corner, to check that only
## land is ever on screen (no border, no empty colour past the edge).

func _initialize() -> void:
	change_scene_to_file("res://scenes/deploy.tscn")
	_run.call_deferred()

func _run() -> void:
	for i in 5:
		await process_frame
	var cam: Camera2D
	for c in current_scene.get_children():
		if c is Camera2D:
			cam = c
	var out: String = OS.get_cmdline_user_args()[0]
	# try to zoom far out: the camera must stop where the land would run out
	for i in 40:
		cam._zoom_at(1.0 / 1.2, Vector2(800, 450))
	await process_frame
	print("furthest zoom %.3f (min allowed %.3f)" % [cam.zoom.x, cam._fit_zoom()])
	await _save(out + "/edge_full.png")
	# push into the top-left corner
	cam.position = Vector2(-99999, -99999)
	cam.zoom = Vector2(0.25, 0.25)
	cam._clamp()
	print("corner view centre %s" % cam.position)
	await _save(out + "/edge_corner.png")
	quit()

func _save(path: String) -> void:
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	print("saved ", path)
