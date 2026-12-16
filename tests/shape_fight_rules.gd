extends SceneTree
## Fighting in a shape (0.6, step 4; Game Design 6a), each set straight into the situation, 1,200 foot:
## 1. Rows per stretch of front: a Wedge's tip struck by a Line fights with the rows of the files struck (deep), not the
##    Wedge's average; a Hollow Square struck on its front side with that side's 4; the Line its own 8.
## 2. Each man's own facing: a Square struck on its left side is struck on its men's fronts (they face out); a Line struck
##    on its left is struck on its men's sides.
## 3. The seam on a shape: a narrow block pushing into the Square's front side shoves back the files it touches, each a
##    rank a rank cleared, the rest holding; pushed past their last man, the Square breaks into two groups standing where
##    they are; a solid Circle is pressed rather than squeezing two men closer than shoulder to shoulder; a U pushed through its bottom breaks in three.
## Run: --headless --path . --script res://tests/shape_fight_rules.gd

const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Rules = preload("res://scripts/rules/rules.gd")
const Unit = preload("res://scripts/battle/unit.gd")
const UnitTypes = preload("res://scripts/battle/unit_types.gd")

const UP := -PI / 2.0
const AT := Vector2(4000, 2600)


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
	b.running_rules = false
	return [field, b]


func _unit(b, side: int, men: int, ranks: int, pos: Vector2, angle: float, wide := 0):
	var u = Unit.new()
	u.setup(b.units.size(), side, "infantry", "infantry %d" % b.units.size(), UnitTypes.TYPES, float(men) / float(UnitTypes.TYPES["infantry"]["men"]))
	u.ranks = ranks
	u.wide = wide
	u.pos = pos
	u.angle = angle
	u.w = u.width()
	u.d = u.depth()
	b.units.append(u)
	return u


## Our shape and an enemy block of `men` (`files` across, 0: `ranks` deep) touching it on the side `side_ang` (from our
## front, turned right), sent at it; stepped till they touch.
func _setup(f: String, men: int, ranks: int, files: int, side_ang: float, gap := 0.3) -> Array:
	var fb = await _battle()
	var b = fb[1]
	var a = _unit(b, 0, 1200, 8, AT, UP)
	if f != "line":
		b.form_now(a, f)
	var e = _unit(b, 1, men, ranks, AT, 0.0, files)
	var dir: Vector2 = Vector2.from_angle(a.angle + side_ang)
	var reach: float = absf(dir.dot(a.facing())) * a.depth() * 0.5 + absf(dir.dot(a.facing().orthogonal())) * a.width() * 0.5
	e.angle = a.angle + side_ang + PI
	e.pos = a.pos + dir * (reach + e.depth() * 0.5 + gap)
	b.bodies.place_all()
	b.command({"kind": "attack", "unit": e.id, "target": a.id, "fast": false})
	var t0: float = b.time
	while not b.in_contact(a) and b.time - t0 < 30.0:
		b._step()
	for k in int(3.0 / Rules.STEP):
		b._step()
	return [fb, b, a, e]


func _free(s: Array) -> void:
	s[1].free()
	s[0][0].free()


## One rank of the shape's files the pusher touches, cut down (put straight into the moment it is).
func _clear_rank(b, a, e) -> void:
	var heads := maxi(roundi(e.w / float(Rules.KINDS["infantry"]["frontage"])), 1)
	e.stance = "push"
	e.force = 1.0
	b._clearing(a, e, float(heads) * 1.5 * b.CLEAR_SHARE)   # (one rank of the files before him, however many of them there are: 1 to 1.5 times his own files)
	e.cleared[a.id] = 0.0


func _edges(a, e) -> Dictionary:
	var by := {"front": 0.0, "side": 0.0, "rear": 0.0}
	for t in a.touches:
		if t["foe"] == e and by.has(t["edge"]):
			by[t["edge"]] += float(t["foe_men"])
	return by


func _run() -> void:
	# 1. rows per stretch of front
	var s: Array = await _setup("wedge", 1200, 8, 0, 0.0)
	var b = s[1]
	var a = s[2]
	var e = s[3]
	var f: Array = b.shape_files_vs(a, e)
	var r: float = b.rows_vs(a, e)
	var fronts := 0
	for x in a.shape_now()["fm"]:
		fronts += int(x)
	print("   wedge: %d files struck, %d men in them; %d front men in all" % [(f[0] as PackedInt32Array).size() if not f.is_empty() else 0, f[1] if not f.is_empty() else 0, fronts])
	_check(r > 8.0 and r > a.men / float(fronts) * 1.5, "a Wedge's tip fights with the rows of the files struck: %.1f (its average %.1f, the Line's 8)" % [r, a.men / float(fronts)])
	_check(absf(b.rows_vs(e, a) - b.eff_rows(e)) < 0.001 and absf(b.eff_rows(e) - 8.0) < 0.2, "the Line against it: its own rows, %.1f" % b.rows_vs(e, a))
	var t_front = null
	for t in e.touches:
		if t["foe"] == a and t["edge"] == "front" and t["foe_edge"] == "front":
			t_front = t
	_check(t_front != null and absf(b.front_factor(e, a, t_front) - r / b.eff_rows(e)) < 0.01, "the Line's men fall by the Wedge's rows over its own: x%.2f" % (b.front_factor(e, a, t_front) if t_front != null else -1.0))
	_free(s)
	s = await _setup("square", 1200, 8, 0, 0.0)
	b = s[1]
	a = s[2]
	e = s[3]
	r = b.rows_vs(a, e)
	_check(r >= 3.5 and r <= 4.5, "a Hollow Square struck on its front side fights with that side's rows: %.1f (4 deep)" % r)
	_free(s)
	# 2. each man's own facing
	s = await _setup("square", 1200, 8, 0, -PI / 2.0)
	b = s[1]
	a = s[2]
	e = s[3]
	var by := _edges(a, e)
	var all: float = by["front"] + by["side"] + by["rear"]
	_check(all > 0.0 and by["front"] / all > 0.9 and absf(a.angle - UP) < 0.001, "a Square struck on its left side is struck on its men's fronts (and doesn't turn): %.0f of %.0f enemy men striking" % [by["front"], all])
	_free(s)
	# 3. the seam on a Square: a block 20 files across pushing into the middle of its front side
	s = await _setup("square", 400, 20, 20, 0.0)
	b = s[1]
	a = s[2]
	e = s[3]
	f = b.shape_files_vs(a, e)
	var heads: PackedInt32Array = f[0] if not f.is_empty() else PackedInt32Array()
	_clear_rank(b, a, e)
	for k in int(3.0 / Rules.STEP):
		b._step()
	var pushed := 0
	var outside := 0
	var sh: Dictionary = a.shape_now()
	for i in a.fpush.size():
		if a.fpush[i] > 0.0:
			pushed += 1
			var w: Vector2 = a.pos + (sh["pos"][i] as Vector2).rotated(a.angle + PI / 2.0)
			if sh["fm"][i] == 1 and absf((w - e.pos).dot(e.facing().orthogonal())) > e.w * 0.5 + 0.01:
				outside += 1
	_check(pushed % 4 == 0 and pushed / 4 >= 18 and pushed / 4 <= 21 and outside == 0, "a rank cleared: the %d files before the pusher (20 across) are shoved back whole, 4 deep, no front man of them beside it (%d men shoved, %d front men outside)" % [pushed / 4, pushed, outside])
	var most: float = b.seam_most(a)
	_check(absf(most - b.rank_step(a)) < 0.05, "shoved one rank: %.2f m" % most)
	for k in 6:
		_clear_rank(b, a, e)
	for k in int(40.0 / Rules.STEP):
		b._step()
	var ours: Array = b.units.filter(func(x): return x.side == 0 and x.state != "gone")
	var total := 0.0
	var free := true
	var small := 99999
	for x in ours:
		total += x.men
		free = free and x.formation == "free"
		small = mini(small, x.count())
	print("   square pushed: %d groups of ours, %s men" % [ours.size(), ", ".join(ours.map(func(x): return str(x.count())))])
	for x in ours:
		var at: PackedFloat32Array = b.bodies.men_now(x)
		var ys := []
		for i in x.count():
			ys.append((Vector2(at[i * 3], at[i * 3 + 1]) - AT).dot(Vector2.from_angle(UP)))
		ys.sort()
		print("   %s: %d men, ahead of the centre from %.1f to %.1f m (middle %.1f); its centre %.1f" % [x.name, x.count(), ys[0], ys[ys.size() - 1], ys[ys.size() / 2], (x.pos - AT).dot(Vector2.from_angle(UP))])
	_check(ours.size() == 2 and free and small >= 50, "pushed past their last man: the Square breaks in two, each standing where it is (%d groups)" % ours.size())
	_free(s)
	# a Circle: its files meet in its middle
	s = await _setup("circle", 400, 20, 20, 0.0)
	b = s[1]
	a = s[2]
	e = s[3]
	for k in 3:
		_clear_rank(b, a, e)
	for k in int(5.0 / Rules.STEP):
		b._step()
	var csh: Dictionary = a.shape_now()
	var cp := PackedVector2Array()
	for i in a.count():
		cp.append((csh["pos"][i] as Vector2) - Vector2(sin(csh["face"][i]), -cos(csh["face"][i])) * (a.fpush[i] if i < a.fpush.size() else 0.0))
	var close := INF
	var worse := 0
	for i in cp.size():
		if i < a.fpush.size() and a.fpush[i] > 0.0:
			for j in cp.size():
				if j != i:
					var d: float = cp[i].distance_to(cp[j])
					var d0: float = (csh["pos"][i] as Vector2).distance_to(csh["pos"][j])
					if d < 0.49 and d < d0 - 0.01:
						worse += 1
					close = minf(close, d)
	_check(close >= 0.49, "a Circle (solid) shoved into its middle: its files go %.1f m in, no man of them closer than shoulder to shoulder to another (%.2f m)" % [b.seam_most(a), close])
	_free(s)
	# a U through its bottom
	s = await _setup("bowl", 400, 20, 20, 0.0, 0.3)
	b = s[1]
	a = s[2]
	e = s[3]
	for k in 10:
		_clear_rank(b, a, e)
	for k in int(40.0 / Rules.STEP):
		b._step()
	ours = b.units.filter(func(x): return x.side == 0 and x.state != "gone")
	print("   U pushed: %d groups of ours, %s men" % [ours.size(), ", ".join(ours.map(func(x): return str(x.count())))])
	_check(ours.size() == 3, "a U pushed through its bottom breaks in three: both arms and the middle (%d groups)" % ours.size())
	_free(s)
	quit()
