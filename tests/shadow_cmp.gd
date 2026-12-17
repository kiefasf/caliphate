extends SceneTree
## The sun's shadow in the game's two cameras: GPU time and a picture for each view, with the shadow mode the
## SHADOW environment variable names (4, 2 or 1 splits). Same world, same views, same hour each run.
const VIEWS := [["tilted24", 1, 24.0, Vector2(0, 0)], ["tilted8", 1, 8.0, Vector2(-80, 560)], ["tilted3", 1, 3.0, Vector2(-80, 560)],
	["tilted1", 1, 1.0, Vector2(0, 0)], ["down8", 0, 8.0, Vector2(-80, 560)], ["down3", 0, 3.0, Vector2(-80, 560)]]
func _init() -> void:
	_run.call_deferred()
func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	var mode: int = {"4": DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS, "2": DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, "1": DirectionalLight3D.SHADOW_ORTHOGONAL}[OS.get_environment("SHADOW") if OS.get_environment("SHADOW") != "" else "4"]
	var ex = load("res://scenes/explore.tscn").instantiate()
	ex.flat_shadow = mode
	root.add_child(ex)
	while not ex.ready_to_move:
		await process_frame
	ex.help.visible = false
	ex.fps_label.visible = false
	var vp := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	for v in VIEWS:
		ex.view = v[1]
		ex.zoom = v[2]
		ex.focus = v[3]
		ex._clamp()
		ex._apply_projection(true)
		for i in 40:
			await process_frame
		var g := 0.0
		var t0 := Time.get_ticks_usec()
		for i in 60:
			await process_frame
			g += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		print("%s  gpu %.2f ms  fps %.0f" % [v[0], g / 60.0, 60000000.0 / (Time.get_ticks_usec() - t0)])
		root.get_texture().get_image().save_png(out % v[0])
	quit()
