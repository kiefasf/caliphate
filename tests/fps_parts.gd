extends SceneTree
func _initialize() -> void:
	change_scene_to_file("res://scenes/battle.tscn")
	_run.call_deferred()
func _fps() -> float:
	for i in 5:
		await process_frame
	var fr := Engine.get_frames_drawn()
	var t1 := Time.get_ticks_usec()
	await create_timer(1.2).timeout
	return (Engine.get_frames_drawn() - fr) * 1000000.0 / (Time.get_ticks_usec() - t1)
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
	cam._set_zoom(2.6)
	await _fps()
	for z in [1.0, 1.8, 2.2, 2.6, 3.0, 3.3]:
		cam._set_zoom(z)
		await _fps()
		print(z, " all: ", await _fps())
	cam._set_zoom(2.6)
	battle.get_child(0).visible = false
	print("2.6 no men node: ", await _fps())
	for k in ["symbols", "units", "generals"]:
		battle.dbg_skip = k
		print("2.6 without ", k, ": ", await _fps())
	battle.dbg_skip = ""
	battle.get_child(0).visible = true
	battle.visible = false
	print("no battle drawing: ", await _fps())
	battle.visible = true
	field.visible = false
	print("no land: ", await _fps())
	field.visible = true
	for c in current_scene.get_children():
		if c is CanvasLayer: c.visible = false
	print("no hud/minimap: ", await _fps())
	quit()
