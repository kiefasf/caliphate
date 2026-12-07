extends SceneTree
## Step 5 in pictures: the mobile unit's Manoeuvres tab, a route being drawn, the column filing
## off, round the corner, forming line; a split, the parts, the join; the general's slider.
## Run: --path . --script res://tests/route_shots.gd -- <folder>

func _initialize() -> void:
	_run.call_deferred()
	create_timer(400.0).timeout.connect(quit)


func _shot(out: String, name: String) -> void:
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))


func _go(b, secs: float) -> void:
	while secs > 0.0:
		b.advance(minf(secs, 10.0))
		secs -= 10.0


func _popup(b, u, tab: int) -> void:
	for i in 3:
		await process_frame
	var ct: Transform2D = b.get_viewport().get_canvas_transform()
	b.popup.open(u, ct * u.pos, b._screen_rect(u))
	b.popup._tab = tab
	b.popup._fill()
	b.popup._place()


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
	b.victory_rules = false
	b.ais.clear()
	b.paused = true
	var m = null
	for x in b.units:
		if x.side == 0 and x.type == "mobile":
			m = x
	var right := Vector2.from_angle(m.angle + PI / 2.0)
	var fwd: Vector2 = m.facing()

	# the Manoeuvres tab
	cam.position = m.pos
	cam._set_zoom(3.5)
	await _popup(b, m, 1)
	await _shot(out, "r0_manoeuvres")
	b.popup.close()

	# a route being drawn: out to the right, round the end of the line, then forward
	var p0: Vector2 = m.pos + right * (m.width() * 0.5 + 20.0)
	var path: Array = []
	for i in 41:
		path.append(p0 + right * (i * 15.0))
	var corner: Vector2 = path.back()
	for i in range(1, 30):
		var a := i / 29.0 * PI / 2.0
		path.append(corner + right * sin(a) * 60.0 + fwd * (1.0 - cos(a)) * 60.0)
	var turn_end: Vector2 = path.back()
	for i in range(1, 30):
		path.append(turn_end + fwd * (i * 15.0))
	cam.position = m.pos + right * 400.0 + fwd * 150.0
	cam._set_zoom(0.9)
	b.begin_order("route", m)
	b.order_mode["path"] = path.slice(0, 60)
	b.dbg_mouse = path[59]
	await _shot(out, "r1_drawing_route")
	b.order_mode = {}
	b.dbg_mouse = Vector2.INF

	# the column files off
	b.command({"kind": "route", "unit": m.id, "path": path})
	_go(b, b.Rules.ORDER_DELAY + 12.0)
	cam.position = m.pos - right * 60.0
	cam._set_zoom(3.4)
	await _shot(out, "r2_filing_off")
	_go(b, 60.0)
	cam.position = m.pos - right * 60.0
	await _shot(out, "r2b_column")
	cam.position = (m.pos + m.gen_pos) * 0.5
	cam._set_zoom(1.4)
	await _shot(out, "r2c_general_behind")
	cam._set_zoom(0.35)
	await _shot(out, "r2d_map_dots")
	cam._set_zoom(0.6)
	await _shot(out, "r2e_dots_1000")
	var keep: float = m.men
	m.men = 870.0
	await _shot(out, "r2f_dots_870")
	m.men = keep
	_go(b, 120.0)
	cam.position = m.pos - fwd * 40.0
	cam._set_zoom(3.4)
	await _shot(out, "r3_round_the_corner")
	cam.position = m.pos - fwd * 20.0
	cam._set_zoom(8.0)
	await _shot(out, "r3c_close_head")
	cam.position = m.pos + right * 60.0
	await _shot(out, "r3d_close_middle")
	cam._set_zoom(5.0)
	await _shot(out, "r3e_mid")
	cam._set_zoom(0.6)
	await _shot(out, "r3b_far")
	for i in 120:
		if not m.col:
			break
		b.advance(5.0)
	b.advance(10.0)
	cam.position = m.pos
	cam._set_zoom(3.4)
	await _shot(out, "r4_forming_line")
	_go(b, 60.0)
	await _shot(out, "r4b_in_line")

	# split
	await _popup(b, m, 1)
	await _shot(out, "r5_split_tab")
	b.popup.close()
	b.command({"kind": "split", "unit": m.id, "men": 300})
	_go(b, b.Rules.ORDER_DELAY + 1.0)
	var p = b.units[-1]
	cam.position = m.pos - right * 120.0
	cam._set_zoom(3.4)
	await _shot(out, "r6_split_starting")
	_go(b, 30.0)
	await _shot(out, "r6b_two_parts")
	cam._set_zoom(1.0)
	await _shot(out, "r6c_two_parts_far")
	# the new part rides off, then back to join
	b.command({"kind": "move", "unit": p.id, "pos": p.pos - fwd * 150.0 - right * 100.0, "angle": p.angle, "fast": true})
	_go(b, 60.0)
	await _popup(b, p, 1)
	await _shot(out, "r7_join_tab")
	b.popup.close()
	b.command({"kind": "join", "unit": p.id, "with": m.id})
	_go(b, b.Rules.ORDER_DELAY + 15.0)
	cam.position = m.pos - right * 120.0 - fwd * 60.0
	cam._set_zoom(2.0)
	await _shot(out, "r8_riding_to_join")
	_go(b, 90.0)
	cam.position = m.pos
	cam._set_zoom(2.5)
	await _shot(out, "r9_joined")

	# the general's slider (Movement tab)
	await _popup(b, m, 0)
	await _shot(out, "r10_general")
	b.popup.close()
	quit()
