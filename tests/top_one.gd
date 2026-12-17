extends SceneTree
## One picture from the tilted game camera at zoom 3 over the nearest wood edge (for quick checks with PAINT_SKIP).
func _init() -> void:
	_run.call_deferred()
func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	var ex = load("res://scenes/explore.tscn").instantiate()
	root.add_child(ex)
	while not ex.ready_to_move:
		await process_frame
	ex.help.visible = false
	ex.focus = Vector2(-80, 560); ex.zoom = float(OS.get_environment("ZOOM") if OS.get_environment("ZOOM") != "" else "3"); ex._clamp(); ex._apply_projection(true)
	for i in 60:
		await process_frame
	var t0 := Time.get_ticks_usec()
	for i in 60:
		await process_frame
	print("fps %.0f" % (60000000.0 / (Time.get_ticks_usec() - t0)))
	root.get_texture().get_image().save_png(out)
	quit()
