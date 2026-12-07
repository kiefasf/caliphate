extends SceneTree
## Places an army, then checks the views: furthest zoom-out, a middle zoom with and without
## map symbols, and "back to the army" after looking somewhere else.

func _initialize() -> void:
	change_scene_to_file("res://scenes/deploy.tscn")
	_run.call_deferred()

func _run() -> void:
	for i in 5:
		await process_frame
	var deploy
	var cam: Camera2D
	for c in current_scene.get_children():
		if "groups" in c: deploy = c
		if c is Camera2D: cam = c
	var out: String = OS.get_cmdline_user_args()[0]
	for t in [["infantry", 2000, 8, Vector2(3800, 3700)], ["infantry", 2000, 8, Vector2(4100, 3720)],
			["archers", 1500, 4, Vector2(3950, 3770)], ["cavalry", 750, 4, Vector2(3500, 3740)],
			["cavalry", 750, 4, Vector2(4500, 3740)]]:
		deploy.begin(t[0]); deploy.set_count(t[1]); deploy.set_ranks(t[2])
		deploy.test_mouse = t[3]
		await process_frame
		if deploy.problem == "":
			deploy._place()
		else:
			print("could not place ", t, ": ", deploy.problem)
	deploy.cancel()
	print("groups placed: ", deploy.groups.size())

	for i in 60:
		cam._zoom_at(1.0 / 1.2, Vector2(640, 450))
	print("furthest zoom %.4f -> %.0f km across" % [cam.zoom.x, 1600.0 / cam.zoom.x / 1000.0])
	var ground = current_scene.get_children().filter(func(c): return "hills" in c)[0]._ground
	var t0 := Time.get_ticks_msec()
	var last := -1
	while ground.built() != last:
		last = ground.built()
		for i in 10:
			await process_frame
	print("whole view filled in: %d squares in %.1f s" % [ground.built(), (Time.get_ticks_msec() - t0) / 1000.0])
	var fr := Engine.get_frames_drawn()
	var t1 := Time.get_ticks_msec()
	await create_timer(2.0).timeout
	print("frame rate with the whole world in view: %.0f fps" % ((Engine.get_frames_drawn() - fr) * 1000.0 / (Time.get_ticks_msec() - t1)))
	await _save(out + "/view_far.png")

	cam.zoom = Vector2(1.0, 1.0)
	cam.position = Vector2(4150, 3740)
	cam._clamp()
	await _save(out + "/view_mid_markers.png")
	deploy.show_markers = false
	await _save(out + "/view_mid_true.png")
	deploy.show_markers = true

	# wander off, then F
	cam.zoom = Vector2(0.3, 0.3)
	cam.position = Vector2(-6000, -4000)
	cam._clamp()
	await _save(out + "/view_lost.png")
	var ev := InputEventKey.new()
	ev.keycode = KEY_F
	ev.pressed = true
	root.push_input(ev)
	for i in 60:
		await process_frame
	await create_timer(0.8).timeout
	print("after F: camera at %s zoom %.2f" % [cam.position, cam.zoom.x])
	await _save(out + "/view_back.png")
	quit()

func _save(path: String) -> void:
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	print("saved ", path)
