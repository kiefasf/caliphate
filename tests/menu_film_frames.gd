extends SceneTree
## The menu's film alone (no shade, no menu), many frames in a row, around the loop's turn,
## to look for broken frames. Run: --path . --script res://tests/menu_film_frames.gd -- <folder>

func _initialize() -> void:
	_run.call_deferred()
	create_timer(60.0).timeout.connect(quit)


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	change_scene_to_file("res://scenes/start.tscn")
	await create_timer(0.3).timeout
	var m = current_scene
	var film: VideoStreamPlayer
	for c in m.get_children():
		if c is VideoStreamPlayer:
			film = c
		elif c is CanvasItem:
			c.visible = false
	var n := 0
	var last := 0.0
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 9000 and n < 60:
		await process_frame
		var p := film.stream_position
		# every 0.25 s, and every frame just after the loop comes round
		if p < last or fmod(p, 0.25) < 0.02:
			root.get_texture().get_image().save_png(out.path_join("f_%02d_%.2f%s.png" % [n, p, "_wrap" if p < last else ""]))
			n += 1
		last = p
	quit()
