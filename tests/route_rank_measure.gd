extends SceneTree
const Rules = preload("res://scripts/rules/rules.gd")
## The route charge (as in fix_shots.gd), measured every 2 s from 40 s on: where the riders stand behind his back, and how far
## each rank's riders are from their places. Run: --headless --path . --script res://tests/route_rank_measure.gd -- x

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

	var t2 := 0.5
	Engine.set_meta("perm_dbg", true)
	for k in 40:
		b.advance(2.0)
		t2 += 2.0
		if t2 > 40.0:
			_measure(r, e, t2)


func _measure(r, e, t2: float) -> void:
	var m: PackedFloat32Array = b.bodies.men_now(r)
	var ef: Vector2 = e.facing()
	var back: float = -e.depth() * 0.5
	var files: int = Rules.files_of(r.count(), r.shape())
	var sl := Rules.slots_of(r.type, r.count(), r.shape())
	var rot: float = r.angle + PI * 0.5
	var s0 := ""
	var buck := [0, 0, 0, 0, 0, 0]
	var fr := 0.0
	var frs := 0.0
	var nf := 0
	for i in range(0, m.size() / 3):
		var p := Vector2(m[i * 3], m[i * 3 + 1])
		var ly: float = (p - e.pos).dot(ef)
		var d: float = back - ly
		if d >= 0.0 and d < 60.0:
			buck[mini(int(d / 10.0), 5)] += 1
		if i < files and files > 0:
			var sp: Vector2 = sl[i].rotated(rot) + r.pos
			fr += d
			frs += back - (sp - e.pos).dot(ef)
			nf += 1
	var tbk: PackedFloat32Array = b.bodies._trail_back.get(r.id, PackedFloat32Array())
	if tbk.size() == m.size() / 3 and files > 0:
		var a0 := 0.0
		var amin := INF
		var smin := 0.0
		for i in tbk.size():
			if i < files:
				a0 += tbk[i]
			if tbk[i] < amin:
				amin = tbk[i]
				smin = i
		var sl0: Vector2 = sl[0]
		var slf: Vector2 = sl[files]
		print("   tb of slots 0..files avg %.1f; least tb %.1f at slot %d; slot0 %s slot[files] %s" % [a0 / files, amin, smin, str(sl0), str(slf)])
	if files > 0:
		var line := ""
		for rk in [0, 1, 3, 6, 9]:
			var h := [0, 0, 0, 0]
			for i in range(rk * files, mini((rk + 1) * files, m.size() / 3)):
				var dd: float = Vector2(m[i * 3], m[i * 3 + 1]).distance_to(sl[i].rotated(rot) + r.pos)
				h[0 if dd < 3.0 else (1 if dd < 10.0 else (2 if dd < 30.0 else 3))] += 1
			line += " rank%d %s" % [rk, str(h)]
		var es := Vector2(-ef.y, ef.x)
		var far_s := ""
		var kk := 0
		for i in range(0, files):
			var pp := Vector2(m[i * 3], m[i * 3 + 1])
			var sp2: Vector2 = sl[i].rotated(rot) + r.pos
			if pp.distance_to(sp2) > 30.0 and kk < 8:
				kk += 1
				far_s += " #%d at(%.0f,%.0f) place(%.0f,%.0f) tb %.0f" % [i, (pp - e.pos).dot(es), (pp - e.pos).dot(ef), (sp2 - e.pos).dot(es), (sp2 - e.pos).dot(ef), b.bodies._trail_back.get(r.id, PackedFloat32Array([0]))[i] if b.bodies._trail_back.get(r.id, PackedFloat32Array()).size() > i else -9.0]
		print("   far front:" + far_s)
		print("   from place (<3, <10, <30, more):" + line)
	print("t %.0f col %s deep %s trail %s files %d ranks %d grid front behind back %.1f | men 0-10 m %d 10-20 %d 20-30 %d 30-40 %d 40-50 %d 50+ %d | front-rank riders avg behind back %.1f, their places %.1f" % [t2, str(r.col), str(r.deep_col), str(r.trail_ride), r.wide, r.ranks, back - ((r.pos - e.pos).dot(ef) + r.depth() * 0.5 * r.facing().dot(ef)), buck[0], buck[1], buck[2], buck[3], buck[4], buck[5], fr / maxf(nf, 1), frs / maxf(nf, 1)])


