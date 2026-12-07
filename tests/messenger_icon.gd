extends SceneTree
## The messenger's map token close up, on open ground, riding eight ways; tilted and flat.
## Run: --path . --script res://tests/messenger_icon.gd -- <folder>

func _initialize() -> void:
	_run.call_deferred()
	create_timer(60.0).timeout.connect(quit)


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 30:
		await process_frame
	var cam: Camera2D = null
	var b = null
	for n in current_scene.get_children():
		if n is Camera2D:
			cam = n
		if "units" in n:
			b = n
	b.ais.clear()
	b.paused = true
	var u = b.units[0]
	var at: Vector2 = u.gen_pos + Vector2(0, 260)
	for i in 16:
		var p := at + Vector2((i % 8 - 3.5) * 11.0, (i / 8 - 0.5) * 12.0)
		b.couriers.append({"pos": p, "unit": u, "order": {}, "side": b.me, "back": false, "wait": 1e9, "face": TAU * i / 16.0})
	cam.position = at
	for t in [true, false]:
		cam.set_tilted(t)
		cam._set_zoom(3.0)
		for k in 8:
			await process_frame
		root.get_texture().get_image().get_region(Rect2i(500, 330, 600, 240)).save_png(out.path_join("icon_%s.png" % ("tilted" if t else "flat")))
	quit()
