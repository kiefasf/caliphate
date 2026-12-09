extends SceneTree
## Game Design 3.4d, "no touching for no reason": how often a man's body touches a friend's,
## and how deep bodies sit inside each other, for each kind of man and what his group is doing.
## Bodies are the crowd module's capsules (bodies.gd), turned to each man's facing.
## Run: --headless --path . --script res://tests/touch_measure.gd -- [seed] [minutes] [every]
const BODY := [Vector2(0.25, 0.075), Vector2(0.21, 0.06), Vector2(0.3, 0.7)]
const CELL := 2.0
const DEEP := 0.1   # sitting inside each other: more than 10 cm of overlap

var b
var count := {}   # category -> [men, touching a friend, deep in a friend, touching an enemy]
var worst := {}   # category -> deepest overlap with a friend seen

func _initialize() -> void:
	_run.call_deferred()
	create_timer(900.0).timeout.connect(func():
		print("FAIL: gave up")
		quit(1))

static func kind_of(u) -> int:
	return 1 if u.type == "archers" else (2 if u.is_cav() else 0)

## How far two bodies overlap (0 or less: apart).
static func overlap(a: Array, c: Array) -> float:
	var ba: Vector2 = BODY[a[2]]
	var bc: Vector2 = BODY[c[2]]
	var ha := Vector2(cos(a[3]), sin(a[3])) * ba.y
	var hc := Vector2(cos(c[3]), sin(c[3])) * bc.y
	var pts := Geometry2D.get_closest_points_between_segments(a[1] - ha, a[1] + ha, c[1] - hc, c[1] + hc)
	return ba.x + bc.x - (pts[0] as Vector2).distance_to(pts[1])

func _sample() -> void:
	var grid := {}
	var men := []   # [index, pos, kind, facing, side, category]
	for u in b.units:
		if u.state == "gone":
			continue
		var m: PackedFloat32Array = b.bodies.crowd.bodies(u.id)
		var k := kind_of(u)
		var cat: String = ["foot", "archers", "riders"][k] + " " + u.state
		if u.shield: cat += " shieldwall"
		if u.loose: cat += " loose"
		if u.chasing: cat += " chasing"
		if u.withdrawing: cat += " withdrawing"
		if u.is_cav() and u.col: cat += " stream"
		elif u.is_cav() and b.bodies._shifting(u): cat += " to new places"
		for i in range(0, m.size(), 3):
			var e := [men.size(), Vector2(m[i], m[i + 1]), k, m[i + 2], u.side, cat]
			men.append(e)
			var c := Vector2i(floori(m[i] / CELL), floori(m[i + 1] / CELL))
			if not grid.has(c): grid[c] = []
			grid[c].append(e)
	for e in men:
		var touch := false
		var deep := 0.0
		var foe := false
		var c := Vector2i(floori(e[1].x / CELL), floori(e[1].y / CELL))
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				for f in grid.get(c + Vector2i(dx, dy), []):
					if f[0] == e[0]:
						continue
					var o := overlap(e, f)
					if o < -0.02:
						continue
					if f[4] != e[4]:
						foe = true
					else:
						touch = true
						deep = maxf(deep, o)
		var cat: String = e[5] + (" (at the enemy)" if foe else "")
		if not count.has(cat): count[cat] = [0, 0, 0]
		count[cat][0] += 1
		if touch: count[cat][1] += 1
		if deep > DEEP: count[cat][2] += 1
		worst[cat] = maxf(float(worst.get(cat, 0.0)), deep)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var sd := int(args[0]) if args.size() > 0 else 11
	var mins := float(args[1]) if args.size() > 1 else 30.0
	var every := float(args[2]) if args.size() > 2 else 1.0
	change_scene_to_file("res://scenes/battle.tscn")
	for k in 20:
		await process_frame
	for c in current_scene.get_children():
		if "units" in c: b = c
	seed(sd)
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
	print("touching = a friend's body within 2 cm; inside = more than %d cm into a friend" % int(DEEP * 100))
	var keys := count.keys()
	keys.sort()
	for k in keys:
		var n: Array = count[k]
		print("%-58s men %7d  touching a friend %5.1f%%  inside a friend %5.1f%%  deepest %.2f m" % [k, n[0], 100.0 * n[1] / n[0], 100.0 * n[2] / n[0], worst[k]])
	quit()
