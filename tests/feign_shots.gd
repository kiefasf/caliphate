extends SceneTree
## The feigned U retreat (Game Design 6.4) in pictures: the pop-up, the cursor behind the group
## and in front of it (refused), the run, the U standing, the enemy come into it.
## Run: --path . --script res://tests/feign_shots.gd -- <folder>

func _initialize() -> void:
	_run.call_deferred()
	create_timer(400.0).timeout.connect(quit)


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
	b.victory_rules = false
	b.ais.clear()
	b.paused = true
	var u = b.units[2]
	var e = null
	for x in b.units:
		if x.side == 1 and x.type == "infantry":
			e = x
			break
	for x in b.units:
		if x != u and x != e:
			x.state = "gone"
			x.pos = Vector2(-90000 - x.id * 500, -90000)
	e.men = 900.0
	e.max_men = 900.0
	e.spotted = true
	e.angle = u.angle + PI
	e.pos = u.pos + u.facing() * (u.depth() * 0.5 + e.depth() * 0.5 + 0.3)
	b.advance(2.0)

	# the pop-up, manoeuvres tab
	cam.position = u.pos - u.facing() * 30.0
	cam._set_zoom(4.0)
	for i in 3:
		await process_frame
	var ct: Transform2D = b.get_viewport().get_canvas_transform()
	b.popup.open(u, ct * u.pos, b._screen_rect(u))
	b.popup._tab = 1
	b.popup._fill()
	b.popup._place()
	await _shot(out, "f0_popup")
	b.popup.close()

	# the cursor behind the group, then in front (refused)
	b.begin_order("feign", u)
	b.dbg_mouse = u.pos - u.facing() * 45.0
	await _shot(out, "f1_cursor_behind")
	b.dbg_mouse = u.pos + u.facing() * 40.0 + Vector2(0, 0)
	await _shot(out, "f2_cursor_in_front")
	b.order_mode = {}
	b.popup._speeds["%d:backstep" % u.id] = 0.5
	b.begin_order("backstep", u)
	b.dbg_mouse = u.pos - u.facing() * 30.0
	await _shot(out, "f2b_backstep_cursor")
	b.order_mode = {}
	b.dbg_mouse = Vector2.INF

	# the run
	b.command({"kind": "feign", "unit": u.id, "pos": u.pos - u.facing() * 45.0})
	b.advance(b.Rules.ORDER_DELAY + 9.0)
	cam.position = u.pos + u.facing() * 10.0
	await _shot(out, "f3_running")
	cam._set_zoom(14.0)
	cam.position = u.pos + Vector2.from_angle(u.angle + PI / 2.0) * 20.0
	await _shot(out, "f3b_running_close")
	cam.position = u.pos + Vector2.from_angle(u.angle + PI / 2.0) * (u.width() * 0.5 - 30.0) + u.facing() * 12.0
	await _shot(out, "f3c_running_end")
	cam.position = e.pos
	for i in 3:
		await process_frame
	var ct2: Transform2D = b.get_viewport().get_canvas_transform()
	b.popup.open(e, ct2 * e.pos, b._screen_rect(e))
	b.popup._tab = 0
	b.popup._fill()
	b.popup._place()
	await _shot(out, "h1_halt_the_chase")
	b.popup.close()
	cam.position = u.pos
	for i in 3:
		await process_frame
	var ct3: Transform2D = b.get_viewport().get_canvas_transform()
	b.popup.open(u, ct3 * u.pos, b._screen_rect(u))
	b.popup._tab = 1
	b.popup._fill()
	b.popup._place()
	await _shot(out, "k1_cancel")
	b.popup.close()
	cam._set_zoom(4.0)
	b.advance(30.0)
	cam.position = u.pos + u.facing() * 15.0
	await _shot(out, "f4_in_the_u")
	while u.wrap < 0.5:
		b.advance(0.5)
	cam.position = u.pos + u.facing() * 15.0
	await _shot(out, "f5_closing")
	while u.wrap < 1.0:
		b.advance(0.5)
	b.advance(2.0)
	await _shot(out, "f6_closed")
	cam._set_zoom(2.5)
	await _shot(out, "f6b_closed_wide")
	cam._set_zoom(9.0)
	cam.position = u.pos + u.facing() * 12.0 + Vector2.from_angle(u.angle + PI / 2.0) * (e.width() * 0.5 + 5.0)
	await _shot(out, "f7_corner")
	print("bend ", u.bend, " hollow ", u.hollow, " closed ", u.closed_on, " e trapped ", e.trapped)
	print(b.events.slice(-4))
	quit()
