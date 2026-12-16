extends SceneTree
## Pictures of the 17 Dec 2026 fixes, each set up straight into its case (your rule: "check each scenario by putting
## them already in that scenario"): the route charge, backing off a fight, the red Move rectangle with your own group
## in the way, the lock left and right, the front lock with another group's placement box, the speech's left.
## Run: --path . --resolution 1600x900 --script res://tests/fix_shots.gd -- <folder>

var b = null
var cam: Camera2D = null
var out := ""


func _initialize() -> void:
	_run.call_deferred()
	create_timer(900.0).timeout.connect(quit)


func _shot(name: String) -> void:
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("shot ", name)


func _fresh() -> void:
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 30:
		await process_frame
	for n in current_scene.get_children():
		if n is Camera2D:
			cam = n
		if "units" in n:
			b = n
	b.messengers = false
	b.paused = true
	b.ais = []
	b.victory_rules = false
	b.running_rules = true


func _only(keep: Array) -> void:
	for x in b.units:
		if not x in keep:
			x.state = "gone"
			x.pos = Vector2(-90000 - x.id * 500, -90000)


func _pick(side_me: bool, kinds: Array, skip := []):
	for x in b.units:
		if (x.side == b.me) == side_me and x.type in kinds and not x in skip:
			return x
	return null


func _line(x, men := 1200.0) -> void:
	x.wide = 0
	x.ranks = 8
	x.has_move = false
	x.attack_target = null
	x.men = men
	x.max_men = men


func _run() -> void:
	out = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	await _route()
	await _backoff()
	await _boxes()
	await _speech()
	quit()


## The route charge: my line holds the enemy; my riders 110 m behind it ride out past his flank, round, into his back.
func _route() -> void:
	await _fresh()
	var u = _pick(true, ["infantry"])
	var e = _pick(false, ["infantry"])
	var r = _pick(true, ["cavalry", "mobile"])
	_only([u, e, r])
	_line(u)
	_line(e)
	e.pos = u.pos + Vector2(0, 90000)
	b.form_now(u, "line")
	b.advance(2.0)
	var f: Vector2 = u.facing()
	var s: Vector2 = f.rotated(PI / 2)
	r.state = "idle"
	r.men = 1500.0
	r.max_men = 1500.0
	e.angle = u.angle + PI
	e.pos = u.pos + f * (u.depth() * 0.5 + e.depth() * 0.5 + 0.3)
	r.angle = u.angle
	r.pos = u.pos - f * 110.0
	r.gen_pos = r.gen_station()
	e.gen_pos = e.gen_station()
	b._update_visibility(true)
	b.command({"kind": "attack", "unit": e.id, "target": u.id, "fast": false})
	b.command({"kind": "stance", "unit": e.id, "stance": "hold", "force": 1.0})
	var t := 0.0
	while not b.in_contact(u) and t < 200.0:
		b.advance(0.5)
		t += 0.5
	b.command({"kind": "stance", "unit": u.id, "stance": "hold", "force": 1.0})
	var flank: float = e.width() * 0.5 + 35.0
	var path := [r.pos + s * (r.width() * 0.5 + 3.0), u.pos + s * flank - f * 60.0, e.pos + s * flank, e.pos + s * flank + f * 50.0,
		e.pos + s * (flank - 20.0) + f * 75.0, e.pos + s * (e.width() * 0.2) + f * 62.0, e.pos + f * (e.depth() * 0.5 + 6.0)]
	b.command({"kind": "route", "unit": r.id, "path": path})
	cam.position = u.pos + f * 10.0 + s * 40.0
	cam._set_zoom(1600.0 / (e.width() + 260.0))
	b.advance(0.5)
	await _shot("route_1_start")
	var marks := [[30.0, "route_2_out_past_his_flank"], [55.0, "route_3_round_the_bend"], [80.0, "route_4_u_turn"], [88.0, "route_5_strike"], [93.0, "route_6_spreading"], [110.0, "route_7_along_his_back"], [150.0, "route_8_later"]]
	var t2 := 0.5
	for m in marks:
		b.advance(float(m[0]) - t2)
		t2 = float(m[0])
		await _shot(String(m[1]))


## Backing off: my line fighting his; Move straight back; he follows (his choice).
func _backoff() -> void:
	await _fresh()
	var u = _pick(true, ["infantry"])
	var e = _pick(false, ["infantry"])
	_only([u, e])
	_line(u)
	_line(e)
	e.pos = u.pos + Vector2(0, 90000)
	b.form_now(u, "line")
	b.advance(2.0)
	var f: Vector2 = u.facing()
	e.angle = u.angle + PI
	e.pos = u.pos + f * (u.depth() * 0.5 + e.depth() * 0.5 + 0.3)
	e.gen_pos = e.gen_station()
	b._update_visibility(true)
	b.command({"kind": "attack", "unit": e.id, "target": u.id, "fast": false})
	b.command({"kind": "stance", "unit": e.id, "stance": "hold", "force": 1.0})
	var t := 0.0
	while not b.in_contact(u) and t < 200.0:
		b.advance(0.5)
		t += 0.5
	b.advance(5.0)
	cam.position = u.pos - f * 30.0
	cam._set_zoom(1600.0 / (u.width() + 160.0))
	b.order_mode = {"kind": "move", "unit": u}
	b.dbg_mouse = u.pos - f * 60.0
	await _shot("back_1_fighting_move_back_box")
	b.order_mode = {}
	b.dbg_mouse = Vector2.INF
	b.command({"kind": "move", "unit": u.id, "pos": u.pos - f * 60.0, "angle": u.angle, "fast": false})
	b.advance(20.0)
	await _shot("back_2_after_20s")
	b.advance(30.0)
	await _shot("back_3_after_50s")


## The Move rectangle: red through my own group; free just behind it; locked to the side; front locked level with
## another group's placement box.
func _boxes() -> void:
	await _fresh()
	var u = _pick(true, ["infantry"])
	var fr = _pick(true, ["infantry"], [u])
	var fr2 = _pick(true, ["infantry"], [u, fr])
	_only([u, fr, fr2])
	for x in [u, fr, fr2]:
		_line(x, 800.0)
	var f: Vector2 = u.facing()
	var s: Vector2 = f.rotated(PI / 2)
	fr.angle = u.angle
	fr.pos = u.pos + f * 90.0
	fr2.angle = u.angle
	fr2.pos = u.pos + s * (u.width() + 60.0)
	b.form_now(u, "line")
	b.form_now(fr, "line")
	b.form_now(fr2, "line")
	b.advance(1.0)
	cam.position = u.pos + f * 70.0 + s * (u.width() * 0.5 + 30.0)
	cam._set_zoom(1600.0 / (u.width() * 2.0 + 260.0))
	b.order_mode = {"kind": "move", "unit": u}
	b.dbg_mouse = fr.pos + f * (fr.depth() * 0.5 + u.depth() * 0.5 + 40.0)
	await _shot("box_1_through_my_own_group_red")
	b.dbg_mouse = fr.pos - f * (fr.depth() * 0.5 + u.depth() * 0.5 + 3.0)
	await _shot("box_2_just_behind_it_allowed")
	# the side lock: no group beside it in the way
	fr.pos = u.pos + f * 400.0
	fr2.pos = u.pos + s * 4000.0
	b.advance(0.1)
	cam.position = u.pos - s * (u.width() * 0.5 + 40.0)
	b.dbg_mouse = u.pos - s * (u.width() + 30.0) + f * 3.0
	await _shot("box_3_locked_to_the_left")
	# the front lock: fr2 sent 150 m forward, beside
	fr2.pos = u.pos + s * (u.width() + 60.0)
	fr2.has_move = true
	fr2.move_target = fr2.pos + f * 150.0
	b.advance(0.1)
	cam.position = u.pos + f * 90.0 + s * (u.width() * 0.5 + 30.0)
	var lvl: float = (fr2.move_target - u.pos).dot(f) + fr2.depth() * 0.5 - u.depth() * 0.5
	b.dbg_mouse = u.pos + f * (lvl + 2.0) - s * 25.0
	await _shot("box_4_front_level_with_the_other_groups_box")
	b.order_mode = {}
	b.dbg_mouse = Vector2.INF


## The speech: Move to the group's left (screen left, the group facing up the screen).
func _speech() -> void:
	await _fresh()
	b.messengers = true
	var u = _pick(true, ["infantry"])
	_only([u])
	var f: Vector2 = u.facing()
	var left: Vector2 = f.rotated(-PI / 2)
	cam.position = u.pos - left * 0.0
	cam._set_zoom(1600.0 / (u.width() + 300.0))
	b.paused = false
	b.command({"kind": "move", "unit": u.id, "pos": u.pos + left * 120.0, "angle": u.angle, "fast": false})
	b.advance(0.3)
	b.paused = true
	await _shot("speech_move_to_its_left")
