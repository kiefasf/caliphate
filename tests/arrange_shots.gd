extends SceneTree
## The arrangement tab (Game Design 4.1, 4.3, 4.4) in pictures: the tab, a new depth chosen,
## the men walking to their new places, then shield wall and facing both ways, close up.
## Run: --path . --script res://tests/arrange_shots.gd -- <folder>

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
	b.paused = true
	var u = b.units[2]
	cam.position = u.pos + Vector2(0, -60)
	cam._set_zoom(5.0)
	for i in 10:
		await process_frame
	var ct: Transform2D = b.get_viewport().get_canvas_transform()
	b.popup.open(u, ct * u.pos, b._screen_rect(u))
	b.popup._tab = 2
	b.popup._fill()
	b.popup._place()
	await _shot(out, "a0_arrangement_tab")
	b.popup._set_want(16)
	await _shot(out, "a1_sixteen_deep")
	b.popup._give.pressed.emit()
	b.advance(b.Rules.ORDER_DELAY + 0.2)
	print("ordered: ranks ", u.ranks, " re-forming ", snappedf(u.reform_t, 0.01), " takes ", snappedf(u.reform_len, 0.1), " s")
	cam._set_zoom(7.0)
	cam.position = u.pos
	for k in [0.3, 0.6]:
		b.advance(u.reform_len * (k - u.reform_t))
		await _shot(out, "a2_reforming_%d" % roundi(k * 100))
	b.advance(u.reform_len + 1.0)
	await _shot(out, "a3_reformed")
	b.begin_order("shield", u)
	b.advance(b.Rules.ORDER_DELAY + 0.2)
	cam._set_zoom(16.0)
	cam.position = u.pos + u.facing() * u.depth() * 0.3
	await _shot(out, "a4_shield_wall")
	cam._set_zoom(40.0)
	await _shot(out, "a4b_shield_close")
	for e in b.units:
		if e.side == 1 and e.type == "infantry":
			e.shield = true
			e.spotted = true
			cam.position = e.pos + e.facing() * e.depth() * 0.4
			break
	await _shot(out, "a4c_enemy_shield_close")
	cam._set_zoom(16.0)
	cam.position = u.pos + u.facing() * u.depth() * 0.3
	b.popup.open(u, ct * u.pos, b._screen_rect(u))
	b.popup._tab = 0
	b.popup._fill()
	b.popup._place()
	await _shot(out, "a5_move_greyed")
	b.popup.close()
	b.begin_order("shield", u)
	b.begin_order("both", u)
	b.advance(b.Rules.ORDER_DELAY + 0.2)
	print("shield ", u.shield, " both ", u.both)
	cam.position = u.pos
	await _shot(out, "a6_both_ways")
	quit()
