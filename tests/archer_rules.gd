extends SceneTree
## What archers can and can't do (Game Design 9.1):
## 1. Archers shoot only the group they are ordered to: it stops and raises its shields on its
##    own, hit a tenth as often; the group beside it, not their target, marches on. "Stop firing"
##    stops the arrows at once; 10 s after the last arrow the target lowers its shields and goes
##    on with its order.
## 2. Riders under arrows ride on. 3. A group fighting hand to hand isn't shot at.
## 4. Archers shot by archers raise their shields and keep shooting.
## 5. Archers touched head-on fall at 0.05 a striker a minute, and their danger bar counts it.
## 6. 35 arrows a man, shared by every burst: shooting and stopping doesn't save them. Then a
##    solid wait for fresh ones, with no shooting at all, and in it the archers fall three times
##    as fast and their danger bar knows it.
## 7. Archers left shooting at one group don't shoot at another that comes at them.
## 8. Archers never close with the enemy: an attack order is refused, for both sides, and a
##    right-click on an enemy with archers chosen tells them to shoot at it.
## Run: --headless --path . --script res://tests/archer_rules.gd
const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Unit = preload("res://scripts/battle/unit.gd")
const UnitTypes = preload("res://scripts/battle/unit_types.gd")
const Rules = preload("res://scripts/rules/rules.gd")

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


## Puts b's front 0.05 m from a's front, facing it: shield to shield, as fronts close up when they
## meet (the men's bodies then step up until they touch: 3.4a).
func _facing(b, a, other) -> void:
	other.pos = a.pos + Vector2.from_angle(a.angle) * (a.depth() / 2.0 + other.depth() / 2.0 + 0.05)
	other.angle = a.angle + PI
	b.begin_fight(a, other)   # (placed in a fight already under way: fights start on purpose, 3.4c)


func _run_for(b, seconds: float) -> void:
	var end: float = b.time + seconds
	while b.time < end - 0.0001:
		b._step()


func _touch(u, foe) -> Dictionary:
	for t in u.touches:
		if t["foe"] == foe:
			return t
	return {}


## All of u's touches with foe added up: his men striking us, ours striking him.
func _sum(u, foe) -> Vector2:
	var v := Vector2.ZERO
	for t in u.touches:
		if t["foe"] == foe:
			v += Vector2(float(t["foe_men"]), float(t["my_men"]))
	return v


## The men take a moment to step up to each other once their groups meet (3.4a).
const SETTLE := 3.0


## Steps until every order sent to u has reached it (orders take time even without messengers).
func _arrive(b, u) -> void:
	var t0: float = b.time
	while (not u.pending.is_empty() or not u.msg_queue.is_empty()) and b.time - t0 < 60.0:
		b._step()


func _march(b, u, to: Vector2) -> void:
	b.command({"kind": "move", "unit": u.id, "pos": to, "angle": u.angle, "fast": false})


func _run() -> void:
	# 1. two foot groups march north on the enemy archers; the archers can reach only the left one
	var fb = await _battle()
	var b = fb[1]
	var arch = _unit(b, 1, "archers", 400, 4, AT + Vector2(0, -330), DOWN)
	var left = _unit(b, 0, "infantry", 1000, 8, AT, UP)
	var right = _unit(b, 0, "infantry", 1000, 8, AT + Vector2(600, 0), UP)
	arch.angle = DOWN
	b.command({"kind": "fire", "unit": arch.id, "target": left.id})
	_march(b, left, AT + Vector2(0, -200))
	_march(b, right, AT + Vector2(600, -200))
	var stop_at := -1.0
	var p_stop := Vector2.ZERO
	while b.time < 240.0:
		b._step()
		if left.cover and stop_at < 0.0:
			stop_at = b.time
			p_stop = left.pos
			break
	_check(stop_at > 0.0 and arch.shoot_target == left, "arrows reach the marching group: it stops and raises its shields on its own (at %.0f s, %.0f m from the archers)" % [stop_at, b._dist_to_block(arch.pos, left)])
	var r0: Vector2 = right.pos
	var m0: float = left.men
	_run_for(b, 20.0)
	_check(left.pos.distance_to(p_stop) < 0.5 and left.speed_now == 0.0, "it stands where it is under the arrows (%.2f m in 20 s)" % left.pos.distance_to(p_stop))
	_check(right.pos.distance_to(r0) > 10.0 and not right.cover, "the group beside it, not shot at, marches on (%.0f m in 20 s)" % right.pos.distance_to(r0))
	var near: bool = b._dist_to_block(arch.pos, left) <= Rules.ARROW_NEAR
	var want: float = arch.men * Rules.SHOTS_PER_MIN / 60.0 * 20.0 * Rules.ARROW_HIT * (1.0 if near else 0.5) * Rules.SHIELD_ARROWS
	_check(absf((m0 - left.men) - want) < 0.01, "under its shields the arrows hit a tenth as often: %.2f men in 20 s (%.2f)" % [m0 - left.men, want])
	b.command({"kind": "move", "unit": left.id, "pos": AT + Vector2(0, -250), "angle": UP, "fast": false})
	_run_for(b, 15.0)
	_check(left.pos.distance_to(p_stop) < 0.5, "no order moves it on while the arrows fall (%.2f m)" % left.pos.distance_to(p_stop))
	b.command({"kind": "stop_fire", "unit": arch.id})
	_arrive(b, arch)
	var a_left: float = arch.arrows
	b._step()
	_check(arch.shoot_target == null and arch.arrows == a_left, "told to stop firing, the archers stop at once (%.2f arrows a man left)" % arch.arrows)
	_run_for(b, Rules.COVER_QUIET - 1.0 - Rules.STEP)
	_check(left.cover, "%.0f s after the last arrow the shields are still up" % (Rules.COVER_QUIET - 1.0))
	_run_for(b, 2.0)
	var p2: Vector2 = left.pos
	_run_for(b, 10.0)
	_check(not left.cover and left.pos.distance_to(p2) > 5.0, "%.0f s after the last arrow they lower them and go on with the last order (%.0f m in 10 s)" % [Rules.COVER_QUIET, left.pos.distance_to(p2)])
	_done(fb)

	# 2. riders ride on under the arrows
	fb = await _battle()
	b = fb[1]
	arch = _unit(b, 1, "archers", 400, 4, AT + Vector2(0, -400), DOWN)
	var rid = _unit(b, 0, "mobile", 300, 3, AT, UP)
	b.command({"kind": "fire", "unit": arch.id, "target": rid.id})
	_march(b, rid, AT + Vector2(0, -250))
	var hit := false
	var cov := false
	while b.time < 300.0 and rid.pos.distance_to(AT + Vector2(0, -250)) > 2.0:
		b._step()
		hit = hit or arch.shoot_target == rid
		cov = cov or rid.cover
	_check(hit and not cov and rid.pos.distance_to(AT + Vector2(0, -250)) <= 2.0, "riders under arrows ride on: no shield wall (shot at %s, stopped %s)" % [hit, cov])
	_done(fb)

	# 3. a group fighting hand to hand doesn't stop to raise shields
	fb = await _battle()
	b = fb[1]
	var a = _unit(b, 0, "infantry", 1000, 8, AT, UP)
	var e = _unit(b, 1, "infantry", 1000, 8, Vector2.ZERO, DOWN)
	_facing(b, a, e)
	arch = _unit(b, 1, "archers", 400, 4, AT + Vector2(300, 60), PI)
	b.command({"kind": "fire", "unit": arch.id, "target": a.id})
	_run_for(b, SETTLE)
	var shot := false
	for i in 300:
		b._step()
		shot = shot or arch.shoot_target == a
	_check(not a.cover and a.state == "fighting", "fighting hand to hand, it doesn't stop for arrows (shot at: %s; archers shoot only where their own men aren't)" % shot)
	_done(fb)

	# 4. archers shot by archers raise their shields and shoot back
	fb = await _battle()
	b = fb[1]
	var a1 = _unit(b, 0, "archers", 400, 4, AT, UP)
	var a2 = _unit(b, 1, "archers", 400, 4, AT + Vector2(0, -120), DOWN)
	var q0: float = a1.arrows
	b.command({"kind": "fire", "unit": a1.id, "target": a2.id})
	b.command({"kind": "fire", "unit": a2.id, "target": a1.id})
	_run_for(b, 20.0)
	_check(a1.cover and a2.cover, "archers shot by archers raise their shields (%s, %s)" % [a1.cover, a2.cover])
	_check(a1.arrows < q0 and a1.shoot_target == a2 and a2.shoot_target == a1, "and keep shooting under them (%.1f arrows a man left of %.0f)" % [a1.arrows, q0])
	_done(fb)

	# 5. archers touched head-on fall at the right side's rate (13 Dec 2026: no shield)
	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "archers", 600, 4, AT, UP)
	e = _unit(b, 1, "infantry", 1000, 8, Vector2.ZERO, DOWN)
	_facing(b, a, e)
	b.running_rules = false
	_run_for(b, SETTLE)
	m0 = a.men
	b._step()
	var on_a: float = _touch(a, e).get("foe_men", 0.0)
	var lost: float = m0 - a.men
	var wantl: float = minf(on_a * Rules.KILL_SIDE_RIGHT["foot"] * Rules.STEP / 60.0, m0)
	_check(on_a > 0.0 and absf(lost - wantl) < 1e-6 * maxf(1.0, wantl), "archers touched head-on: %.0f men strike them, %.4f put out in a step (x %.1f, a foot soldier on the unshielded right side, not %s)" % [on_a, lost, Rules.KILL_SIDE_RIGHT["foot"], str(Rules.KILL["front"])])
	var e_lost: float = 0.0
	var me0: float = e.men
	b._step()
	e_lost = me0 - e.men
	var on_e: float = _touch(e, a).get("foe_men", 0.0)
	_check(absf(e_lost - on_e * Rules.KILL["front"] * Rules.STEP / 60.0) < 1e-6, "the infantry before them fall at the usual front rate (%.0f archers strike, %.4f in a step)" % [on_e, e_lost])
	var wbar: float = (a.fight_n0 - a.men + b.expected_loss(a)) / a.fight_n0
	_check(absf(a.bar - wbar) < 1e-4 and b.expected_loss(a) > on_a * Rules.KILL["front"] * Rules.BAR_HORIZON / 60.0 * 3.0, "their danger bar counts it: %.1f%%, filling five times as fast as infantry's" % (100.0 * a.bar))
	_done(fb)

	# 6. the arrows run out however they're spent, then a solid wait in which archers are easy meat
	fb = await _battle()
	b = fb[1]
	arch = _unit(b, 0, "archers", 400, 4, AT, UP)
	var tgt = _unit(b, 1, "infantry", 1000, 8, AT + Vector2(0, -200), DOWN)
	tgt.state = "idle"
	var shooting := 0.0
	var cycles := 0
	while arch.refill <= 0.0 and b.time < 1500.0:
		b.command({"kind": "fire", "unit": arch.id, "target": tgt.id})
		_arrive(b, arch)
		var t1: float = b.time + 30.0
		while b.time < t1 - 0.0001 and arch.refill <= 0.0:
			b._step()
			if arch.shoot_target != null:
				shooting += Rules.STEP
		if arch.refill > 0.0:
			break
		b.command({"kind": "stop_fire", "unit": arch.id})
		while not arch.pending.is_empty() or not arch.msg_queue.is_empty():
			b._step()
			if arch.shoot_target != null:
				shooting += Rules.STEP
		var keep: float = arch.arrows
		_run_for(b, 20.0)
		cycles += 1
		if arch.refill <= 0.0 and arch.arrows != keep:
			_check(false, "stopped archers don't get arrows back (%.2f -> %.2f)" % [keep, arch.arrows])
			break
	var full_s: float = Rules.ARROWS / (Rules.SHOTS_PER_MIN / 60.0)
	_check(arch.refill > 0.0 and absf(shooting - full_s) < 1.0, "shooting and stopping %d times, they still run out after %.0f s of shooting (%.0f s of arrows a man)" % [cycles, shooting, full_s])
	b.command({"kind": "fire", "unit": arch.id, "target": tgt.id})
	var shot_in_wait := false
	var m_t: float = tgt.men
	var wait0: float = b.time
	while arch.refill > 0.0 and b.time < wait0 + Rules.ARROW_REFILL + 5.0:
		b._step()
		shot_in_wait = shot_in_wait or arch.shoot_target != null
	_check(not shot_in_wait and tgt.men == m_t, "no arrows at all while they wait, ordered or not")
	_check(absf(b.time - wait0 - Rules.ARROW_REFILL) <= 0.2 and arch.arrows == Rules.ARROWS, "fresh arrows come %.0f s after the last went (%s)" % [b.time - wait0, str(Rules.ARROW_REFILL)])
	_done(fb)

	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "archers", 600, 4, AT, UP)
	e = _unit(b, 1, "infantry", 1000, 8, Vector2.ZERO, DOWN)
	_facing(b, a, e)
	b.running_rules = false
	_run_for(b, SETTLE)
	var bar_full: float = b.expected_loss(a)
	a.arrows = 0.0
	a.refill = Rules.ARROW_REFILL
	m0 = a.men
	b._step()
	on_a = _touch(a, e).get("foe_men", 0.0)
	lost = m0 - a.men
	wantl = on_a * b._kill(a, "front") * Rules.STEP / 60.0   # (the head-on rate x ARCHER_EMPTY, with the pressure on its men, 3.4d)
	_check(absf(b._kill(a, "front", false) - Rules.KILL_SIDE_RIGHT["foot"] * Rules.ARCHER_EMPTY) < 1e-9, "the plain rate with empty quivers: %s x %s" % [str(Rules.KILL_SIDE_RIGHT["foot"]), str(Rules.ARCHER_EMPTY)])
	_check(on_a > 0.0 and absf(lost - wantl) < 1e-6, "with empty quivers they fall %s times as fast: %.4f in a step (%.4f)" % [str(Rules.ARCHER_EMPTY), lost, wantl])
	_check(b.expected_loss(a) > bar_full * 2.5, "and their danger bar sees it coming (%.1f men expected, %.1f with arrows)" % [b.expected_loss(a), bar_full])
	_done(fb)

	# 7. archers told to shoot at one group leave another alone, even as it comes at them
	fb = await _battle()
	b = fb[1]
	arch = _unit(b, 0, "archers", 400, 4, AT, UP)
	var far_g = _unit(b, 1, "infantry", 1000, 8, AT + Vector2(-150, -200), DOWN)
	var comer = _unit(b, 1, "infantry", 1000, 8, AT + Vector2(250, -280), DOWN)
	b.command({"kind": "fire", "unit": arch.id, "target": far_g.id})
	b.command({"kind": "move", "unit": comer.id, "pos": AT + Vector2(250, -40), "angle": DOWN, "fast": false})
	var c0: float = comer.men
	var hit_far := false
	var hit_comer := false
	for i in int(60.0 / Rules.STEP):
		b._step()
		hit_far = hit_far or arch.shoot_target == far_g
		hit_comer = hit_comer or arch.shoot_target == comer
	_check(hit_far and not hit_comer and comer.men == c0 and not comer.cover, "they keep on the group they were told to shoot (%s); the one marching on them comes on unhurt (%s, %.1f men lost, %.0f m off)" % [hit_far, not hit_comer, c0 - comer.men, b._dist_to_block(arch.pos, comer)])
	b.command({"kind": "fire", "unit": arch.id, "target": comer.id})
	_arrive(b, arch)
	_run_for(b, 1.0)
	_check(arch.shoot_target == comer and comer.cover, "turned on it, they stop it under its shields")
	_done(fb)

	# 8. no attack orders for archers
	fb = await _battle()
	b = fb[1]
	for side in [0, 1]:
		arch = _unit(b, side, "archers", 400, 4, AT + Vector2(600 * side, 0), UP if side == 0 else DOWN)
		var foe = _unit(b, 1 - side, "infantry", 1000, 8, AT + Vector2(600 * side, -250 if side == 0 else 250), DOWN if side == 0 else UP)
		var p0: Vector2 = arch.pos
		b.command({"kind": "attack", "unit": arch.id, "target": foe.id, "fast": true})
		_arrive(b, arch)
		_run_for(b, 20.0)
		var said := false
		for ev in b.events_for[side]:
			said = said or ("%s are archers" % arch.name) in str(ev)
		_check(arch.attack_target == null and arch.pos.distance_to(p0) < 0.5 and said, "side %d: archers told to attack refuse (\"...are archers: their orders are move, fire and stop firing\") and stand (%.2f m)" % [side, arch.pos.distance_to(p0)])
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
	_check(arch.fire_at == foe2 and arch.attack_target == null, "right-click on an enemy with archers chosen: they shoot at it (fire at %s, attack %s)" % [arch.fire_at.name if arch.fire_at != null else "nobody", arch.attack_target])
	_done(fb)

	print("%d FAILED" % fails if fails else "all passed")
	quit()
