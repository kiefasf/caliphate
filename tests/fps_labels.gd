extends SceneTree
## Time spent drawing the tags and danger bars, per frame, at each zoom (the frame rate itself
## is too noisy on this machine to show a small cost).
func _initialize() -> void:
	change_scene_to_file("res://scenes/battle.tscn")
	_run.call_deferred()

func _run() -> void:
	for i in 30:
		await process_frame
	var cam: Camera2D = null
	var b = null
	for n in current_scene.get_children():
		if n is Camera2D:
			cam = n
		if "units" in n:
			b = n
	for z in [0.51, 1.8, 2.6, 10.0]:
		cam._set_zoom(z)
		var tot := 0.0
		for i in 60:
			b.queue_redraw()
			await process_frame
			tot += b.dbg_lbl_us
		print("zoom %.2f: tags and bars %.0f us a frame (%d groups)" % [z, tot / 60.0, b.units.size()])
	quit()
