extends "res://tests/headon_measure.gd"
## Riders on a flank (your picture, 12 Dec 2026): two blocks of foot fight head-on; 500 of our riders
## are sent at the enemy block from its side. Every 5 s: riders standing inside the enemy block (among
## its men, not at its edge), the deepest a horse sits inside an enemy man, men of the block touching
## a rider, the block's dead. Pictures. Run: --headless --path . --script res://tests/flank_measure.gd -- <out>

const BODY_OF := {"infantry": Vector2(0.25, 0.075), "archers": Vector2(0.21, 0.06), "mobile": Vector2(0.3, 0.7)}
const COLS := [Color(0.2, 0.3, 0.75), Color(0.75, 0.2, 0.15), Color(0.1, 0.55, 0.2)]


func _ov(p: Vector2, fa: float, ba: Vector2, q: Vector2, fb: float, bb: Vector2) -> float:
	var ha := Vector2.from_angle(fa) * ba.y
	var hb := Vector2.from_angle(fb) * bb.y
	var pts := Geometry2D.get_closest_points_between_segments(p - ha, p + ha, q - hb, q + hb)
	return ba.x + bb.x - (pts[0] as Vector2).distance_to(pts[1])


func _shot3(b, us: Array, cols: Array, at: Vector2, path: String, px := 5.0) -> void:
	var w := 1200
	var h := 800
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	img.fill(Color(0.86, 0.85, 0.8))
	for k in us.size():
		var u = us[k]
		var bb: Vector2 = BODY_OF[u.type]
		var m: PackedFloat32Array = b.bodies.crowd.bodies(u.id)
		for i in range(0, m.size(), 3):
			var p := Vector2(m[i], m[i + 1])
			var f := Vector2.from_angle(m[i + 2]) * bb.y
			for s in [-1.0, -0.66, -0.33, 0.0, 0.33, 0.66, 1.0]:
				var q: Vector2 = (p + f * s - at) * px + Vector2(w, h) * 0.5
				var r := maxi(1, int(bb.x * px))
				for yy in range(-r, r + 1):
					for xx in range(-r, r + 1):
						if xx * xx + yy * yy > r * r: continue
						var X := int(q.x) + xx
						var Y := int(q.y) + yy
						if X >= 0 and Y >= 0 and X < w and Y < h: img.set_pixel(X, Y, cols[k])
	img.save_png(path)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else "user://flank"
	DirAccess.make_dir_recursive_absolute(out)
	var fb: Array = await _battle()
	var b = fb[1]
	var a = _unit(b, 0, "infantry", 1000, 8, AT, UP)
	var e = _unit(b, 1, "infantry", 1000, 8, Vector2.ZERO, DOWN)
	_facing(a, e, 1.0)
	b.command({"kind": "attack", "unit": a.id, "target": e.id, "fast": false})
	b.command({"kind": "attack", "unit": e.id, "target": a.id, "fast": false})
	for s in 150: b._step()   # (15 s: the two fronts meet and fight)
	# 500 riders 80 m off the enemy's right end, facing it, sent at it at the gallop
	var r = _unit(b, 0, "mobile", 500, 4, e.pos + Vector2(e.width() / 2.0 + 80.0, 0.0), PI)
	if args.size() > 1 and args[1] == "behind":
		r.pos = e.pos + Vector2(e.width() * 0.1, -160.0)
		r.angle = DOWN + 0.4
	if args.size() > 1 and args[1] == "right":
		r.pos = e.pos - Vector2(e.width() / 2.0 + 80.0, 0.0)   # (his other end: facing down, his right is to the west)
		r.angle = 0.0
	if args.size() > 1 and args[1] == "rear":
		r.pos = e.pos - e.facing() * (e.depth() / 2.0 + 100.0)   # (straight behind it, 100 m off its rear, charging the rear)
		r.angle = e.angle
	b.command({"kind": "attack", "unit": r.id, "target": e.id, "fast": true})
	var t0: float = b.time
	var e0: int = e.men
	var running := args.size() > 2 and args[2] == "run"   # ("run": the danger bar on, so the block can break and run, 8.5)
	if running: b.running_rules = true
	print("riders: 1,000 foot fighting 1,000 head-on; 500 riders sent at the enemy block (%s)" % (args[1] if args.size() > 1 else "its end, 80 m"))
	var deep := 0.0
	var inside_most := 0
	while b.time < t0 + 90.0:
		b._step()
		var t: float = b.time - t0
		var rm: PackedFloat32Array = b.bodies.crowd.bodies(r.id)
		var em: PackedFloat32Array = b.bodies.crowd.bodies(e.id)
		# riders inside the block: enemy men on both sides of him, before and behind (within 2.5 m)
		var inside := 0
		var touch_foot := {}
		for i in rm.size() / 3:
			var p := Vector2(rm[i * 3], rm[i * 3 + 1])
			var q4 := [false, false, false, false]
			for j in em.size() / 3:
				var q := Vector2(em[j * 3], em[j * 3 + 1])
				var d := q - p
				if d.length() > 2.5: continue
				q4[(1 if d.x > 0.0 else 0) + (2 if d.y > 0.0 else 0)] = true
				var o := _ov(p, rm[i * 3 + 2], BODY_OF["mobile"], q, em[j * 3 + 2], BODY_OF["infantry"])
				deep = maxf(deep, o)
				if o > -0.02: touch_foot[j] = true
			if q4[0] and q4[1] and q4[2] and q4[3]: inside += 1
		inside_most = maxi(inside_most, inside)
		if fmod(t + 0.001, 5.0) < 0.1:
			print("  %4.0f s  riders among the enemy's men %3d   enemy men touching a rider %3d   deepest horse in a man %.2f m   enemy dead %d   riders %d   enemy %s, bar %.0f%%" % [t, inside, touch_foot.size(), deep, e0 - e.men, r.men, e.state, 100.0 * e.bar])
		for k in ([10.0, 15.0, 20.0, 30.0, 40.0, 50.0, 60.0, 75.0, 89.9] if running else [10.0, 15.0, 20.0, 40.0, 89.9]):
			if t >= k and t < k + 0.1:
				_shot3(b, [a, e, r], COLS, e.pos + Vector2(e.width() * 0.3, 0.0), out.path_join("flank_%02ds.png" % int(k)))
				if k >= 15.0 and k <= 40.0:   # (close up on the middle of the enemy's rear, 30 m across)
					_shot3(b, [a, e, r], COLS, e.pos - e.facing() * (e.depth() * 0.5), out.path_join("flank_%02ds_close.png" % int(k)), 40.0)
	print("  most riders among the enemy's men at once: %d; deepest a horse sat in a man: %.2f m" % [inside_most, deep])
	_done(fb)
	quit(0)
