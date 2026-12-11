extends "res://tests/pressure_measure.gd"
## Game Design 3.4e, guard 5 (decided 11 Dec 2026): standing ranks first. A group alone, foot,
## archers and riders: standing, marching off, and turning to a new front (forming up). Measured
## every step: men touching a friend (a friend's body within 2 cm), the deepest overlap, how far
## each man moves in a step while his group stands (jiggling), and men off their places.
## Pictures at a few moments. Run: --headless --path . --script res://tests/law_measure.gd -- <out folder>

const PX := 9.0
const KIND_BODY := [Vector2(0.25, 0.075), Vector2(0.21, 0.06), Vector2(0.3, 0.7)]


static func _over(p: Vector2, fa: float, q: Vector2, fb: float, k: int) -> float:
	var bb: Vector2 = KIND_BODY[k]
	var ha := Vector2.from_angle(fa) * bb.y
	var hb := Vector2.from_angle(fb) * bb.y
	var pts := Geometry2D.get_closest_points_between_segments(p - ha, p + ha, q - hb, q + hb)
	return bb.x * 2.0 - (pts[0] as Vector2).distance_to(pts[1])


## [men touching a friend, deepest overlap] for one group now
func _touch(b, u, k: int) -> Array:
	var m: PackedFloat32Array = b.bodies.crowd.bodies(u.id)
	var grid := {}
	var n := m.size() / 3
	for i in n:
		var c := Vector2i(floori(m[i * 3] / 2.0), floori(m[i * 3 + 1] / 2.0))
		if not grid.has(c): grid[c] = []
		grid[c].append(i)
	var touching := 0
	var deep := 0.0
	for i in n:
		var p := Vector2(m[i * 3], m[i * 3 + 1])
		var c := Vector2i(floori(p.x / 2.0), floori(p.y / 2.0))
		var t := false
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				for j in grid.get(c + Vector2i(dx, dy), []):
					if j == i: continue
					var o := _over(p, m[i * 3 + 2], Vector2(m[j * 3], m[j * 3 + 1]), m[j * 3 + 2], k)
					if o > -0.02: t = true
					deep = maxf(deep, o)
		if t: touching += 1
	return [touching, deep]


func _shot(b, u, k: int, path: String) -> void:
	var w := 1100
	var h := 700
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	img.fill(Color(0.86, 0.85, 0.8))
	var m: PackedFloat32Array = b.bodies.crowd.bodies(u.id)
	var at: Vector2 = Vector2.ZERO
	for i in range(0, m.size(), 3): at += Vector2(m[i], m[i + 1])
	at /= maxf(1.0, m.size() / 3.0)
	var bb: Vector2 = KIND_BODY[k]
	for i in range(0, m.size(), 3):
		var p := Vector2(m[i], m[i + 1])
		var f := Vector2.from_angle(m[i + 2]) * bb.y
		for s in [-1.0, -0.5, 0.0, 0.5, 1.0]:
			var q: Vector2 = (p + f * s - at) * PX + Vector2(w, h) * 0.5
			var r := int(bb.x * PX)
			for yy in range(-r, r + 1):
				for xx in range(-r, r + 1):
					if xx * xx + yy * yy > r * r: continue
					var X := int(q.x) + xx
					var Y := int(q.y) + yy
					if X >= 0 and Y >= 0 and X < w and Y < h: img.set_pixel(X, Y, Color(0.2, 0.3, 0.75) if k != 2 else Color(0.55, 0.15, 0.4))
	img.save_png(path)


func _case(out: String, type: String, men: int, ranks: int, k: int) -> void:
	var fb: Array = await _battle()
	var b = fb[1]
	var u = _unit(b, 0, type, men, ranks, AT, UP)
	var steps := 0
	var touch_sum := 0.0
	var touch_most := 0
	var deep := 0.0
	var jig := 0.0
	var jig_sum := 0.0
	var jig_n := 0
	var prev := PackedFloat32Array()
	var phase := ""
	var first_ok := -1.0
	var phases := [["standing", 30.0], ["marching 100 m", 0.0], ["turning to a new front", 0.0]]
	for ph in phases:
		phase = ph[0]
		steps = 0; touch_sum = 0.0; touch_most = 0; deep = 0.0; jig = 0.0; jig_sum = 0.0; jig_n = 0; first_ok = -1.0
		var t0: float = b.time
		var dest: Vector2 = u.pos
		if phase == "marching 100 m":
			dest = u.pos + u.facing() * 100.0
			b.command({"kind": "move", "unit": u.id, "pos": dest, "angle": u.angle, "fast": false})
		elif phase == "turning to a new front":
			dest = u.pos + u.facing() * 20.0
			b.command({"kind": "move", "unit": u.id, "pos": dest, "angle": u.angle + PI / 2.0, "fast": false})
		var limit: float = 30.0 if phase == "standing" else 200.0
		var shots := 0
		while b.time < t0 + limit:
			b._step()
			steps += 1
			var tr: Array = _touch(b, u, k)
			touch_sum += tr[0]
			touch_most = maxi(touch_most, tr[0])
			deep = maxf(deep, tr[1])
			var m: PackedFloat32Array = b.bodies.crowd.bodies(u.id)
			if phase == "standing" and prev.size() == m.size() and b.time > t0 + 2.0:
				for i in range(0, m.size(), 3):
					var d := Vector2(m[i] - prev[i], m[i + 1] - prev[i + 1]).length()
					jig = maxf(jig, d); jig_sum += d; jig_n += 1
			prev = m
			var rep: PackedFloat32Array = b.bodies.crowd.report(u.id)
			if phase != "standing" and b.time > t0 + 3.0 and u.pos.distance_to(dest) < 0.5 and rep[3] == 0.0 and first_ok < 0.0:
				first_ok = b.time - t0
			if (phase == "standing" and shots == 0 and b.time >= t0 + 29.9) or (phase != "standing" and shots == 0 and b.time >= t0 + 10.0):
				_shot(b, u, k, out.path_join("%s_%s.png" % [type, phase.split(" ")[0]]))
				shots = 1
			if phase != "standing" and first_ok >= 0.0 and b.time > t0 + first_ok + 5.0:
				break
		var n: float = u.men
		var line := "%-9s %-24s touching a friend: %4.1f%% on average, most %4.1f%%; deepest %.3f m" % [type, phase, 100.0 * touch_sum / steps / n, 100.0 * touch_most / n, deep]
		if phase == "standing":
			line += "; moves a step %.2f cm on average, most %.2f cm" % [100.0 * jig_sum / maxi(1, jig_n), 100.0 * jig]
		else:
			line += "; all on their places %s" % ("after %.1f s" % first_ok if first_ok >= 0.0 else "NEVER")
		print(line)
	_done(fb)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else "user://law"
	DirAccess.make_dir_recursive_absolute(out)
	var only: String = args[1] if args.size() > 1 else ""
	if only == "" or only == "infantry": await _case(out, "infantry", 1000, 10, 0)
	if only == "" or only == "archers": await _case(out, "archers", 800, 8, 1)
	if only == "" or only == "mobile": await _case(out, "mobile", 1000, 3, 2)
	quit(0)
