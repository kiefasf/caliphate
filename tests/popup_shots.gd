extends SceneTree
## The order pop-up and Move (Game Design 6.1-6.3): opens it on a group, takes pictures of each
## tab, then places a move forward, back and off the line, and checks the group ends exactly
## there, facing as before. Run: --path . --script res://tests/popup_shots.gd -- <folder>

func _initialize() -> void:
	_run.call_deferred()
	create_timer(150.0).timeout.connect(quit)

func _shot(out: String, name: String) -> void:
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))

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
	b.messengers = false
	var u = null
	for x in b.units:
		if x.side == 0 and x.type == "infantry" and u == null:
			u = x
	cam.position = u.pos + Vector2(0, -120)
	cam._set_zoom(3.0)
	for i in 10:
		await process_frame
	var ct: Transform2D = b.get_viewport().get_canvas_transform()
	var at: Vector2 = ct * u.pos
	b.popup.open(u, at, b._screen_rect(u))
	await _shot(out, "p0_movement_tab")
	for t in [1, 2, 3]:
		b.popup._tab = t
		b.popup._fill()
		b.popup.reset_size()
		await _shot(out, "p%d_tab" % t)
	var arch = b.units.filter(func(x): return x.side == 0 and x.type == "archers")[0]
	b.popup.open(arch, ct * arch.pos, b._screen_rect(arch))
	await _shot(out, "p4_archers")
	b.popup.close()
	# Move: forward on the line, a little off it (snaps), then far off (free)
	var start_angle: float = u.angle
	b.begin_order("move", u)
	var f: Vector2 = u.facing()
	for s in [["m0_snapped", u.pos + f * 80.0 + f.orthogonal() * 3.0], ["m1_back", u.pos - f * 60.0], ["m2_free", u.pos + f * 70.0 + f.orthogonal() * 60.0]]:
		root.warp_mouse(ct * s[1])
		await _shot(out, s[0])
	print("ghost free: ", b._move_ghost(u))
	root.warp_mouse(ct * (u.pos - f * 40.0 + f.orthogonal() * 2.0))
	await process_frame
	var g: Dictionary = b._move_ghost(u)
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = ct * (u.pos - f * 40.0)
	b._unhandled_input(ev)
	b.paused = false
	for k in 6:
		b.advance(20.0)
		print("  t ", b.time, " pos ", u.pos, " speed ", u.speed_now, " state ", u.state, " pending ", u.pending.size())
	b.advance(60.0)
	print("move back 40 m: wanted ", g["pos"], " got ", u.pos, " off by ", snappedf(u.pos.distance_to(g["pos"]), 0.001), " m; facing kept ", is_equal_approx(u.angle, start_angle), "; still moving ", u.has_move)
	quit()
