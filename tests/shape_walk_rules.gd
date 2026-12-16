extends SceneTree
## Apply to Whole Group (0.6, step 3; Game Design 6a), each set up straight away, 1,200 foot, the order given at once:
## 1. From a Line 8 deep into each shape: Manoeuvres greyed on the way; the men walk side by side (each near his sliding
##    place, no two places meeting on the way); formed in about the time of the longest walk, every
##    man on his place after.
## 2. Back again: a Square into a Line, a Wedge into a Circle, a depth asked of a Square (a Line that deep).
## 3. Struck on the way: an enemy line touches them; they stand where they are (each place under its man), nobody walks
##    on across the enemy, Manoeuvres stay greyed.
## 4. Arrows on the way don't stop it: men falling, they still get there.
## 5. Falling back on the way cancels it: the shape they had before. Shield selections are cleared by the order.
## Run: --headless --path . --script res://tests/shape_walk_rules.gd [-- --shape=square, or --shape=rest for 2 to 5]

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
const Manoeuvres = preload("res://scripts/battle/manoeuvres.gd")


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


var _seq := 100000


func _order(b, a, f: String, ranks := -1) -> void:
	_seq += 1
	if ranks > 0:
		b._apply_order(a, {"kind": "arrange", "unit": a.id, "ranks": ranks, "seq": _seq})
	else:
		b._apply_order(a, {"kind": "shape", "unit": a.id, "formation": f, "seq": _seq})


## Our men against their places as they are this moment (sliding, on the way): [95th in a hundred, the farthest].
func _off_now(b, a) -> Vector2:
	var mm: PackedFloat32Array = b.bodies.men_now(a)
	var pl: PackedFloat32Array = b.bodies.local_places(a, a.count(), b.shape_walking(a))
	var d: Array = []
	for i in a.count():
		var at: Vector2 = a.pos + Vector2(pl[i * 3], pl[i * 3 + 1]).rotated(a.angle + PI / 2.0)
		d.append((Vector2(mm[i * 3], mm[i * 3 + 1]) - at).length())
	d.sort()
	return Vector2(d[int(d.size() * 0.95)], d.back())


## The nearest two of the places as they slide (from where each man stood to his new place, all together), at any moment of
## the way: two men's places that meet would have them walk into each other.
func _closest_on_way(starts: PackedVector2Array, ends: PackedFloat32Array) -> float:
	var n := starts.size()
	var best := INF
	for s in 21:
		var t := s / 20.0
		var pl := PackedFloat32Array()
		pl.resize(n * 3)
		for i in n:
			var p := starts[i].lerp(Vector2(ends[i * 3], ends[i * 3 + 1]), t)
			pl[i * 3] = p.x
			pl[i * 3 + 1] = p.y
		best = minf(best, _closest(pl, n))
	return best


## Walk till formed (Manoeuvres' shape_of gives f) or `cap` s: [seconds taken, worst 95th off the sliding places,
## worst farthest, greyed all the way].
func _walk(b, a, f: String, cap: float, lose := false) -> Array:
	var t0: float = b.time
	var w95 := 0.0
	var wmax := 0.0
	var greyed := true
	var k := 0
	while Manoeuvres.shape_of(a) != f and b.time - t0 < cap:
		b._step()
		k += 1
		if lose and k % int(1.0 / Rules.STEP) == 0 and b.time - t0 < 20.0:
			b._lose(a, 5.0, 1.0)
		if k % int(1.0 / Rules.STEP) == 0:
			var o := _off_now(b, a)
			w95 = maxf(w95, o.x)
			wmax = maxf(wmax, o.y)
			greyed = greyed and (Manoeuvres.why_locked(a, "backstep") != "" or Manoeuvres.shape_of(a) == f)
	return [b.time - t0, w95, wmax, greyed]


func _settle(b, s: float) -> void:
	for k in int(s / Rules.STEP):
		b._step()


func _run() -> void:
	var only := ""
	for s in OS.get_cmdline_user_args():
		if s.begins_with("--shape="):
			only = s.substr(8)
	# 1. from a Line into each shape
	for f in SHAPES:
		if only != "" and f != only:
			continue
		var fb = await _battle()
		var b = fb[1]
		var a = _unit(b, 0, "infantry", 1200, 8, AT, UP)
		b.bodies.place_all()
		_settle(b, 2.0)
		a.sels = [{"id": 1}]
		_order(b, a, f)
		var len: float = a.reform_len
		var ends: PackedFloat32Array = b.bodies.local_places(a, a.count(), false)
		var near := _closest_on_way(a.form_start, ends)
		_check(a.sels.is_empty(), "%s: the order clears the shield selections" % f)
		_check(a.formation == f and b.shape_walking(a), "%s: they walk into it (%.0f s for the longest way)" % [f, len])
		_check(near >= 0.7, "%s: nobody's way runs into another's: the nearest two places on the way %.2f m apart (they start 1.0 m)" % [f, near])
		var w := _walk(b, a, f, len + 60.0)
		print("   %s: formed in %.0f s; on the way 95 in 100 within %.2f m of their sliding places, the farthest %.2f m" % [f, w[0], w[1], w[2]])
		_check(w[3], "%s: Manoeuvres greyed all the way" % f)
		_check(Manoeuvres.shape_of(a) == f and w[0] <= len + 1.0, "%s: formed in the time of the longest walk (%.0f s of %.0f s)" % [f, w[0], len])
		_check(w[1] < 1.5, "%s: on the way, the men keep up with their places, side by side (95 in 100 within %.2f m)" % [f, w[1]])
		_settle(b, 10.0)
		var o := _off(b, a)
		_check(o.x < 0.5 and o.y < 1.0, "%s: 10 s after, every man on his place (95 in 100 within %.2f m, the farthest %.2f m)" % [f, o.x, o.y])
		b.free()
		fb[0].free()
	if only != "" and only != "rest":
		quit()
		return
	# 2. back again, and from one shape to another
	for pair in [["square", "line", -1], ["wedge", "circle", -1], ["square", "", 6]]:
		var fb = await _battle()
		var b = fb[1]
		var a = _unit(b, 0, "infantry", 1200, 8, AT, UP)
		b.form_now(a, pair[0])
		b.bodies.place_all()
		_settle(b, 2.0)
		var to: String = pair[1] if pair[1] != "" else "line"
		_order(b, a, to, pair[2])
		var len: float = a.reform_len
		var w := _walk(b, a, to, len + 60.0)
		_settle(b, 10.0)
		var o := _off(b, a)
		var what := "%s into a %s%s" % [pair[0], to, " %d deep" % pair[2] if pair[2] > 0 else ""]
		_check(Manoeuvres.shape_of(a) == to and (pair[2] <= 0 or a.ranks == pair[2]) and w[0] <= len + 1.0, "%s: formed in %.0f s (longest walk %.0f s)" % [what, w[0], len])
		_check(o.x < 0.5 and o.y < 1.0, "%s: every man on his place after (95 in 100 within %.2f m, the farthest %.2f m)" % [what, o.x, o.y])
		b.free()
		fb[0].free()
	# 3. struck on the way
	if true:
		var fb = await _battle()
		var b = fb[1]
		var a = _unit(b, 0, "infantry", 1200, 8, AT, UP)
		var e = _unit(b, 1, "infantry", 1200, 8, AT + Vector2(0, -70), DOWN)
		b.bodies.place_all()
		_settle(b, 1.0)
		_order(b, a, "square")
		_check(a.formation == "square" and b.shape_walking(a), "struck on the way: they set off into a Square, the enemy 70 m off")
		b.command({"kind": "attack", "unit": e.id, "target": a.id, "fast": false})
		var t0: float = b.time
		while a.formation == "square" and b.time - t0 < 120.0:
			b._step()
		var froze: bool = a.formation == "free"
		var touch_d := INF
		var mm: PackedFloat32Array = b.bodies.men_now(a)
		var em: PackedFloat32Array = b.bodies.men_now(e)
		for i in mm.size() / 3:
			for j in range(0, em.size() / 3, 3):
				touch_d = minf(touch_d, Vector2(mm[i * 3] - em[j * 3], mm[i * 3 + 1] - em[j * 3 + 1]).length())
		_check(touch_d < 1.5, "struck on the way: stopped only when the men touch, not before (the nearest enemy man %.2f m from ours)" % touch_d)
		var off0 := _off(b, a)
		_check(froze and b.time - t0 < 100.0, "struck on the way: they stop where they are when the enemy touches (%.0f s in)" % (b.time - t0))
		_check(off0.y < 0.5, "struck on the way: a place under each man (the farthest %.2f m from his)" % off0.y)
		var was: PackedFloat32Array = b.bodies.men_now(a).duplicate()
		var n0: int = a.count()
		_settle(b, 10.0)
		var now: PackedFloat32Array = b.bodies.men_now(a)
		var far := 0
		if a.count() == n0:
			for i in n0:
				if Vector2(now[i * 3] - was[i * 3], now[i * 3 + 1] - was[i * 3 + 1]).length() > 3.0:
					far += 1
		var o := _off(b, a)
		_check(a.formation == "free" and Manoeuvres.why_locked(a, "backstep") != "", "struck on the way: Manoeuvres stay greyed")
		_check(far <= 20 and o.x < 1.0, "struck on the way: nobody walks on to the unfinished shape (%d of %d moved over 3 m in 10 s; 95 in 100 within %.2f m of their places)" % [far, n0, o.x])
		b.free()
		fb[0].free()
	# 4. arrows on the way
	if true:
		var fb = await _battle()
		var b = fb[1]
		var a = _unit(b, 0, "infantry", 1200, 8, AT, UP)
		b.bodies.place_all()
		_settle(b, 1.0)
		_order(b, a, "circle")
		var len: float = a.reform_len
		var had: float = a.men
		var w := _walk(b, a, "circle", len + 60.0, true)
		_settle(b, 10.0)
		var o := _off(b, a)
		_check(Manoeuvres.shape_of(a) == "circle" and had - a.men > 90.0 and w[0] <= len + 1.0, "arrows on the way: %.0f fell and they still formed the Circle in %.0f s (longest walk %.0f s)" % [had - a.men, w[0], len])
		_check(o.x < 0.5 and o.y < 1.0, "arrows on the way: every man on his place after (95 in 100 within %.2f m, the farthest %.2f m)" % [o.x, o.y])
		b.free()
		fb[0].free()
	# 5. falling back on the way
	if true:
		var fb = await _battle()
		var b = fb[1]
		var a = _unit(b, 0, "infantry", 1200, 8, AT, UP)
		b.form_now(a, "wedge")
		b.bodies.place_all()
		_settle(b, 1.0)
		_order(b, a, "square")
		_settle(b, 5.0)
		b._start_rout(a, "test")
		_check(a.formation == "wedge" and not b.shape_walking(a), "falling back on the way: the Square is given up, they are a Wedge again (%s)" % a.formation)
		b.free()
		fb[0].free()
	quit()
