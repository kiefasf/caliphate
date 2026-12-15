extends SceneTree
## The shield shell in pictures (7.4): the Shield tab; drawing a U along the left, front and right edges (turning
## each corner with a right-click); facing an enemy; the shell up, the men turned.
## Run: --path . --script res://tests/shell_shots.gd -- <folder>

const FootSplit = preload("res://scripts/battle/foot_split.gd")


func _initialize() -> void:
	_run.call_deferred()
	create_timer(200.0).timeout.connect(quit)


func _shot(out: String, name: String) -> void:
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))


func _mouse(b, cell: Vector2i, button := 0, pressed := false) -> void:
	var s: Dictionary = b.order_mode["snap"]
	var c := FootSplit.corners(s, [cell.x, cell.x + 1, cell.y, cell.y + 1])
	b.dbg_mouse = (c[0] + c[2]) * 0.5
	var ev: InputEvent
	if button == 0:
		ev = InputEventMouseMotion.new()
	else:
		ev = InputEventMouseButton.new()
		ev.button_index = button
		ev.pressed = pressed
		ev.position = b.get_viewport().get_canvas_transform() * b.dbg_mouse
	b._order_mode_input(ev)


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
	b.paused = true
	b.ais = []
	var u = b.units[2]
	var e = null
	for x in b.units:
		if x.side == 1 and x.type == "infantry":
			e = x
			break
	for x in b.units:
		if x != u and x != e and x.side == 0:
			x.state = "gone"
			x.pos = Vector2(-90000 - x.id * 500, -90000)
	u.men = 400.0
	u.max_men = 400.0
	u.wide = 40
	u.ranks = 10
	u.w = u.width()
	u.d = u.depth()
	e.pos = u.pos + Vector2.from_angle(u.angle + PI / 2.0) * 70.0 + u.facing() * 30.0
	e.spotted = true
	e.identified = true
	for k in 5:
		b.advance(50.0)   # (each block forms up at its new size first; one advance runs at most a minute)
	cam.position = u.pos + Vector2.from_angle(u.angle + PI / 2.0) * 20.0
	cam._set_zoom(7.0)
	b.popup.open(u, b.get_viewport().get_canvas_transform() * u.pos, b._screen_rect(u))
	b.popup._tab = 6
	b.popup._fill()
	b.popup._place()
	await _shot(out, "h0_tab")
	b.popup.close()
	b.begin_shell(u)
	# from a man inside the group, along his row, turned at a man in the middle, up his file, turned again, along a row
	_mouse(b, Vector2i(6, 7), MOUSE_BUTTON_LEFT, true)
	for f in range(6, 26):
		_mouse(b, Vector2i(f, 7))
	_mouse(b, Vector2i(25, 7), MOUSE_BUTTON_RIGHT, true)
	for r in range(7, 1, -1):
		_mouse(b, Vector2i(25, r))
	await _shot(out, "h1_drawing")
	_mouse(b, Vector2i(25, 2), MOUSE_BUTTON_RIGHT, true)
	for f in range(25, 35):
		_mouse(b, Vector2i(f, 2))
	_mouse(b, Vector2i(34, 2), MOUSE_BUTTON_LEFT, false)
	await _shot(out, "h2_drawn")
	b.dbg_mouse = e.pos
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	b._order_mode_input(ev)
	await _shot(out, "h3_facing_enemy")
	b.shell_outward()
	b.confirm_shell()
	b.dbg_mouse = Vector2.INF
	b.advance(12.0)
	print("shell: ", u.shell.size(), " legs, ", b.events.slice(-2))
	cam.position = u.pos + Vector2.from_angle(u.angle + PI / 2.0) * u.w * 0.12
	cam._set_zoom(22.0)
	await _shot(out, "h4_up")
	quit()
