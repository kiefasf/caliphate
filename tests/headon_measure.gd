extends "res://tests/law_measure.gd"
## Game Design 3.4e, step (b): foot head-on. Two blocks of foot meet front to front and fight
## (kills on, running off). Every step: men touching a friend, the deepest overlap with a friend,
## men touching an enemy, how far each group and its men have moved along the line of the fight,
## how tightly men stand where the fronts meet (men per m2), the pressure on our men (3.4d) and the
## dead. Pictures at a few moments.
## Run: --headless --path . --script res://tests/headon_measure.gd -- <out folder> [even|three]

const COLORS := [Color(0.2, 0.3, 0.75), Color(0.75, 0.2, 0.15)]


## men of group u touching a man of group v (bodies within 2 cm)
func _foe_touch(b, u, v) -> int:
	var m: PackedFloat32Array = b.bodies.crowd.bodies(u.id)
	var o: PackedFloat32Array = b.bodies.crowd.bodies(v.id)
	var grid := {}
	for j in o.size() / 3:
		var c := Vector2i(floori(o[j * 3] / 2.0), floori(o[j * 3 + 1] / 2.0))
		if not grid.has(c): grid[c] = []
		grid[c].append(j)
	var n := 0
	for i in m.size() / 3:
		var p := Vector2(m[i * 3], m[i * 3 + 1])
		var c := Vector2i(floori(p.x / 2.0), floori(p.y / 2.0))
		var t := false
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				for j in grid.get(c + Vector2i(dx, dy), []):
					if _over(p, m[i * 3 + 2], Vector2(o[j * 3], o[j * 3 + 1]), o[j * 3 + 2], 0) > -0.02: t = true
		if t: n += 1
	return n


## mean place of a group's men, and men per m2 in the 2 m on our side of the line where the fronts meet,
## over the middle 80% of the front
func _pack(b, u, line: Vector2, along: Vector2) -> float:
	var m: PackedFloat32Array = b.bodies.crowd.bodies(u.id)
	var half: float = u.width() * 0.4
	var n := 0
	for i in m.size() / 3:
		var p := Vector2(m[i * 3], m[i * 3 + 1]) - line
		var a := p.dot(along)
		var s := p.dot(along.orthogonal())
		if a >= -2.0 and a <= 0.0 and absf(s) <= half: n += 1
	return n / (2.0 * half * 2.0)


## the front of group u: where its foremost men stand (the 95th in 100 along its facing)
func _front(b, u, along: Vector2) -> Vector2:
	var m: PackedFloat32Array = b.bodies.crowd.bodies(u.id)
	var d := []
	for i in m.size() / 3: d.append(Vector2(m[i * 3], m[i * 3 + 1]).dot(along))
	d.sort()
	var at: float = d[mini(d.size() - 1, int(d.size() * 0.95))]
	return _mean(b, u) + along * (at - _mean(b, u).dot(along))


func _mean(b, u) -> Vector2:
	var m: PackedFloat32Array = b.bodies.crowd.bodies(u.id)
	var s := Vector2.ZERO
	for i in m.size() / 3: s += Vector2(m[i * 3], m[i * 3 + 1])
	return s / maxf(1.0, m.size() / 3.0)


func _shot2(b, us: Array, at: Vector2, path: String, px := 9.0) -> void:
	var w := 1100
	var h := 700
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	img.fill(Color(0.86, 0.85, 0.8))
	var bb: Vector2 = KIND_BODY[0]
	for u in us:
		var m: PackedFloat32Array = b.bodies.crowd.bodies(u.id)
		for i in range(0, m.size(), 3):
			var p := Vector2(m[i], m[i + 1])
			var f := Vector2.from_angle(m[i + 2]) * bb.y
			for s in [-1.0, -0.5, 0.0, 0.5, 1.0]:
				var q: Vector2 = (p + f * s - at) * px + Vector2(w, h) * 0.5
				var r := int(bb.x * px)
				for yy in range(-r, r + 1):
					for xx in range(-r, r + 1):
						if xx * xx + yy * yy > r * r: continue
						var X := int(q.x) + xx
						var Y := int(q.y) + yy
						if X >= 0 and Y >= 0 and X < w and Y < h: img.set_pixel(X, Y, COLORS[u.side])
	img.save_png(path)


func _fight(out: String, name: String, men_e: int, ranks_e: int, secs: float, every := 10.0, shots := {}, ours := "") -> void:
	var fb: Array = await _battle()
	var b = fb[1]
	b.running_rules = false
	var a = _unit(b, 0, "infantry", 1000, 8, AT, UP)
	var e = _unit(b, 1, "infantry", men_e, ranks_e, Vector2.ZERO, DOWN)
	_facing(a, e, 10.0)
	b.command({"kind": "attack", "unit": a.id, "target": e.id, "fast": false})
	b.command({"kind": "attack", "unit": e.id, "target": a.id, "fast": false})
	b._step()
	var along: Vector2 = Vector2.from_angle(a.angle)
	var line: Vector2 = a.pos + along * (a.depth() / 2.0 + 5.0)
	var a0: Vector2 = a.pos
	var am0: Vector2 = _mean(b, a)
	var e0: Vector2 = e.pos
	var t0: float = b.time
	if shots.is_empty(): shots = {5.0: "05s", 30.0: "30s", secs - 0.05: "end"}
	print("%s: ours 1,000 foot 8 deep, the enemy %d foot %d deep, front to front 10 m apart, both ordered to attack" % [name, men_e, ranks_e])
	var rows := 0
	var tf_most := 0
	var deep := 0.0
	while b.time < t0 + secs:
		b._step()
		var t: float = b.time - t0
		var ta: Array = _touch(b, a, 0)
		var te: Array = _touch(b, e, 0)
		if ours != "" and t >= 20.0 and t < 20.1: b.command({"kind": "engage", "unit": a.id, "setting": ours})
		if ta[0] + te[0] > 10 and ta[0] + te[0] > tf_most / 2: print("    %.1f s: %d of ours, %d of theirs touching a friend; men %d / %d" % [t, ta[0], te[0], a.men, e.men])
		tf_most = maxi(tf_most, ta[0] + te[0])
		deep = maxf(deep, maxf(ta[1], te[1]))
		for k in shots.keys():
			if t >= k and t < k + 0.1:
				_shot2(b, [a, e], (a.pos + e.pos) * 0.5, out.path_join("headon_%s_%s.png" % [name, shots[k]]))
		if fmod(t + 0.001, every) < 0.1:
			var ma: Vector2 = _mean(b, a)
			var fronts: Vector2 = (ma + _mean(b, e)) * 0.5
			var pr: PackedFloat32Array = b.bodies.crowd.pressure(a.id)
			var ps := Array(pr)
			ps.sort()
			var med: float = ps[ps.size() / 2] if ps.size() > 0 else 0.0
			var top: float = ps[ps.size() - 1] if ps.size() > 0 else 0.0
			print("  %5.1f s  touching a friend: ours %3d theirs %3d (deepest %.3f m)  touching an enemy: ours %3d theirs %3d   ours moved %+.2f m (men %+.2f m), theirs %+.2f m   packed %.2f men/m2   pressure on ours median %.0f most %.0f N   men %d / %d   off places %d / %d   %s%s / %s" % [
				t, ta[0], te[0], maxf(ta[1], te[1]), _foe_touch(b, a, e), _foe_touch(b, e, a),
				(a.pos - a0).dot(along), (ma - am0).dot(along), (e.pos - e0).dot(along),
				_pack(b, a, _front(b, a, along), along), med, top, a.men, e.men, int(b.bodies.crowd.report(a.id)[3]), int(b.bodies.crowd.report(e.id)[3]), "PAUSE " if b._paused(a, e) else "", a.engage, e.engage])
			rows += 1
	print("  most men touching a friend at one step: %d; deepest overlap with a friend %.3f m" % [tf_most, deep])
	_done(fb)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else "user://headon"
	DirAccess.make_dir_recursive_absolute(out)
	var only: String = args[1] if args.size() > 1 else ""
	if only == "" or only == "even": await _fight(out, "even", 1000, 8, 120.0)
	if only == "" or only == "three": await _fight(out, "three", 3000, 24, 120.0)
	if only == "" or only == "give": await _fight(out, "give", 1000, 8, 90.0, 10.0, {}, "give")
	if only == "cycle": await _fight(out, "cycle", 1000, 8, 1320.0, 30.0, {895.0: "14m55", 915.0: "15m15", 960.0: "16m", 1210.0: "20m10", 1260.0: "21m"})
	quit(0)
