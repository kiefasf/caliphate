extends SceneTree
## Opens the battle in a window, fast-forwards, and saves screenshots.

func _initialize() -> void:
	change_scene_to_file("res://scenes/battle.tscn")
	_run.call_deferred()

func _run() -> void:
	for i in 10:
		await process_frame
	var scene = current_scene
	var battle = scene.get_node("Battle") if scene.has_node("Battle") else null
	if battle == null:
		for c in scene.get_children():
			if "units" in c:
				battle = c
	var out: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "."
	await _save(out + "/shot_start.png")
	battle.add_ai(0)
	battle.set_process(false)
	while battle.time < 960.0 and battle.winner == -1:
		battle._step()
	battle.set_process(true)   # paused, but draws again
	print("at %s: winner %d" % [battle.time, battle.winner])
	var cam: Camera2D = scene.get_viewport().get_camera_2d()
	var c := Vector2.ZERO
	var n := 0
	for u in battle.units:
		if not u.engaged.is_empty():
			c += u.pos
			n += 1
	if n > 0:
		cam.position = c / n
	cam.zoom = Vector2(0.7, 0.7)
	for i in 5:
		await process_frame
	await _save(out + "/shot_fight.png")
	cam.zoom = Vector2(4.0, 4.0)
	for i in 5:
		await process_frame
	await _save(out + "/shot_close.png")
	quit()

func _save(path: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	print("saved ", path)
