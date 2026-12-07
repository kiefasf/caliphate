extends SceneTree
## Frame rate on the battle screen with every group bitten by losses (Game Design 4.7.2), cap off.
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
	battle.paused = true
	var share := [0.85, 0.6, 0.35, 0.12, 0.72]
	var k := 0
	for u in battle.units:
		u.men = u.max_men * share[k % share.size()]
		u.spotted = true
		u.identified = true
		k += 1
	var cam: Camera2D = current_scene.get_viewport().get_camera_2d()
	cam.position = Vector2.ZERO
	var mid := Vector2.ZERO
	for u in battle.units:
		mid += u.pos
	cam.position = mid / battle.units.size()
	for z in [cam.min_zoom, 1.0, 1.8, 2.6]:
		cam._set_zoom(z)
		print("all bitten, zoom %.2f: %.0f fps" % [z, await _fps()])
	quit()
