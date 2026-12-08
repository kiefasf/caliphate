extends SceneTree
## Frame rate late in one fixed battle (the AI on both sides, the same every run), running,
## at each speed and zoom, on the thick of the fight. Pass: every reading above 200 fps.
## Run: --path . --resolution 1600x900 --script res://tests/fps_late.gd -- [seed] [minutes]
var battle
var cam
func _initialize() -> void:
	change_scene_to_file("res://scenes/battle.tscn")
	_run.call_deferred()
	create_timer(400.0).timeout.connect(func():
		print("FAIL: gave up")
		quit(1))

func _fps(secs := 1.5) -> float:
	for i in 5:
		await process_frame
	var fr := Engine.get_frames_drawn()
	var t1 := Time.get_ticks_usec()
	await create_timer(secs).timeout
	return (Engine.get_frames_drawn() - fr) * 1000000.0 / (Time.get_ticks_usec() - t1)

func _centre() -> Vector2:
	var mid := Vector2.ZERO
	var n := 0
	for u in battle.units:
		if u.state != "gone" and not u.engaged.is_empty():
			mid += u.pos
			n += 1
	return mid / n if n > 0 else cam.position

func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var args := OS.get_cmdline_user_args()
	var sd := int(args[0]) if args.size() > 0 else 7
	var mins := float(args[1]) if args.size() > 1 else 13.0
	for i in 10:
		await process_frame
	for c in current_scene.get_children():
		if "units" in c: battle = c
	cam = current_scene.get_viewport().get_camera_2d()
	seed(sd)
	battle.start(sd)
	battle.add_ai(0)
	battle.paused = true
	while battle.time < mins * 60.0 and battle.winner == -1:
		battle.advance(6.0)
		await process_frame
	print("at %s, %d groups fighting" % [battle.time_text(), battle.units.filter(func(u): return not u.engaged.is_empty()).size()])
	battle.paused = false
	var worst := 1e9
	for sp in battle.SPEEDS:
		battle.speed = sp
		for z in [cam.min_zoom, 3.3, 10.0, 50.0]:
			cam.position = _centre()
			cam._set_zoom(z)
			var gt0: float = battle.time
			var rt0 := Time.get_ticks_usec()
			var f: float = await _fps()
			var runs: float = (battle.time - gt0) / ((Time.get_ticks_usec() - rt0) / 1000000.0)
			worst = minf(worst, f)
			print("x%d, zoom %5.2f: %4.0f fps, battle runs x%.1f  (steps %.2f ms, draw %.2f, pieces %.2f, tags %.2f)" % [sp, z, f, runs, battle.dbg_adv_us / 1000.0, battle.dbg_draw_us / 1000.0, battle.dbg_sym_us / 1000.0, battle.dbg_lbl_us / 1000.0])
	print("lowest: %.0f fps  %s" % [worst, "PASS" if worst > 200.0 else "FAIL"])
	quit()
