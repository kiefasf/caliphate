extends SceneTree
## Frame rate everywhere a player goes: every menu page, the guidebook (open and turning pages),
## and the battle from its first moment (paused, then each speed at each zoom) until the lines
## meet. (The heaviest moment, late in a fight, is fps_late.gd.) Pass: every reading above 200.
## Run: --path . --resolution 1600x900 --script res://tests/fps_all.gd
var worst := 1e9
var worst_at := ""

func _initialize() -> void:
	_run.call_deferred()
	create_timer(400.0).timeout.connect(func():
		print("FAIL: gave up")
		quit(1))

func _fps(label: String, secs := 1.5) -> void:
	for i in 5:
		await process_frame
	var fr := Engine.get_frames_drawn()
	var t1 := Time.get_ticks_usec()
	await create_timer(secs).timeout
	var f := (Engine.get_frames_drawn() - fr) * 1000000.0 / (Time.get_ticks_usec() - t1)
	print("%-40s %4.0f fps" % [label, f])
	if f < worst:
		worst = f
		worst_at = label

func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	change_scene_to_file("res://scenes/start.tscn")
	for i in 20:
		await process_frame
	var menu = current_scene
	for key in ["main", "battle", "friend", "settings", "main"]:
		menu._go(key)
		await create_timer(0.8).timeout
		await _fps("menu: " + key)
	menu._open_guide()
	await create_timer(1.0).timeout
	var g = menu.find_child("Guidebook", false, false)
	await _fps("guidebook open")
	g._riffle_to(6)
	await _fps("guidebook riffling", 1.2)
	g._turn_to(7)
	await _fps("guidebook turning a page", 0.5)
	# the battle
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 20:
		await process_frame
	var battle
	for c in current_scene.get_children():
		if "units" in c: battle = c
	var cam: Camera2D = current_scene.get_viewport().get_camera_2d()
	seed(5)
	battle.start(5)
	battle.add_ai(0)
	var zooms := [cam.min_zoom, 3.3, 10.0, 50.0]
	battle.paused = true
	for z in zooms:
		cam._set_zoom(z)
		await _fps("battle paused, zoom %.2f" % z, 1.0)
	battle.paused = false
	for sp in battle.SPEEDS:
		battle.speed = sp
		for z in zooms:
			cam._set_zoom(z)
			await _fps("battle x%d, zoom %.2f, at %s" % [sp, z, battle.time_text()], 1.0)
			print("      (steps %.2f ms, draw %.2f, pieces %.2f, tags %.2f)" % [battle.dbg_adv_us / 1000.0, battle.dbg_draw_us / 1000.0, battle.dbg_sym_us / 1000.0, battle.dbg_lbl_us / 1000.0])
	print("lowest: %.0f fps at %s  %s" % [worst, worst_at, "PASS" if worst > 200.0 else "FAIL"])
	quit()
