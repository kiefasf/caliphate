extends SceneTree
## Pictures from the game's two cameras only, quick: tilted and straight down at zoom 1, 3 and 8, over the middle
## and over the nearest wood. Run: --path . --resolution 1500x844 --script res://tests/top_shots.gd -- <folder>
func _init() -> void:
	_run.call_deferred()
func _shot(ex, out: String, name: String) -> void:
	for i in 60:
		await process_frame
	var t0 := Time.get_ticks_usec()
	for i in 60:
		await process_frame
	var ms := (Time.get_ticks_usec() - t0) / 60000.0
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("%s: %.0f fps" % [name, 1000.0 / ms])
func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	var ex = load("res://scenes/explore.tscn").instantiate()
	root.add_child(ex)
	while not ex.ready_to_move:
		await process_frame
	ex.help.visible = false
	# the nearest point of wood to the middle
	var wood := Vector2.ZERO
	var best := INF
	for i in 60:
		for j in 60:
			var p := Vector2(i - 30, j - 30) * 80.0
			if ex.land.wood_at(p, Vector2(600, 330)) > 0.5 and p.length() < best:
				best = p.length()
				wood = p
	print("wood at ", wood)
	for v in [1, 0]:
		ex._set_view(v)
		for z in [1.0, 3.0, 8.0]:
			ex.focus = wood; ex.zoom = z; ex._clamp(); ex._apply_projection(true)
			await _shot(ex, out, "%s_wood_z%d" % ["tilted" if v == 1 else "down", int(z)])
	quit()
