extends SceneTree
## The foot shapes (0.6, step 2; Game Design 6a, "How the foot shapes stand"), each set up straight away, 1,200 men:
## 1. Standing: a place for every man, none nearer another than 1.0 m, one grid (every man tied to the rest through the
##    man on his right and the man behind him), and the men on their places.
## 2. Struck in front by an enemy line of 1,200: 15 s of the fight, no enemy man gets past our front rank; then 30 s with
##    5 more of ours falling a second (the struck first); 30 s after those losses stop, our men are back on their places
##    (the man behind stepped up into each fallen man's place) and no enemy man is past our front rank.
## Run: --headless --path . --script res://tests/shape_rules.gd [-- --shape=wedge]

const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Rules = preload("res://scripts/rules/rules.gd")
const Unit = preload("res://scripts/battle/unit.gd")
const UnitTypes = preload("res://scripts/battle/unit_types.gd")
const Shapes = preload("res://scripts/battle/shapes.gd")

const UP := -PI / 2.0
const DOWN := PI / 2.0
const AT := Vector2(4000, 2600)
const SHAPES := ["column", "wedge", "bowl", "square", "circle", "lbend", "echelon"]


func _initialize() -> void:
	_run.call_deferred()
	create_timer(1500.0).timeout.connect(func():
		print("FAIL: gave up")
		quit(1))


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])


func _battle() -> Array:
	var field = BattlefieldScript.new()
	root.add_child(field)
	var b = BattleScript.new()
	b.field = field
	b.messengers = false
	root.add_child(b)
	await process_frame
	b.set_process(false)
	b.start(4242)
	b.units.clear()
	b.ais.clear()
	b.pairs.clear()
	b.victory_rules = false
	b.running_rules = false   # (the shape in the fight, not its running)
	return [field, b]


func _unit(b, side: int, type: String, men: int, ranks: int, pos: Vector2, angle: float):
	var u = Unit.new()
	u.setup(b.units.size(), side, type, "%s %d" % [type, b.units.size()], UnitTypes.TYPES, float(men) / float(UnitTypes.TYPES[type]["men"]))
	u.ranks = ranks
	u.pos = pos
	u.angle = angle
	b.units.append(u)
	return u


## Each place's ties as the crowd draws them (grid_build): the nearest place on his right, the nearest behind him.
func _one_grid(pl: PackedFloat32Array, n: int) -> int:
	var cell := {}
	for i in n:
		var c := Vector2i(floori(pl[i * 3] / 4.5), floori(pl[i * 3 + 1] / 4.5))
		if not cell.has(c):
			cell[c] = []
		cell[c].append(i)
	var nb: Array = []
	nb.resize(n)
	for i in n:
		nb[i] = []
	for i in n:
		var p := Vector2(pl[i * 3], pl[i * 3 + 1])
		var f := Vector2(sin(pl[i * 3 + 2]), -cos(pl[i * 3 + 2]))
		var rt := Vector2(-f.y, f.x)
		var bk := -f
		var c := Vector2i(floori(p.x / 4.5), floori(p.y / 4.5))
		var br := -1
		var bb := -1
		var dr := INF
		var db := INF
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				for j in cell.get(c + Vector2i(dx, dy), []):
					if j == i:
						continue
					var d: Vector2 = Vector2(pl[j * 3], pl[j * 3 + 1]) - p
					if d.length_squared() > 4.5 * 4.5:
						continue
					var ar := d.dot(rt)
					var ab := d.dot(bk)
					if ar > 0.05 and absf(ab) <= ar and d.length_squared() < dr:
						dr = d.length_squared()
						br = j
					if ab > 0.05 and absf(ar) < ab and d.length_squared() < db:
						db = d.length_squared()
						bb = j
		for j in [br, bb]:
			if j >= 0:
				nb[i].append(j)
				nb[j].append(i)
	var seen := {0: true}
	var todo := [0]
	while not todo.is_empty():
		var i: int = todo.pop_back()
		for j in nb[i]:
			if not seen.has(j):
				seen[j] = true
				todo.append(j)
	return seen.size()


func _closest(pl: PackedFloat32Array, n: int) -> float:
	var cell := {}
	for i in n:
		var c := Vector2i(floori(pl[i * 3] / 2.0), floori(pl[i * 3 + 1] / 2.0))
		if not cell.has(c):
			cell[c] = []
		cell[c].append(i)
	var best := INF
	for i in n:
		var p := Vector2(pl[i * 3], pl[i * 3 + 1])
		var c := Vector2i(floori(p.x / 2.0), floori(p.y / 2.0))
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				for j in cell.get(c + Vector2i(dx, dy), []):
					if j > i:
						best = minf(best, p.distance_to(Vector2(pl[j * 3], pl[j * 3 + 1])))
	return best


## How far our men stand from their places: [the 95th in a hundred, the farthest].
func _off(b, a) -> Vector2:
	var mm: PackedFloat32Array = b.bodies.men_now(a)
	var pl: PackedFloat32Array = b.bodies.local_places(a, a.count(), false)
	var d: Array = []
	for i in a.count():
		var at: Vector2 = a.pos + Vector2(pl[i * 3], pl[i * 3 + 1]).rotated(a.angle + PI / 2.0)
		d.append((Vector2(mm[i * 3], mm[i * 3 + 1]) - at).length())
	d.sort()
	return Vector2(d[int(d.size() * 0.95)], d.back())


## Enemy men in among ours: standing on a place of ours inside our ranks (within 0.5 m).
func _among(b, a, x) -> int:
	b.bodies.men_now(a)
	var pl: PackedFloat32Array = b.bodies.local_places(a, a.count(), false)
	var inner := _inner(b, a)
	var ours := PackedFloat32Array()
	for i in a.count():
		if inner[i]:
			var at: Vector2 = a.pos + Vector2(pl[i * 3], pl[i * 3 + 1]).rotated(a.angle + PI / 2.0)
			ours.append_array([at.x, at.y, 0.0])
	var cell := {}
	for i in ours.size() / 3:
		var c := Vector2i(floori(ours[i * 3] / 2.5), floori(ours[i * 3 + 1] / 2.5))
		if not cell.has(c):
			cell[c] = []
		cell[c].append(Vector2(ours[i * 3], ours[i * 3 + 1]))
	var theirs: PackedFloat32Array = b.bodies.men_now(x)
	var n := 0
	for i in theirs.size() / 3:
		var p := Vector2(theirs[i * 3], theirs[i * 3 + 1])
		var c := Vector2i(floori(p.x / 2.5), floori(p.y / 2.5))
		var hit := false
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				for q in cell.get(c + Vector2i(dx, dy), []):
					if (q - p).length() < 0.5:
						hit = true
		if hit:
			n += 1
	return n


func _run() -> void:
	var only := ""
	for s in OS.get_cmdline_user_args():
		if s.begins_with("--shape="):
			only = s.substr(8)
	for f in SHAPES:
		if only != "" and f != only:
			continue
		var fb = await _battle()
		var b = fb[1]
		var a = _unit(b, 0, "infantry", 1200, 8, AT, UP)
		b.form_now(a, f)
		b.bodies.place_all()
		for k in int(10.0 / Rules.STEP):
			b._step()
		var pl: PackedFloat32Array = b.bodies.local_places(a, a.count(), false)
		var near := _closest(pl, a.count())
		var tied := _one_grid(pl, a.count())
		var off := _off(b, a)
		print("%s: %d men, %.0f x %.0f m" % [f, a.count(), a.width(), a.depth()])
		_check(pl.size() == a.count() * 3 and near >= 0.99, "%s standing: a place for every man, the nearest two %.2f m apart (never under 1.0 m)" % [f, near])
		_check(tied == a.count(), "%s standing: one grid, %d of %d men tied together" % [f, tied, a.count()])
		_check(off.y < 0.5, "%s standing: every man on his place (the farthest %.2f m off)" % [f, off.y])
		# struck in front
		var e = _unit(b, 1, "infantry", 1200, 8, Vector2.ZERO, DOWN)
		e.pos = a.pos + Vector2.from_angle(a.angle) * (a.depth() / 2.0 + e.depth() / 2.0 + 0.5)
		e.angle = a.angle + PI
		b.command({"kind": "attack", "unit": e.id, "target": a.id, "fast": false})
		b.bodies.place_all()
		var worst_in := 0
		var worst95 := 0.0
		var worst := 0.0
		var had: float = a.men
		var met := false
		var plain_in := 0
		var end_in := 0
		for q in 5:
			for k in int(15.0 / Rules.STEP):
				b._step()
				if (q == 1 or q == 2) and k % int(1.0 / Rules.STEP) == 0:
					b._lose(a, 5.0, 1.0)   # (and 5 a second more, as from arrows: the struck first, for the man behind to step up)
			met = met or not a.engaged.is_empty()
			var got := _among(b, a, e)
			var o := _off(b, a)
			worst_in = maxi(worst_in, got)
			if q == 0:
				plain_in = got
			if q == 4:
				end_in = got
			if q == 1 or q == 2:
				worst95 = maxf(worst95, o.x)
				worst = maxf(worst, o.y)
			print("   %4.0f s: ours %4.0f men, enemy men among ours %d, ours off their places: 95 in 100 within %.2f m, farthest %.2f m" % [b.time, a.men, got, o.x, o.y])
		_check(plain_in == 0, "%s struck: in the fight no enemy man gets past our front rank (%d)" % [f, plain_in])
		_check(end_in == 0, "%s struck: after the heavy losses none is past it either (%d; at most %d for a moment while they fell, stepping into a fallen front man's place before the man behind him got there)" % [f, end_in, worst_in])
		var last := _off(b, a)
		print("   while falling: 95 in 100 within %.2f m, the farthest %.2f m" % [worst95, worst])
		_check(last.x < 1.0 and last.y < 4.0, "%s struck: 30 s after the heavy losses stop, our men are back on their places (95 in 100 within %.2f m, the farthest %.2f m; the front rank stands up to the enemy)" % [f, last.x, last.y])
		_check(met and a.men < had - 140.0, "%s struck: a fight, and %.0f of ours fell" % [f, had - a.men])
		b.free()
		fb[0].free()
	quit()


## Per place of ours: true if it is inside our ranks: a place of ours just ahead of it, behind it, on its left and on its
## right (so not on our front, our back or a flank, the step of an echelon included).
func _inner(b, a) -> PackedByteArray:
	var n: int = a.count()
	var pl: PackedFloat32Array = b.bodies.local_places(a, n, false)
	var cell := {}
	for i in n:
		var c := Vector2i(floori(pl[i * 3] / 2.0), floori(pl[i * 3 + 1] / 2.0))
		if not cell.has(c):
			cell[c] = []
		cell[c].append(i)
	var out := PackedByteArray()
	out.resize(n)
	for i in n:
		var p := Vector2(pl[i * 3], pl[i * 3 + 1])
		var f := Vector2(sin(pl[i * 3 + 2]), -cos(pl[i * 3 + 2]))
		var dirs := [f, -f, Vector2(-f.y, f.x), Vector2(f.y, -f.x)]
		var got := 0
		var c := Vector2i(floori(p.x / 2.0), floori(p.y / 2.0))
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				for j in cell.get(c + Vector2i(dx, dy), []):
					var d: Vector2 = Vector2(pl[j * 3], pl[j * 3 + 1]) - p
					for k in 4:
						var al: float = d.dot(dirs[k])
						if al > 0.5 and al < 1.9 and absf(d.cross(dirs[k])) < 0.8:
							got |= 1 << k
		out[i] = 1 if got == 15 else 0
	return out
