extends SceneTree
## Game Design 3.4d, step 1: how tightly men stand today. Each man's cover is how much of the
## ground within R of him is covered by men's bodies (his own too), friend or foe, nearer men counting
## more (a cone: full at his centre, nothing at R). A body's area is its capsule in the crowd
## module. Prints, for each kind of man and what his group is doing, the median, 90th, 99th
## percentile and the highest cover seen, sampled through a whole AI-against-AI battle.
## Run: --headless --path . --script res://tests/pack_measure.gd -- [seed] [minutes] [every]
const R := 1.5
const CELL := 1.5
const AREA := [0.271, 0.189, 1.123]   # foot, archer, rider: pi r^2 + 2r * 2h of bodies.gd

var b
var data := {}   # category -> PackedFloat32Array

const BODY := [Vector2(0.25, 0.075), Vector2(0.21, 0.06), Vector2(0.3, 0.7)]
const STEP := 0.15
const TRUE_PER_CAT := 30
var truth := {}    # category -> [true cone cover..]
var overlap := {}  # category -> [ground within R of him inside two bodies at once..]

## The true picture around a man: points every STEP within R, each tested against every body
## (its real capsule, turned to its facing). Cone-weighted ground covered, and how much is
## covered twice (bodies sitting inside each other).
static func true_cover(grid: Dictionary, p: Vector2) -> Vector2:
	var near := []
	var c := Vector2i(floori(p.x / CELL), floori(p.y / CELL))
	for dx in range(-2, 3):
		for dy in range(-2, 3):
			for e in grid.get(c + Vector2i(dx, dy), []):
				if (e[1] as Vector2).distance_to(p) < R + 1.0:
					near.append(e)
	var w_all := 0.0
	var w_cov := 0.0
	var w_two := 0.0
	var n := int(R / STEP)
	for ix in range(-n, n + 1):
		for iy in range(-n, n + 1):
			var q := p + Vector2(ix, iy) * STEP
			var d := q.distance_to(p)
			if d >= R:
				continue
			var w := 1.0 - d / R
			w_all += w
			var hits := 0
			for e in near:
				var bd: Vector2 = BODY[e[5]]
				var ax := Vector2(cos(e[6]), sin(e[6])) * bd.y
				var a: Vector2 = e[1] - ax
				var s: Vector2 = ax * 2.0
				var t := clampf((q - a).dot(s) / s.length_squared(), 0.0, 1.0)
				if q.distance_to(a + s * t) <= bd.x:
					hits += 1
					if hits >= 2:
						break
			if hits >= 1: w_cov += w
			if hits >= 2: w_two += w
	return Vector2(w_cov / w_all, w_two / w_all)

func _initialize() -> void:
	_run.call_deferred()
	create_timer(900.0).timeout.connect(func():
		print("FAIL: gave up")
		quit(1))

static func kind_of(u) -> int:
	return 1 if u.type == "archers" else (2 if u.is_cav() else 0)

## Cover of a man at p from the men in the grid (his own index skipped).
static func cover(grid: Dictionary, p: Vector2, me: int) -> float:
	var c := Vector2i(floori(p.x / CELL), floori(p.y / CELL))
	var s := 0.0
	for dx in range(-2, 3):
		for dy in range(-2, 3):
			var cell: Array = grid.get(c + Vector2i(dx, dy), [])
			for e in cell:
				if e[5] == 2:
					# a horse is long: three points along it, a third of its body each
					var ax := Vector2(cos(e[6]), sin(e[6])) * 0.6
					for q in [e[1] - ax, e[1], e[1] + ax]:
						var dq: float = p.distance_to(q)
						if dq < R:
							s += float(e[2]) / 3.0 * (1.0 - dq / R)
					continue
				var d: float = p.distance_to(e[1])
				if d < R:
					s += float(e[2]) * (1.0 - d / R)
	return s / (PI * R * R / 3.0)

func _sample() -> void:
	var grid := {}
	var men := []   # [index, pos, area, category, side]
	var idx := 0
	for u in b.units:
		if u.state == "gone":
			continue
		var m: PackedFloat32Array = b.bodies.crowd.bodies(u.id)
		var k := kind_of(u)
		var cat: String = ["foot", "archers", "riders"][k] + " " + u.state
		if u.shield: cat += " shieldwall"
		if u.loose: cat += " loose"
		for i in range(0, m.size(), 3):
			var p := Vector2(m[i], m[i + 1])
			var e := [idx, p, AREA[k], cat, u.side, k, m[i + 2]]
			men.append(e)
			var c := Vector2i(floori(p.x / CELL), floori(p.y / CELL))
			if not grid.has(c): grid[c] = []
			grid[c].append(e)
			idx += 1
	var taken := {}
	for e in men:
		var v := cover(grid, e[1], e[0])
		# a man within 1 m of an enemy man is at the front of a fight
		var front := false
		var c := Vector2i(floori(e[1].x / CELL), floori(e[1].y / CELL))
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				for f in grid.get(c + Vector2i(dx, dy), []):
					if f[4] != e[4] and (f[1] as Vector2).distance_to(e[1]) < 1.0:
						front = true
		var cat: String = e[3] + (" (touching the enemy)" if front else "")
		if not data.has(cat): data[cat] = PackedFloat32Array()
		data[cat].append(v)
		if not truth.has(cat): truth[cat] = []
		if not overlap.has(cat): overlap[cat] = []
		if int(taken.get(cat, 0)) < TRUE_PER_CAT and randf() < 0.05 + float(TRUE_PER_CAT) / maxf(float(data[cat].size()), 1.0):
			taken[cat] = int(taken.get(cat, 0)) + 1
			var tc := true_cover(grid, e[1])
			truth[cat].append(tc.x - v)
			overlap[cat].append(tc.y)

func _run() -> void:
	# the ruler first: an endless block at the formation's spacing (3.2), 1.0 m by 1.5 m
	var grid := {}
	var i := 0
	for x in range(-20, 21):
		for y in range(-14, 15):
			var p := Vector2(x * 1.0, y * 1.5)
			var c := Vector2i(floori(p.x / CELL), floori(p.y / CELL))
			if not grid.has(c): grid[c] = []
			grid[c].append([i, p, AREA[0], "", 0, 0, 0.0])
			i += 1
	var exact := AREA[0] / (1.0 * 1.5)
	print("ruler true cover %.1f%%" % (100.0 * true_cover(grid, Vector2.ZERO).x))
	print("ruler: foot at 1.0 x 1.5 m cover %.1f%% (ground covered exactly %.1f%%)" % [100.0 * cover(grid, Vector2.ZERO, -1), 100.0 * exact])
	var args := OS.get_cmdline_user_args()
	var sd := int(args[0]) if args.size() > 0 else 11
	var mins := float(args[1]) if args.size() > 1 else 30.0
	var every := float(args[2]) if args.size() > 2 else 2.5
	change_scene_to_file("res://scenes/battle.tscn")
	for k in 20:
		await process_frame
	for c in current_scene.get_children():
		if "units" in c: b = c
	seed(sd)
	randomize()
	b.start(sd)
	b.add_ai(0)
	b.paused = true
	b.advance(1.0)
	_sample()
	var next := every * 60.0
	while b.time < mins * 60.0 and b.winner == -1:
		b.advance(2.0)
		if b.time >= next:
			next += every * 60.0
			_sample()
			await process_frame
	print("seed %d, %s of battle, a sample every %.1f min" % [sd, b.time_text(), every])
	var keys := data.keys()
	keys.sort()
	for k in keys:
		var a: Array = Array(data[k])
		a.sort()
		var n := a.size()
		print("%-52s men %7d  median %5.1f%%  90%% %5.1f%%  99%% %5.1f%%  highest %5.1f%%" % [k, n, 100.0 * a[n / 2], 100.0 * a[int(n * 0.9)], 100.0 * a[mini(int(n * 0.99), n - 1)], 100.0 * a[n - 1]])
	print("\nformula against the true shapes (true minus formula), and ground covered twice:")
	for k in keys:
		var t: Array = truth.get(k, [])
		var o: Array = overlap.get(k, [])
		if t.is_empty(): continue
		t.sort(); o.sort()
		print("%-52s checked %3d  true-formula median %+5.1f  range %+5.1f..%+5.1f   twice: median %4.1f%%  highest %4.1f%%" % [k, t.size(), 100.0 * t[t.size() / 2], 100.0 * t[0], 100.0 * t[-1], 100.0 * o[o.size() / 2], 100.0 * o[-1]])
	quit()
