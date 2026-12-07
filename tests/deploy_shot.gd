extends SceneTree
## Opens the deployment screen, places a few groups by code, and saves screenshots.

func _initialize() -> void:
	change_scene_to_file("res://scenes/deploy.tscn")
	_run.call_deferred()

func _run() -> void:
	for i in 5:
		await process_frame
	var scene = current_scene
	var deploy
	var cam: Camera2D
	for c in scene.get_children():
		if "groups" in c:
			deploy = c
		if c is Camera2D:
			cam = c
	var out: String = OS.get_cmdline_user_args()[0]

	# a front line: infantry centre, archers behind, cavalry on the wings
	var tries := [
		["infantry", 1200, 8, Vector2(3600, 3700)], ["infantry", 1200, 8, Vector2(4400, 3700)],
		["archers", 600, 4, Vector2(3600, 3760)], ["archers", 600, 4, Vector2(4400, 3760)],
		["cavalry", 500, 4, Vector2(2900, 3720)], ["cavalry", 500, 4, Vector2(5100, 3720)],
	]
	for t in tries:
		deploy.begin(t[0])
		deploy.set_count(t[1])
		deploy.set_ranks(t[2])
		deploy.test_mouse = t[3]
		await process_frame
		print("place %s at %s: '%s'" % [t[0], t[3], deploy.problem])
		if deploy.problem == "":
			deploy._place()
	# hold 800 infantry on the cursor, overlapping a placed group (should be red)
	deploy.begin("infantry")
	deploy.set_count(800)
	deploy.set_ranks(10)
	deploy.test_mouse = Vector2(4000, 3700)
	await process_frame
	print("overlap check: '%s'" % deploy.problem)
	await _save(out + "/deploy_wide.png")

	# zoom in close with a valid group on the cursor to see each man
	deploy.test_mouse = Vector2(4000, 3900)
	cam.position = Vector2(4000, 3800)
	cam.zoom = Vector2(2.2, 2.2)
	for i in 3:
		await process_frame
	print("valid check: '%s'" % deploy.problem)
	await _save(out + "/deploy_close.png")
	quit()

func _save(path: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	print("saved ", path)
