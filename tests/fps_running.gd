extends SceneTree
## Where the time goes while the battle runs (x4), at the views that dropped under 200 fps.
func _initialize() -> void:
	change_scene_to_file("res://scenes/battle.tscn")
	_run.call_deferred()
	create_timer(200.0).timeout.connect(quit)

func _fps() -> String:
	for i in 5:
		await process_frame
	var fr := Engine.get_frames_drawn()
	var t1 := Time.get_ticks_usec()
	var proc := 0.0
	var phys := 0.0
	var n := 0
	while Time.get_ticks_usec() - t1 < 1200000:
		await process_frame
		proc += Performance.get_monitor(Performance.TIME_PROCESS)
		phys += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)
		n += 1
	var f := (Engine.get_frames_drawn() - fr) * 1000000.0 / (Time.get_ticks_usec() - t1)
	return "%.0f fps (process %.2f ms, physics %.2f ms)" % [f, proc / n * 1000.0, phys / n * 1000.0]

func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	for i in 10:
		await process_frame
	var battle
	var field
	for c in current_scene.get_children():
		if "units" in c: battle = c
		if "forests" in c: field = c
	var cam: Camera2D = current_scene.get_viewport().get_camera_2d()
	cam._set_zoom(cam.min_zoom)
	print("start far: ", await _fps())
	battle.add_ai(0)
	battle.paused = false
	battle.speed = 4.0
	for z in [cam.min_zoom, 3.3]:
		cam._set_zoom(z)
		print("== zoom %.2f" % z)
		print("all: ", await _fps(), "  draw us ", battle.dbg_draw_us, "  sim us ", battle.dbg_adv_us)
		var men = battle.get_child(0)
		men.visible = false
		print("no men pieces: ", await _fps())
		men.visible = true
		var dust = men.get_child(men.get_child_count() - 1)
		dust.visible = false
		print("no dust: ", await _fps())
		dust.visible = true
		for k in ["symbols", "units", "generals"]:
			battle.dbg_skip = k
			print("without ", k, ": ", await _fps(), "  draw us ", battle.dbg_draw_us)
		battle.dbg_skip = ""
		battle.banners = false
		print("no banner cloth: ", await _fps(), "  draw us ", battle.dbg_draw_us)
		battle.banners = true
		print("units: ", battle.units.size())
		battle.visible = false
		print("no battle drawing: ", await _fps())
		battle.visible = true
		field.visible = false
		print("no land: ", await _fps())
		field.visible = true
		for c in current_scene.get_children():
			if c is CanvasLayer: c.visible = false
		print("no hud/minimap/light: ", await _fps())
		for c in current_scene.get_children():
			if c is CanvasLayer: c.visible = true
		battle.speed = 1.0
		print("speed x1: ", await _fps())
		battle.paused = true
		print("paused: ", await _fps())
		battle.paused = false
		battle.speed = 4.0
	quit()
