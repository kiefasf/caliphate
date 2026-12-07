extends SceneTree
## The U closing in a column of files (Game Design 6.4b), Wings forward (6.4c) and the
## infantry pop-up's manoeuvres, in pictures.
## Run: --path . --script res://tests/closing_shots.gd -- <folder>

func _initialize() -> void:
	_run.call_deferred()
	create_timer(600.0).timeout.connect(quit)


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
	var u = null
	var e = null
	var e2 = null
	for x in b.units:
		if u == null and x.side == 0 and x.type == "infantry":
			u = x
		if e == null and x.side == 1 and x.type == "infantry":
			e = x
		elif e2 == null and x.side == 1 and x.type == "infantry":
			e2 = x
	for x in b.units:
		if x != u and x != e and x != e2:
			x.state = "gone"
			x.pos = Vector2(-90000 - x.id * 500, -90000)
	u.men = 1200.0
	u.max_men = 1200.0
	e.men = 900.0
	e.max_men = 900.0
	e.spotted = true
	e.pos = u.pos + u.facing() * 600.0
	var rk: int = maxi(u.ranks / 2, 4)
	b.command({"kind": "arrange", "unit": u.id, "ranks": rk})
	b.advance(1.0)
	var _w1: float = b.time
	while (u.ranks != rk or u.reform_t < 1.0) and b.time - _w1 < 300.0:
		b.advance(1.0)
	e.angle = u.angle + PI
	e.pos = u.pos + u.facing() * (u.depth() * 0.5 + e.depth() * 0.5 + 0.3)
	e2.men = 900.0
	e2.max_men = 900.0
	e2.spotted = true
	e2.angle = e.angle
	e2.pos = e.pos + Vector2.from_angle(u.angle + PI / 2.0) * (e.width() + 15.0)
	b.advance(3.0)

	cam.position = u.pos - u.facing() * 30.0
	cam._set_zoom(4.0)
	for i in 3:
		await process_frame

	b.running_rules = false
	b.command({"kind": "backstep", "unit": u.id, "pos": u.pos - u.facing() * 40.0})
	var _w2: float = b.time
	while (not u.feign) and b.time - _w2 < 300.0:
		b.advance(0.5)
	var _w3: float = b.time
	while (u.feign) and b.time - _w3 < 300.0:
		b.advance(1.0)
	cam._set_zoom(4.6)
	cam.position = u.pos + u.facing() * 20.0
	await _shot(out, "n0_u_standing")
	var _w4: float = b.time
	while (u.wrap <= 0.0) and b.time - _w4 < 300.0:
		b.advance(0.5)
	cam._set_zoom(6.0)
	var i := 1
	for w in [0.2, 0.45, 0.7]:
		var _w5: float = b.time
		while (u.wrap < w) and b.time - _w5 < 300.0:
			b.advance(0.25)
		cam.position = u.pos + u.facing() * 20.0
		await _shot(out, "n%d_closing_%d" % [i, roundi(w * 100.0)])
		_log(b, u, e, e2, w)
		i += 1
	cam._set_zoom(9.0)
	cam.position = u.pos + u.facing() * 20.0 + Vector2.from_angle(u.angle + PI / 2.0) * (e.width() * 0.5 + 6.0)
	await _shot(out, "n4_corner")
	var _w6: float = b.time
	while (u.wrap < 1.0) and b.time - _w6 < 300.0:
		b.advance(0.5)
	b.advance(3.0)
	cam._set_zoom(6.0)
	cam.position = u.pos + u.facing() * 20.0
	await _shot(out, "n5_closed")
	_log(b, u, e, e2, 1.0)
	b.advance(120.0)
	await _shot(out, "n6_two_min_later")
	_log(b, u, e, e2, 9.0)

	print(b.events.slice(-8))
	quit()


func _log(b, u, e, e2, w) -> void:
	var t := []
	for x in u.touches:
		t.append("%s %s->%s %.0f/%.0f" % [x["foe"].name, x["edge"], x["foe_edge"], x["my_men"], x["foe_men"]])
	print("held=%d e.loose=%s e2.loose=%s " % [u.held, e.loose, e2.loose], "w=%.2f hollow=%s e2.pos=%s e2 men %.1f state %s | u touches: %s" % [w, u.hollow, e2.pos, e2.men, e2.state, t])
	var t2 := []
	for x in e2.touches:
		t2.append("%s %s->%s %.0f" % [x["foe"].name, x["edge"], x["foe_edge"], x["my_men"]])
	print("   e2 touches: %s" % [t2])
