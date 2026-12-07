extends SceneTree
## Frame rate on the battle screen, cap off, at the start and mid-battle, near and far.
func _initialize() -> void:
	change_scene_to_file("res://scenes/battle.tscn")
	_run.call_deferred()

func _fps() -> float:
	for i in 5:
		await process_frame
	var fr := Engine.get_frames_drawn()
	var t1 := Time.get_ticks_usec()
	await create_timer(1.5).timeout
	return (Engine.get_frames_drawn() - fr) * 1000000.0 / (Time.get_ticks_usec() - t1)

func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	for i in 10:
		await process_frame
	var battle
	for c in current_scene.get_children():
		if "units" in c: battle = c
	var cam: Camera2D = current_scene.get_viewport().get_camera_2d()
	for z in [cam.min_zoom, 1.8, 2.6, 3.3, 10.0, 50.0]:
		cam._set_zoom(z)
		print("start, zoom %.2f: %.0f fps" % [z, await _fps()])
	battle.add_ai(0)
	battle.paused = false
	battle.speed = 4.0
	for z in [cam.min_zoom, 1.8, 2.6, 3.3, 10.0, 50.0]:
		cam._set_zoom(z)
		print("running x4, zoom %.2f: %.0f fps" % [z, await _fps()])
	quit()
