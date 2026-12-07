extends SceneTree
## Frame time at several zooms, with each layer switched off in turn, to find what is slow.

func _initialize() -> void:
	change_scene_to_file("res://scenes/deploy.tscn")
	_run.call_deferred()

func _fps(secs := 1.5) -> float:
	for i in 5:
		await process_frame
	var fr := Engine.get_frames_drawn()
	var t1 := Time.get_ticks_usec()
	await create_timer(secs).timeout
	return (Engine.get_frames_drawn() - fr) * 1000000.0 / (Time.get_ticks_usec() - t1)

func _run() -> void:
	for i in 5:
		await process_frame
	var deploy
	var cam: Camera2D
	var field
	for c in current_scene.get_children():
		if "groups" in c: deploy = c
		if c is Camera2D: cam = c
		if "hills" in c: field = c
	for t in [["infantry", 2000, 8, Vector2(3800, 3700)], ["infantry", 2000, 8, Vector2(4100, 3720)],
			["archers", 1500, 4, Vector2(3950, 3770)], ["cavalry", 750, 4, Vector2(3500, 3740)],
			["cavalry", 750, 4, Vector2(4500, 3740)]]:
		deploy.begin(t[0]); deploy.set_count(t[1]); deploy.set_ranks(t[2])
		deploy.test_mouse = t[3]
		await process_frame
		if deploy.problem == "": deploy._place()
	deploy.cancel()
	var ground = field._ground
	if "novsync" in OS.get_cmdline_user_args():
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	print("vsync mode: ", DisplayServer.window_get_vsync_mode(), "  max_fps: ", Engine.max_fps)
	for z in [1.0, 0.2, 0.05, 0.0381]:
		cam.zoom = Vector2(z, z)
		cam.position = Vector2(4000, 3700)
		cam._clamp()
		var last := -1
		while ground.built() != last:
			last = ground.built()
			for i in 10:
				await process_frame
		var all := await _fps()
		deploy.visible = false
		var no_army := await _fps()
		deploy.visible = true
		ground._woods.visible = false
		var no_woods := await _fps()
		ground._woods.visible = true
		for c in ground.get_children(): c.visible = false
		var no_ground := await _fps()
		for c in ground.get_children(): c.visible = true
		field.visible = false
		var nothing := await _fps()
		field.visible = true
		print("zoom %.4f (%d squares): all %.0f | no army %.0f | no trees %.0f | no ground %.0f | no world %.0f fps" % [
			z, ground.built(), all, no_army, no_woods, no_ground, nothing])
	var trees := 0
	for w in ground._woods.get_children():
		if w.trees_node != null: trees += w.trees_node.multimesh.instance_count
	print("trees drawn: ", trees)
	quit()
