extends SceneTree
## What archers can and can't do (Game Design 9.1, 9.2 as decided 13 Dec 2026):
## 1. Foot under arrows raise their shields and march on; the arrows hit at the chance worked out
##    by hand from your figures; the group beside, not shot at, is untouched; an order to the
##    group shot at is carried out; "stop firing" stops at once; shields down 10 s after.
## 2. Riders: twice the mark; their shields count from the front, not from behind; they raise none.
## 3. Each arrow's chance, by hand: range, the archers' rows, shields by side, shield wall,
##    fighting, fleeing, archers (no shields), riders, the target's depth.
## 4. (Shooting at a clicked group is gone: archers shoot only into a box, 13 Dec 2026.)
## 5. The fire box: friend and foe in it hit alike, shared by the men inside; only the share of a
##    group inside is hit; an empty box uses arrows; a group stepping in gets the forecast at once;
##    its limits (width, area, 10 x 10, 300 m from the front row).
## 6. The arrows: a minute used each minute shooting, 0.40 back each minute resting, however often
##    they start and stop; not back while fighting or fleeing; back while falling back; deaths
##    don't add any; the danger bar counts only what is left; emptied, the box goes, fire orders
##    are refused and greyed for 2:30, then they shoot again; empty, they fall as fast as ever.
## 7. Box ends: a move, stop firing, falling back, a split (each part keeps the arrows), archers
##    touched stop shooting.
## 8. The arrows bar's words (your four examples).
## 9. Archers shooting into a box don't shoot at a group outside it that comes at them.
## 10. Archers never close with the enemy.
## Every group's formation is written out and checked in the pictures that move (1, 2, 5).
## Run: --headless --path . --script res://tests/archer_rules.gd
const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Unit = preload("res://scripts/battle/unit.gd")
const UnitTypes = preload("res://scripts/battle/unit_types.gd")
const Rules = preload("res://scripts/rules/rules.gd")
const Ride = preload("res://scripts/battle/ride.gd")
const ArrowsBar = preload("res://scripts/ui/arrows_bar.gd")
const OrderPopup = preload("res://scripts/battle/order_popup.gd")

const UP := -PI / 2.0
const DOWN := PI / 2.0
const AT := Vector2(4000, 2600)

var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, text: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", text])
	if not ok:
		fails += 1


func _near(a: float, b: float, rel := 1e-6) -> bool:
	return absf(a - b) <= rel * maxf(absf(b), 1e-9)


## An empty field: no armies, no AI, no messengers.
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
	return [field, b]


func _done(fb: Array) -> void:
	fb[1].free()
	fb[0].free()


func _unit(b, side: int, type: String, men: int, ranks: int, pos: Vector2, angle: float):
	var u = Unit.new()
	u.setup(b.units.size(), side, type, "%s %d" % [type, b.units.size()], UnitTypes.TYPES, float(men) / float(UnitTypes.TYPES[type]["men"]))
	u.ranks = ranks
	u.pos = pos
	u.angle = angle
	b.units.append(u)
	return u


## Puts other's front 0.05 m from a's front, facing it, in a fight already under way (3.4c).
func _facing(b, a, other) -> void:
	other.pos = a.pos + Vector2.from_angle(a.angle) * (a.depth() / 2.0 + other.depth() / 2.0 + 0.05)
	other.angle = a.angle + PI
	b.begin_fight(a, other)


func _run_for(b, seconds: float) -> void:
	var end: float = b.time + seconds
	while b.time < end - 0.0001:
		b._step()


func _touch(u, foe) -> Dictionary:
	for t in u.touches:
		if t["foe"] == foe:
			return t
	return {}


const SETTLE := 3.0


## Steps until every order sent to u has reached it.
func _arrive(b, u) -> void:
	var t0: float = b.time
	while (not u.pending.is_empty() or not u.msg_queue.is_empty()) and b.time - t0 < 60.0:
		b._step()


func _march(b, u, to: Vector2) -> void:
	b.command({"kind": "move", "unit": u.id, "pos": to, "angle": u.angle, "fast": false})


func _box(b, u, pos: Vector2, w: float, d: float) -> void:
	b.command({"kind": "fire_box", "unit": u.id, "pos": pos, "angle": u.angle, "w": w, "d": d})
	_arrive(b, u)


## A box dragged over t as a player would, from corner to corner of its block, `more` metres
## longer toward the archers (for a group marching at them), kept to the rules by fit_box.
func _box_on(b, u, t, more := 0.0, arrive := true) -> Dictionary:
	var f: Vector2 = Vector2.from_angle(u.angle)
	var s := Vector2(-f.y, f.x)
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for c in b.box_corners({"pos": t.pos, "angle": t.angle, "w": t.width(), "d": t.depth()}):
		var l := Vector2((c - t.pos).dot(s), (c - t.pos).dot(f))
		lo = Vector2(minf(lo.x, l.x), minf(lo.y, l.y))
		hi = Vector2(maxf(hi.x, l.x), maxf(hi.y, l.y))
	lo.y -= more
	var box: Dictionary = b.fit_box(u, t.pos + s * (lo.x - 2.0) + f * (lo.y - 2.0), t.pos + s * (hi.x + 2.0) + f * (hi.y + 2.0))
	b.command({"kind": "fire_box", "unit": u.id, "pos": box["pos"], "angle": box["angle"], "w": box["w"], "d": box["d"]})
	if arrive:
		_arrive(b, u)
	return box


## The chance one of u's arrows into its box puts a man of t out, worked out by hand (9.2): the
## arrow's chance at the box's middle, thinned by the box's size, shared by t's men inside.
func _box_c(b, u, t, shielded: bool) -> float:
	var box: Dictionary = u.fire_box
	var dense := minf(1.0, u.men * 6.0 / (float(box["w"]) * float(box["d"])))
	var all_in := 0.0
	for g in b.units:
		if g.state != "gone":
			all_in += _inside(b, g, box).x
	var mine := _inside(b, t, box)
	return _want(u, t, u.pos.distance_to(box["pos"]), shielded) * dense * mine.x / maxf(mine.y, all_in)


func _said(b, side: int, text: String) -> bool:
	for ev in b.events_for[side]:
		if text in str(ev):
			return true
	return false


## How far each man of u stands from his place in its grid: [the mean, the most] (metres).
func _off(b, u) -> Vector2:
	var at: PackedFloat32Array = b.bodies.crowd.bodies(u.id)
	var pl := Ride.line_men(u.type, u.count(), u.shape(), u.pos, u.angle)
	var n: int = mini(at.size() / 3, pl.size())
	var s := 0.0
	var most := 0.0
	for i in n:
		var d := Vector2(at[i * 3], at[i * 3 + 1]).distance_to(Vector2(pl[i].x, pl[i].y))
		s += d
		most = maxf(most, d)
	return Vector2(s / maxi(n, 1), most)


## Every group's formation, written out, and checked: each man near his place in his grid.
func _formations(b, label: String, mean_max: float, most_max: float) -> void:
	for u in b.units:
		if u.state == "gone":
			continue
		var o := _off(b, u)
		print("    %s: %d men, %d deep, at (%.1f, %.1f), %s; off its places %.2f m on average, %.2f m at most" % [u.name, u.count(), Rules.ranks_of(u.count(), u.shape()), u.pos.x, u.pos.y, u.state, o.x, o.y])
		_check(o.x <= mean_max and o.y <= most_max, "%s: %s keeps its grid (%.2f / %.2f m)" % [label, u.name, o.x, o.y])


## Your figures, worked out here by hand (9.2): the chance one of arch's arrows puts a man of t
## out, d metres off, its shields (if `shielded`) facing the arrows.
func _want(arch, t, d: float, shielded: bool) -> float:
	var n: int = arch.count()
	var files: int = Rules.files_of(n, arch.shape())
	var straight := 0.0
	if d <= 133.0:
		straight = minf(3.0 * files, n) / n   # rows 1-3 shoot straight; row 4 on lob
	var kn := (0.1 if t.shield else 0.25) if shielded else 1.0
	var kf := 0.1 if shielded else 1.0
	var c := straight * 0.005 * kn + (1.0 - straight) * 0.0025 * kf
	if t.is_cav():
		c *= 2.0
	return c * minf(2.0, 0.6 + 0.1 * t.ranks)


## Men of g inside the box, counted here from the men themselves: [inside, all].
func _inside(b, g, box: Dictionary) -> Vector2:
	var at: PackedFloat32Array = b.bodies.crowd.bodies(g.id)
	var n := at.size() / 3
	var k := 0
	for i in n:
		var l: Vector2 = (Vector2(at[i * 3], at[i * 3 + 1]) - box["pos"]).rotated(-float(box["angle"]))
		if absf(l.x) <= float(box["d"]) * 0.5 and absf(l.y) <= float(box["w"]) * 0.5:
			k += 1
	return Vector2(k, n)


func _run() -> void:
	# 1. two foot groups march north on the enemy archers; the archers shoot at the left one
	var fb = await _battle()
	var b = fb[1]
	var arch = _unit(b, 1, "archers", 400, 4, AT + Vector2(0, -250), DOWN)
	var left = _unit(b, 0, "infantry", 1000, 8, AT, UP)
	var right = _unit(b, 0, "infantry", 1000, 8, AT + Vector2(600, 0), UP)
	var dest := AT + Vector2(0, -30)
	_box_on(b, arch, left, 30.0)   # (the ground it is to march over)
	_march(b, left, dest)
	_march(b, right, AT + Vector2(600, -30))
	var cover_moving := 0.0
	var first_cover := -1.0
	while b.time < 400.0 and left.pos.distance_to(dest) > 0.5:
		b._step()
		if left.cover:
			if first_cover < 0.0:
				first_cover = b.time
			if left.speed_now > 0.5:
				cover_moving += Rules.STEP
	_check(first_cover > 0.0 and cover_moving > 15.0 and left.pos.distance_to(dest) <= 0.5, "your correction: under arrows they raise their shields and march on (shields up at %.0f s, %.0f s of marching under them, reached their place)" % [first_cover, cover_moving])
	_check(right.men == 1000.0 and not right.cover, "the group beside it, outside the box, is untouched (%.0f men, shields %s)" % [right.men, right.cover])
	_formations(b, "marching under arrows", 0.25, 1.2)
	_run_for(b, 5.0)
	var d: float = arch.pos.distance_to(arch.fire_box["pos"])
	var c_want := _want(arch, left, d, true)
	_check(_near(b.arrow_chance(arch, left, d), c_want, 1e-9), "%.0f m to the box, shields to the front, 4-deep archers, 8-deep target (x1.4): %.5f%% an arrow (by hand %.5f%%)" % [d, 100.0 * b.arrow_chance(arch, left, d), 100.0 * c_want])
	var m0: float = left.men
	var want := 0.0
	for i in int(20.0 / Rules.STEP):
		want += arch.men * 6.0 / 60.0 * Rules.STEP * _box_c(b, arch, left, true)
		b._step()
	_check(_near(m0 - left.men, want, 1e-3), "20 s of it: %.3f men put out (by hand %.3f: the box %.0f x %.0f m, %.0f of its men in it)" % [m0 - left.men, want, arch.fire_box["w"], arch.fire_box["d"], _inside(b, left, arch.fire_box).x])
	_check(_near(left.arrow_exp, arch.men * 6.0 * _box_c(b, arch, left, true) * minf(15.0, arch.ammo + Rules.STEP / 60.0), 1e-3), "its danger bar counts the arrows still to come: %.1f men over the 15 minutes" % left.arrow_exp)
	_march(b, left, AT + Vector2(0, -10))
	_arrive(b, left)
	var p1: Vector2 = left.pos
	_run_for(b, 10.0)
	_check(left.pos.distance_to(p1) > 5.0 and left.cover, "an order to the group shot at is carried out under the arrows (%.0f m in 10 s, shields up)" % left.pos.distance_to(p1))
	b.command({"kind": "stop_fire", "unit": arch.id})
	_arrive(b, arch)
	var a_left: float = arch.ammo
	b._step()
	_check(not arch.shooting and _near(arch.ammo, a_left + 0.4 * Rules.STEP / 60.0, 1e-9), "told to stop, they stop at once and start getting arrows back (%s left)" % Rules.mm_ss(arch.ammo))
	_run_for(b, Rules.COVER_QUIET - 1.0 - Rules.STEP)
	var still_up: bool = left.cover
	_run_for(b, 2.0)
	_check(still_up and not left.cover, "shields still up %.0f s after the last arrow, down by %.0f s" % [Rules.COVER_QUIET - 1.0, Rules.COVER_QUIET + 1.0])
	_done(fb)

	# 2. riders: twice the mark; shields count from the front, not from behind
	fb = await _battle()
	b = fb[1]
	arch = _unit(b, 1, "archers", 400, 4, AT + Vector2(0, -250), DOWN)
	var rid = _unit(b, 0, "light_cav", 800, 4, AT, UP)   # (800: 300 riders fall back, their bar counting 15 minutes of arrows)
	rid.state = "idle"
	_box_on(b, arch, rid, 110.0)   # (over them and the ground they will ride over)
	d = b._dist_to_block(arch.pos, rid)
	var front_c: float = b.arrow_chance(arch, rid, d)
	_check(_near(front_c, _want(arch, rid, d, true), 1e-9) and _near(front_c, 0.0025 * 0.1 * 2.0 * 1.0, 1e-9), "riders facing the archers %.0f m off: lobbed x0.10 shields, x2 horse, x1.0 for 4 deep = %.4f%% (your x0.20)" % [d, 100.0 * front_c])
	rid.angle = DOWN
	var back_c: float = b.arrow_chance(arch, rid, d)
	_check(_near(back_c, 0.0025 * 2.0 * 1.0, 1e-9), "turned away, shot in the back: x2 in full = %.4f%%" % (100.0 * back_c))
	rid.angle = UP
	_march(b, rid, AT + Vector2(0, -150))
	var cov := false
	var hit := false
	while b.time < 120.0 and rid.pos.distance_to(AT + Vector2(0, -150)) > 2.0:
		b._step()
		cov = cov or rid.cover
		hit = hit or rid.men < 800.0
	_check(hit and not cov and rid.pos.distance_to(AT + Vector2(0, -150)) <= 2.0, "riders raise no shields and ride on under the arrows")
	_formations(b, "riders under arrows", 1.5, 4.0)
	_done(fb)

	# 3. each arrow's chance, by hand
	fb = await _battle()
	b = fb[1]
	var tgt = _unit(b, 0, "infantry", 1000, 8, AT, UP)   # facing north: its right is east
	arch = _unit(b, 1, "archers", 400, 4, AT + Vector2(0, -150), DOWN)
	var cases := [["in front", Vector2(0, -1), true], ["on its left", Vector2(-1, 0), true], ["on its right", Vector2(1, 0), false], ["behind", Vector2(0, 1), false]]
	for cs in cases:
		for r in [100.0, 200.0]:
			arch.pos = AT + (cs[1] as Vector2) * (r + 10.0)
			d = b._dist_to_block(arch.pos, tgt)
			var got: float = b.arrow_chance(arch, tgt, d)
			var w: float = _want(arch, tgt, d, cs[2])
			_check(_near(got, w, 1e-9), "archers %s at %.0f m: %.5f%% (by hand %.5f%%, shields %s)" % [cs[0], d, 100.0 * got, 100.0 * w, "count" if cs[2] else "don't count"])
	arch.pos = AT + Vector2(0, -110)
	d = b._dist_to_block(arch.pos, tgt)
	tgt.shield = true
	_check(_near(b.arrow_chance(arch, tgt, d), (0.75 * 0.005 * 0.1 + 0.25 * 0.0025 * 0.1) * 1.4, 1e-9), "shield wall: x0.1 straight or lobbed, from the front")
	tgt.shield = false
	tgt.fleeing = true
	_check(_near(b.arrow_chance(arch, tgt, d), (0.75 * 0.005 + 0.25 * 0.0025) * 1.4, 1e-9), "fleeing: shields count for nothing")
	tgt.fleeing = false
	var a8 = _unit(b, 1, "archers", 400, 8, AT + Vector2(0, -110), DOWN)
	_check(_near(b.arrow_chance(a8, tgt, d), (0.375 * 0.005 * 0.25 + 0.625 * 0.0025 * 0.1) * 1.4, 1e-9), "8-deep archers within 133 m: 3 rows of 8 shoot straight, 5 lob (%.5f%%)" % (100.0 * b.arrow_chance(a8, tgt, d)))
	var at2 = _unit(b, 0, "archers", 400, 4, AT + Vector2(0, 50), UP)
	d = b._dist_to_block(a8.pos, at2)
	_check(_near(b.arrow_chance(a8, at2, d), _want(a8, at2, d, false), 1e-9), "archers shot at have no shields: x1 from the front too")
	var t4 = _unit(b, 0, "infantry", 400, 4, AT + Vector2(300, 0), UP)
	var t12 = _unit(b, 0, "infantry", 1200, 12, AT + Vector2(600, 0), UP)
	var t20 = _unit(b, 0, "infantry", 2000, 20, AT + Vector2(900, 0), UP)
	_check(_near(Rules.depth_arrows(t4.ranks), 1.0, 1e-9) and _near(Rules.depth_arrows(8), 1.4, 1e-9) and _near(Rules.depth_arrows(t12.ranks), 1.8, 1e-9) and _near(Rules.depth_arrows(t20.ranks), 2.0, 1e-9), "target depth: 4 deep x1.0, 8 x1.4, 12 x1.8, 20 capped at x2.0")
	_done(fb)

	# 3b. a group fighting: shields count for nothing
	fb = await _battle()
	b = fb[1]
	var a = _unit(b, 0, "infantry", 1000, 8, AT, UP)
	var e = _unit(b, 1, "infantry", 1000, 8, Vector2.ZERO, DOWN)
	_facing(b, a, e)
	b.running_rules = false
	_run_for(b, SETTLE)
	arch = _unit(b, 1, "archers", 400, 4, AT + Vector2(0, 150), UP)   # (behind a: would hit it in the back anyway; put it in front)
	arch.pos = e.pos + Vector2(0, -150)
	arch.angle = DOWN
	d = b._dist_to_block(arch.pos, a)
	_check(not a.touches.is_empty() and _near(b.arrow_chance(arch, a, d), _want(arch, a, d, false), 1e-9), "a group fighting hand to hand: its shields are busy, x1")
	_done(fb)

	# 5. the fire box
	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "infantry", 600, 6, AT, UP)
	e = _unit(b, 1, "infantry", 600, 6, Vector2.ZERO, DOWN)
	_facing(b, a, e)
	b.running_rules = false
	arch = _unit(b, 0, "archers", 300, 4, AT + Vector2(0, 160), UP)   # a's own archers, behind it
	arch.pos = AT + Vector2(0, 200)
	_run_for(b, SETTLE)
	var mid: Vector2 = (a.pos + e.pos) * 0.5
	_box(b, arch, mid, 60.0, 20.0)
	var box: Dictionary = arch.fire_box
	_check(not box.is_empty() and _said(b, 0, "rain arrows on the ground you marked"), "a box dragged over a fight: they rain arrows on it")
	b._step()
	var ia := _inside(b, a, box)
	var ie := _inside(b, e, box)
	var all_in := ia.x + ie.x
	var dense := minf(1.0, arch.men * 6.0 / (60.0 * 20.0))
	var fa: float = arch.men * 6.0 * _want(arch, a, arch.pos.distance_to(box["pos"]), false) * dense * ia.x / maxf(ia.y, all_in) * minf(15.0, arch.ammo + Rules.STEP / 60.0)
	var fe: float = arch.men * 6.0 * _want(arch, e, arch.pos.distance_to(box["pos"]), false) * dense * ie.x / maxf(ie.y, all_in) * minf(15.0, arch.ammo + Rules.STEP / 60.0)
	_check(ia.x > 0.0 and ie.x > 0.0 and _near(a.arrow_exp, fa, 1e-6) and _near(e.arrow_exp, fe, 1e-6), "friend and foe in it both take the arrows, shields x1 in the fight, shared by the men inside (%d of ours, %d of his; %.1f and %.1f men to come)" % [ia.x, ie.x, a.arrow_exp, e.arrow_exp])
	_check(arch.shooting and arch.ammo < 15.0, "into the box they shoot (%s left)" % Rules.mm_ss(arch.ammo))
	_done(fb)

	# 5a. your check: blows and box arrows in the same tick add up, neither overrides the other.
	#     The same fight twice, one with the box: the extra men lost in a tick are the arrows'.
	var lost_by := []
	var arrow_tick := []
	for with_box in [false, true]:
		fb = await _battle()
		b = fb[1]
		a = _unit(b, 0, "infantry", 600, 6, AT, UP)
		e = _unit(b, 1, "infantry", 600, 6, Vector2.ZERO, DOWN)
		_facing(b, a, e)
		b.running_rules = false
		arch = _unit(b, 1, "archers", 300, 4, e.pos + Vector2(0, -150), DOWN)
		_run_for(b, SETTLE)
		var bx5 := {"pos": a.pos, "angle": arch.angle, "w": 60.0, "d": a.depth()}
		if with_box:
			arch.fire_box = bx5
		var ia5 := _inside(b, a, bx5)
		var ie5 := _inside(b, e, bx5)
		var m_a: float = a.men
		b._step()
		lost_by.append(m_a - a.men)
		var dense5 := minf(1.0, arch.men * 6.0 / (60.0 * a.depth()))
		arrow_tick.append(arch.men * 6.0 / 60.0 * Rules.STEP * _want(arch, a, arch.pos.distance_to(bx5["pos"]), false) * dense5 * ia5.x / maxf(ia5.y, ia5.x + ie5.x))
		_done(fb)
	_check(lost_by[0] > 0.0 and _near(lost_by[1] - lost_by[0], arrow_tick[1], 1e-6), "in one tick: %.5f men to the blows alone; %.5f with the box: the arrows' %.5f on top (by hand %.5f, shields x1 in the fight)" % [lost_by[0], lost_by[1], lost_by[1] - lost_by[0], arrow_tick[1]])

	fb = await _battle()
	b = fb[1]
	arch = _unit(b, 0, "archers", 300, 4, AT, UP)
	tgt = _unit(b, 1, "infantry", 1000, 8, AT + Vector2(0, -200), DOWN)
	tgt.state = "idle"
	_run_for(b, 1.0)
	# a box over the front half of its ranks only
	var tf: Vector2 = tgt.facing()
	var half := {"pos": tgt.pos + tf * tgt.depth() * 0.25, "w": 200.0, "d": tgt.depth() * 0.5}
	_box(b, arch, half["pos"], minf(half["w"], arch.width() + 15.0), half["d"])
	box = arch.fire_box
	var m_t: float = tgt.men
	want = 0.0
	var ins := Vector2.ZERO
	for i in int(10.0 / Rules.STEP):
		ins = _inside(b, tgt, box)
		var dd: float = arch.pos.distance_to(box["pos"])
		want += arch.men * 6.0 / 60.0 * Rules.STEP * _want(arch, tgt, dd, true) * minf(1.0, arch.men * 6.0 / (float(box["w"]) * float(box["d"]))) * ins.x / ins.y
		b._step()
	_check(ins.x > 0.0 and ins.x < ins.y and _near(m_t - tgt.men, want, 1e-3), "only the share inside is hit: %d of %d men in the box, %.3f put out in 10 s (by hand %.3f)" % [ins.x, ins.y, m_t - tgt.men, want])
	_formations(b, "box over half a group", 0.15, 0.6)
	_done(fb)

	fb = await _battle()
	b = fb[1]
	arch = _unit(b, 0, "archers", 300, 4, AT, UP)
	var walker = _unit(b, 1, "infantry", 400, 4, AT + Vector2(-150, -150), 0.0)   # facing east
	_box(b, arch, AT + Vector2(0, -150), 40.0, 30.0)
	var a0: float = arch.ammo
	var bar_before: float = walker.bar
	_run_for(b, 10.0)
	_check(arch.shooting and _near(a0 - arch.ammo, 10.0 / 60.0, 1e-6), "an empty box still uses arrows: 10 s of them in 10 s (%s left)" % Rules.mm_ss(arch.ammo))
	_march(b, walker, AT + Vector2(150, -150))
	var first_in := -1.0
	var bar_then := 0.0
	while b.time < 300.0 and first_in < 0.0:
		b._step()
		if _inside(b, walker, arch.fire_box).x > 0.0:
			first_in = b.time
			bar_then = walker.bar
	_check(first_in > 0.0 and bar_then > 0.0 and bar_before == 0.0, "the step a group steps into it, the arrows to come fill its danger bar (%.2f%%)" % (100.0 * bar_then))
	_formations(b, "marching through a box", 0.25, 1.2)
	_done(fb)

	fb = await _battle()
	b = fb[1]
	arch = _unit(b, 0, "archers", 200, 4, AT, UP)   # 50 wide: 75 m wide box at most, 2,400 m²
	var bx: Dictionary = b.fit_box(arch, AT + Vector2(-200, -100), AT + Vector2(200, -120))
	_check(_near(bx["w"], arch.width() + 15.0, 1e-6), "as wide as the group and 15 m at most: %.1f m (the group %.1f m)" % [bx["w"], arch.width()])
	bx = b.fit_box(arch, AT + Vector2(-35, -50), AT + Vector2(35, -250))
	_check(float(bx["w"]) * float(bx["d"]) <= 200.0 * 12.0 + 1e-6, "12 m² an archer at most: %.0f m² for 200 (%.0f x %.0f m)" % [float(bx["w"]) * float(bx["d"]), bx["w"], bx["d"]])
	bx = b.fit_box(arch, AT + Vector2(0, -100), AT + Vector2(1, -101))
	_check(_near(bx["w"], 10.0, 1e-6) and _near(bx["d"], 10.0, 1e-6), "a click with no drag: 10 x 10 m at least")
	bx = b.fit_box(arch, AT + Vector2(-20, -340), AT + Vector2(20, -380))
	_check(not bx.is_empty() and b.box_reach(arch, bx) <= 300.01, "dragged past 300 m it is pulled in: its far edge %.1f m from their front row" % b.box_reach(arch, bx))
	b.command({"kind": "fire_box", "unit": arch.id, "pos": AT + Vector2(0, -400), "angle": UP, "w": 20.0, "d": 20.0})
	_arrive(b, arch)
	_check(arch.fire_box.is_empty() and _said(b, 0, "can't reach that ground"), "a box past 300 m is refused")
	_done(fb)

	# 6. the arrows
	fb = await _battle()
	b = fb[1]
	arch = _unit(b, 0, "archers", 400, 4, AT, UP)
	tgt = _unit(b, 1, "infantry", 1000, 8, AT + Vector2(0, -200), DOWN)
	tgt.state = "idle"
	var shoot_s := 0.0
	var rest_s := 0.0
	for cycle in 4:
		_box_on(b, arch, tgt, 0.0, false)
		for i in int(45.0 / Rules.STEP):
			var was_full: bool = arch.ammo >= 15.0   # (resting while full: nothing to get back)
			b._step()
			if arch.shooting:
				shoot_s += Rules.STEP
			elif not was_full:
				rest_s += Rules.STEP
		b.command({"kind": "stop_fire", "unit": arch.id})
		for i in int(30.0 / Rules.STEP):
			var was_full: bool = arch.ammo >= 15.0
			b._step()
			if arch.shooting:
				shoot_s += Rules.STEP
			elif not was_full:
				rest_s += Rules.STEP
	var expect: float = 15.0 - shoot_s / 60.0 + 0.4 * rest_s / 60.0
	_check(_near(arch.ammo, expect, 1e-6), "shooting and stopping 4 times: %.0f s shooting, %.0f s resting: %s left (by hand %s)" % [shoot_s, rest_s, Rules.mm_ss(arch.ammo), Rules.mm_ss(expect)])
	var full_at: float = arch.ammo
	b._lose(arch, 200.0, 0.5)
	_check(arch.ammo == full_at, "half the archers struck down: the others' arrows stay as they were (%s)" % Rules.mm_ss(arch.ammo))
	arch.ammo = 2.0
	_box_on(b, arch, tgt)
	b._step()
	_check(_near(tgt.arrow_exp, arch.men * 6.0 * _box_c(b, arch, tgt, true) * (arch.ammo + Rules.STEP / 60.0), 1e-3), "with 02:00 left the danger bar counts only 2 minutes of arrows (%.2f men)" % tgt.arrow_exp)
	_box(b, arch, tgt.pos, 30.0, 12.0)
	arch.ammo = 0.05
	var t0: float = b.time
	while arch.ammo > 0.0 and b.time < t0 + 10.0:
		b._step()
	var empty_at: float = b.time
	_check(arch.ammo == 0.0 and arch.ammo_lock and arch.fire_box.is_empty() and _said(b, 0, "out of arrows"), "run dry: shooting stops, the box is cancelled, they say so")
	var pop = OrderPopup.new()
	pop.battle = b
	pop.unit = arch
	var o2: Array = pop._order_text("fire_box")
	_check(not o2[2] and "02:30" in str(o2[1]), "fire orders greyed out: \"%s\"" % o2[1])
	_box_on(b, arch, tgt)
	_check(arch.fire_box.is_empty() and _said(b, 0, "have no arrows to shoot yet"), "a fire order sent anyway is refused")
	var lock0: float = empty_at
	while arch.ammo_lock and b.time < lock0 + 400.0:
		b._step()
	_check(absf(b.time - lock0 - 150.0) <= 0.15 + Rules.STEP, "they can shoot again after %.1f s: a minute's worth at 0.40 a minute (150 s)" % (b.time - lock0))
	_box_on(b, arch, tgt)
	b._step()
	_check(not arch.fire_box.is_empty() and arch.shooting and pop._order_text("fire_box")[2], "then fire orders are open again, and they shoot")
	pop.free()
	_done(fb)

	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "archers", 600, 4, AT, UP)
	e = _unit(b, 1, "infantry", 1000, 8, Vector2.ZERO, DOWN)
	_facing(b, a, e)
	b.running_rules = false
	a.ammo = 5.0
	_run_for(b, SETTLE)
	var k_full: float = b._kill(a, "front", false)
	_run_for(b, 10.0)
	_check(_near(a.ammo, 5.0, 1e-9), "fighting hand to hand, no arrows come back (%s)" % Rules.mm_ss(a.ammo))
	a.ammo = 0.0
	a.ammo_lock = true
	_check(_near(b._kill(a, "front", false), k_full, 1e-9) and _near(k_full, Rules.KILL_SIDE_RIGHT["foot"], 1e-9), "empty, they fall as unshielded light foot, as with arrows (%.1f a minute a striker)" % k_full)
	_done(fb)

	fb = await _battle()
	b = fb[1]
	arch = _unit(b, 0, "archers", 400, 4, AT, UP)
	tgt = _unit(b, 1, "infantry", 1000, 8, AT + Vector2(0, -200), DOWN)
	_box_on(b, arch, tgt)
	arch.ammo = 6.0
	b._start_rout(arch, "fall back (a test)")
	b._step()
	_check(arch.fire_box.is_empty() and arch.ammo > 6.0, "falling back: the box is dropped, and they get arrows back as they go (%s)" % Rules.mm_ss(arch.ammo))
	arch.fleeing = true
	var fl: float = arch.ammo
	_run_for(b, 5.0)
	_check(arch.ammo == fl, "fleeing: no arrows come back")
	_done(fb)

	# 7. what ends a box
	fb = await _battle()
	b = fb[1]
	arch = _unit(b, 0, "archers", 400, 4, AT, UP)
	tgt = _unit(b, 1, "infantry", 1000, 8, AT + Vector2(0, -200), DOWN)
	_box(b, arch, tgt.pos, 40.0, 14.0)
	_march(b, arch, AT + Vector2(0, 30))
	_arrive(b, arch)
	_check(arch.fire_box.is_empty(), "a move order cancels the box")
	_run_for(b, 30.0)
	_box(b, arch, tgt.pos, 40.0, 14.0)
	b.command({"kind": "stop_fire", "unit": arch.id})
	_arrive(b, arch)
	_check(arch.fire_box.is_empty(), "stop firing cancels it")
	_box(b, arch, tgt.pos, 40.0, 14.0)
	b._start_rout(arch, "fall back (a test)")
	b._step()
	_check(arch.fire_box.is_empty(), "falling back cancels it")
	_done(fb)

	fb = await _battle()
	b = fb[1]
	arch = _unit(b, 0, "archers", 400, 4, AT, UP)
	tgt = _unit(b, 1, "infantry", 1000, 8, AT + Vector2(0, -200), DOWN)
	_run_for(b, 1.0)
	_box(b, arch, tgt.pos, 40.0, 14.0)
	arch.ammo = 7.3
	var split_t: float = b.time
	b.command({"kind": "split", "unit": arch.id, "parts": [[0, 50, 0, 4], [50, 100, 0, 4]], "grid": [100, 4]})
	_arrive(b, arch)
	var parts := []
	for u in b.units:
		if u.type == "archers" and u.state != "gone":
			parts.append(u)
	var same := parts.size() == 2
	for p in parts:
		same = same and p.fire_box.is_empty() and absf(p.ammo - parts[0].ammo) < 1e-9 and absf(p.ammo - (7.3 - (b.time - split_t) / 60.0)) < 0.01
	_check(same, "a split cancels the box; each part keeps the arrows the group had when it was carried out (%s; 07:18 when sent, shooting on till then)" % ", ".join(parts.map(func(p): return Rules.mm_ss(p.ammo))))
	_done(fb)

	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "archers", 600, 4, AT, UP)
	e = _unit(b, 1, "infantry", 1000, 8, Vector2.ZERO, DOWN)
	var other = _unit(b, 1, "infantry", 1000, 8, AT + Vector2(250, -200), DOWN)
	_box_on(b, a, other)
	_facing(b, a, e)
	b.running_rules = false
	var amm: float = a.ammo
	_run_for(b, 5.0)
	_check(not a.shooting and a.ammo == amm, "archers touched by the enemy stop shooting")
	_done(fb)

	# 8. the arrows bar's words
	fb = await _battle()
	b = fb[1]
	arch = _unit(b, 0, "archers", 400, 4, AT, UP)
	arch.ammo = 8.7
	arch.shooting = true
	var w1: String = ArrowsBar.line(arch)
	arch.shooting = false
	var w2: String = ArrowsBar.line(arch)
	arch.ammo = 15.0
	var w3: String = ArrowsBar.line(arch)
	arch.ammo = 0.0
	var w4: String = ArrowsBar.line(arch)
	_check(w1 == "Arrows: 08:42 left (58%)" and w2 == "Arrows: 58% — Full in 15:45" and w3 == "Arrows: 15:00 (Full)" and w4 == "Arrows: 00:00 — Full in 37:30", "the bar's words: \"%s\", \"%s\", \"%s\", \"%s\"" % [w1, w2, w3, w4])
	_check(ArrowsBar.colour(3.75 / 15.0) == ArrowsBar.LOW and ArrowsBar.colour(4.0 / 15.0) == ArrowsBar.FULL, "it turns red at 03:45 (a quarter) and below")
	_done(fb)

	# 9. archers shooting into a box leave a group outside it alone, even as it comes at them
	fb = await _battle()
	b = fb[1]
	arch = _unit(b, 0, "archers", 400, 4, AT, UP)
	var far_g = _unit(b, 1, "infantry", 1000, 8, AT + Vector2(-150, -200), DOWN)
	var comer = _unit(b, 1, "infantry", 1000, 8, AT + Vector2(250, -280), DOWN)
	_box_on(b, arch, far_g)
	b.command({"kind": "move", "unit": comer.id, "pos": AT + Vector2(250, -40), "angle": DOWN, "fast": false})
	var c0: float = comer.men
	var hit_far := false
	var hit_comer := false
	for i in int(60.0 / Rules.STEP):
		b._step()
		hit_far = hit_far or far_g.men < 1000.0
		hit_comer = hit_comer or comer.men < c0
	_check(hit_far and not hit_comer and comer.men == c0 and not comer.cover, "they keep on the box they were given; the group marching on them outside it comes on unhurt (%.0f m off)" % b._dist_to_block(arch.pos, comer))
	_box_on(b, arch, comer)
	_run_for(b, 1.0)
	_check(comer.cover and comer.men < c0, "a box dragged over it: its shields go up")
	_formations(b, "a group marching on archers", 0.25, 1.2)
	_done(fb)

	# 10. no attack orders for archers
	fb = await _battle()
	b = fb[1]
	for side in [0, 1]:
		arch = _unit(b, side, "archers", 400, 4, AT + Vector2(600 * side, 0), UP if side == 0 else DOWN)
		var foe = _unit(b, 1 - side, "infantry", 1000, 8, AT + Vector2(600 * side, -250 if side == 0 else 250), DOWN if side == 0 else UP)
		var p0: Vector2 = arch.pos
		b.command({"kind": "attack", "unit": arch.id, "target": foe.id, "fast": true})
		_arrive(b, arch)
		_run_for(b, 20.0)
		_check(arch.attack_target == null and arch.pos.distance_to(p0) < 0.5 and _said(b, side, "%s are archers" % arch.name), "side %d: archers told to attack refuse and stand (%.2f m)" % [side, arch.pos.distance_to(p0)])
	_done(fb)
	fb = await _battle()
	b = fb[1]
	b.me = 0
	arch = _unit(b, 0, "archers", 400, 4, AT, UP)
	var foe2 = _unit(b, 1, "infantry", 1000, 8, AT + Vector2(0, -250), DOWN)
	arch.selected = true
	b._right_start = foe2.pos
	b._finish_order(foe2.pos, false)
	_arrive(b, arch)
	_check(arch.fire_box.is_empty() and arch.attack_target == null and not arch.shooting, "right-click on an enemy with archers chosen: no order (they shoot only into a box you drag, 13 Dec 2026)")
	_done(fb)

	print("%d FAILED" % fails if fails else "all passed")
	quit()
