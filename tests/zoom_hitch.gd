extends SceneTree
## The wheel in the game's views: one notch every 6 frames, in and out, over the wood; the slowest frames and what
## the frame was busy with (CPU ms of the script, of the whole frame).
func _init() -> void:
	_run.call_deferred()
func _run() -> void:
	var ex = load("res://scenes/explore.tscn").instantiate()
	root.add_child(ex)
	while not ex.ready_to_move:
		await process_frame
	ex.focus = Vector2(-80, 560); ex.zoom = 3.0; ex._clamp(); ex._apply_projection(true)
	for i in 60:
		await process_frame
	var worst := []
	var mid := Vector2(900, 400)
	var last := Time.get_ticks_usec()
	for n in 80:
		var f := 1.2 if (n / 10) % 2 == 0 else 1.0 / 1.2
		if OS.get_environment("GRASS_TIME") != "": print("notch ", n)
		ex._zoom_at(f, mid + Vector2(randf_range(-300, 300), randf_range(-200, 200)))
		for k in 6:
			await process_frame
			var now := Time.get_ticks_usec()
			worst.append([(now - last) / 1000.0, n, k, ex.zoom])
			last = now
	worst.sort_custom(func(a, b): return a[0] > b[0])
	var ms := worst.map(func(w): return w[0])
	ms.sort()
	print("median %.2f ms" % ms[ms.size() / 2])
	for w in worst.slice(0, 8):
		print("%.1f ms  notch %d frame %d zoom %.1f" % w)
	quit()
