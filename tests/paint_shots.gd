extends SceneTree
## Pictures of the painted grassland (style test): from high up, from the middle, and from a man's eye on the
## ground, and how long a frame takes at each.
## Run: --path . --resolution 1500x844 --script res://tests/paint_shots.gd -- <folder> [seed]

const Grassland = preload("res://scripts/paint/grassland.gd")


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0]
	var s: int = int(args[1]) if args.size() > 1 else 1
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var land := Grassland.new()
	root.add_child(land)
	await land.paint(s)
	var tufts := land.grass_at(Vector2.ZERO)
	var cam := Camera3D.new()
	cam.far = 30000.0
	cam.fov = 50.0
	root.add_child(cam)
	cam.current = true
	var h0 := land.height_at(Vector2.ZERO)
	var views := {
		"1_high": [Vector3(0, 1500, 1500), Vector3(0, 0, -150)],
		"2_middle": [Vector3(0, 130, 230), Vector3(0, 0, -120)],
		"3_ground_sunward": [Vector3(0, h0 + 1.7, 0), Vector3(-400, h0 - 8.0, 900)],
		"4_ground_away": [Vector3(0, h0 + 1.7, 0), Vector3(400, h0 - 6.0, -900)],
	}
	var report := "seed %d, %d grass tufts\n" % [s, tufts]
	for name in views:
		var v: Array = views[name]
		cam.position = v[0]
		cam.look_at(v[1])
		for i in 30:
			await process_frame
		var t0 := Time.get_ticks_usec()
		for i in 120:
			await process_frame
		var ms := float(Time.get_ticks_usec() - t0) / 120.0 / 1000.0
		root.get_texture().get_image().save_png(out.path_join("seed%d_%s.png" % [s, name]))
		report += "%s: %.2f ms a frame (%.0f fps)\n" % [name, ms, 1000.0 / ms]
	print(report)
	quit()
