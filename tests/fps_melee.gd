extends SceneTree
## Frame rate with the armies fighting (the heaviest moment): the AI commands both sides, the
## battle runs fast until the lines meet, then fps is measured at each speed and zoom.
## Run: --path . --resolution 1600x900 --script res://tests/fps_melee.gd
func _initialize() -> void:
	change_scene_to_file("res://scenes/battle.tscn")
	_run.call_deferred()
	create_timer(240.0).timeout.connect(func():
		print("FAIL: gave up")
		quit(1))

func _fps() -> float:
	for i in 5:
		await process_frame
	var fr := Engine.get_frames_drawn()
	var t1 := Time.get_ticks_usec()
	await create_timer(2.0).timeout
	return (Engine.get_frames_drawn() - fr) * 1000000.0 / (Time.get_ticks_usec() - t1)

func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	for i in 10:
		await process_frame
	var battle
	for c in current_scene.get_children():
		if "units" in c: battle = c
	var cam: Camera2D = current_scene.get_viewport().get_camera_2d()
	battle.add_ai(0)
	battle.paused = false
	battle.speed = battle.SPEEDS[battle.SPEEDS.size() - 1]
	while battle.units.filter(func(u): return not u.engaged.is_empty()).size() < 6:
		await create_timer(0.5).timeout
	await create_timer(2.0).timeout
	var fighting: int = battle.units.filter(func(u): return not u.engaged.is_empty()).size()
	print("fighting: %d groups, battle time %s" % [fighting, battle.time_text()])
	var worst := 1e9
	for sp in [1.0, 4.0]:
		battle.speed = sp
		for z in [cam.min_zoom, 3.3, 10.0, 50.0]:
			# on the fight
			var mid := Vector2.ZERO
			var n := 0
			for u in battle.units:
				if not u.engaged.is_empty():
					mid += u.pos
					n += 1
			cam.position = mid / maxf(n, 1)
			cam._set_zoom(z)
			var f: float = await _fps()
			worst = minf(worst, f)
			print("fighting x%d, zoom %.2f: %.0f fps  (frame %.2f ms: steps %.2f, draw %.2f, pieces %.2f, tags %.2f, settle %.2f)" % [sp, z, f, 1000.0 / f, battle.dbg_adv_us / 1000.0, battle.dbg_draw_us / 1000.0, battle.dbg_sym_us / 1000.0, battle.dbg_lbl_us / 1000.0, battle.dbg_settle_us / 1000.0])
	print("lowest: %.0f fps" % worst)
	quit()
