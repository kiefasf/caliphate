extends SceneTree
## The route charge alone (as in fix_shots.gd): my line holds the enemy; my riders ride out past his flank, round, into his back.
## Run: --path . --resolution 1600x900 --script res://tests/route_back_shots.gd -- <folder>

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
	var marks := [[30.0, "route_2_out_past_his_flank"], [55.0, "route_3_round_the_bend"], [62.0, "route_4_strike"], [66.0, "route_5_spreading"], [70.0, "route_6_across_his_back"], [78.0, "route_7_rows_behind"], [95.0, "route_8_later"], [125.0, "route_9_much_later"]]
	var t2 := 0.5
	for m in marks:
		b.advance(float(m[0]) - t2)
		t2 = float(m[0])
		await _shot(String(m[1]))


