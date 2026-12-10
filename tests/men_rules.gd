extends SceneTree
## Men, not groups (Game Design 3.4c), rule 1: a man touching an enemy fights him; the rest of his
## group carries on with its order. The group stops and fights only when an enemy is in its way.
## Wish 4: a man with an enemy a few paces before him steps up to him, whatever his group is doing.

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


func _facing(b, a, other) -> void:
	other.pos = a.pos + Vector2.from_angle(a.angle) * (a.depth() / 2.0 + other.depth() / 2.0 + 0.05)
	other.angle = a.angle + PI



func _order_attack(b, u, t) -> void:
	b.command({"kind": "attack", "unit": u.id, "target": t.id, "fast": false})
	b._step()
	while not u.pending.is_empty():
		b._step()


func _run_for(b, seconds: float) -> void:
	var end: float = b.time + seconds
	while b.time < end - 0.0001:
		b._step()

func _sum(u, foe) -> Vector2:
	var v := Vector2.ZERO
	for t in u.touches:
		if t["foe"] == foe:
			v += Vector2(float(t["foe_men"]), float(t["my_men"]))
	return v

func _order_move(b, u, to: Vector2) -> void:
	b.command({"kind": "move", "unit": u.id, "pos": to, "angle": u.angle, "fast": false})
	b._step()
	while not u.pending.is_empty():
		b._step()


func _run() -> void:
	# 1. On the march, an enemy at the side of its way attacks it: it carries on; the men touching
	#    him strike as they go, and ours with him a few paces before them step up to him (the fight
	#    is on: he started it on purpose)
	var fb = await _battle()
	var b = fb[1]
	var a = _unit(b, 0, "infantry", 1000, 10, AT, UP)
	var e = _unit(b, 1, "infantry", 400, 10, Vector2.ZERO, 0.0)
	e.angle = a.angle - PI / 2.0   # on the right of our way, facing it
	var right: Vector2 = Vector2.from_angle(a.angle + PI / 2.0)
	e.w = e.width()
	e.d = e.depth()
	e.pos = a.pos + right * (a.width() * 0.5 + e.depth() * 0.5 + 0.05)
	b._step()
	var p0: Vector2 = a.pos
	var m0: float = a.men + e.men
	_order_attack(b, e, a)
	var w0: float = b.time
	while not (e in a.engaged) and b.time - w0 < 10.0:
		b._step()
	e.attack_target = null   # (he struck, and now holds where he stands: the fight is on, on purpose)
	p0 = a.pos
	m0 = a.men + e.men
	_order_move(b, a, a.pos + Vector2.from_angle(a.angle) * 200.0)
	var was_fighting := false
	var met := false
	var ours_struck := 0.0   # (man-seconds of our men striking him)
	var t0: float = b.time
	while b.time - t0 < 90.0:
		b._step()
		if a.state == "fighting":
			was_fighting = true
		if e in a.engaged:
			met = true
		ours_struck += _sum(a, e).y * Rules.STEP
	var gone: float = (a.pos - p0).dot(Vector2.from_angle(a.angle))
	_check(met and not was_fighting and gone > 90.0, "on the march past an enemy at its side, it carries on: %.0f m in 90 s, never stopping to fight (%s)" % [gone, a.state])
	_check(m0 - a.men - e.men > 0.0, "the men touching him struck as they went (%.1f men out)" % (m0 - a.men - e.men))
	_check(ours_struck > 0.0, "ours with him a few paces before them stepped up and struck him (%.0f man-seconds)" % ours_struck)
	_done(fb)

	# 2. Marching into an enemy that stands in its way: it stops at him and fights
	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "infantry", 1000, 10, AT, UP)
	e = _unit(b, 1, "infantry", 1000, 10, AT + Vector2.from_angle(UP) * 60.0, DOWN)
	b._step()
	_order_move(b, a, AT + Vector2.from_angle(UP) * 200.0)
	_run_for(b, 90.0)
	_check(a.state == "fighting" and not a.has_move and e in a.engaged, "into an enemy in its way: it stops at him and fights (%s)" % a.state)
	_done(fb)

	# 3. Attacked by one enemy before it and a second on its side: with no order it stands and fights both
	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "infantry", 1000, 10, AT, UP)
	e = _unit(b, 1, "infantry", 1000, 10, Vector2.ZERO, DOWN)
	_facing(b, a, e)
	var g = _unit(b, 1, "infantry", 150, 10, Vector2.ZERO, a.angle - PI / 2.0)   # (15 m wide: as deep as our side, clear of the enemy before us)
	g.w = g.width()
	g.d = g.depth()
	g.pos = a.pos + Vector2.from_angle(a.angle + PI / 2.0) * (a.width() * 0.5 + g.depth() * 0.5 + 0.05)
	b._step()
	_order_attack(b, e, a)   # (both attack it: the fights are on, on purpose)
	_order_attack(b, g, a)
	p0 = a.pos
	_run_for(b, 30.0)
	_check(a.state == "fighting" and e in a.engaged and g in a.engaged and a.pos.distance_to(p0) < 1.0, "no order: it stands and fights both (%s, moved %.2f m)" % [a.state, a.pos.distance_to(p0)])
	# ordered on into the one before it: refused, it stays in the fight
	_order_move(b, a, a.pos + Vector2.from_angle(a.angle) * 100.0)
	_run_for(b, 10.0)
	_check(a.state == "fighting" and not a.has_move, "ordered on into the enemy before it: it stays and fights (%s)" % a.state)
	_done(fb)

	# 4. Sent at an enemy off to its side (your choice, 10 Dec 2026, "option (a)"): the men turn to
	#    face him and walk to him face first, arriving facing him; it doesn't creep sideways
	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "infantry", 1000, 10, AT, UP)
	e = _unit(b, 1, "infantry", 1000, 10, AT + Vector2(-120.0, 0.0), 0.0)   # (120 m off its left, his front towards it)
	b._step()
	b.command({"kind": "attack", "unit": a.id, "target": e.id, "fast": false})
	b._step()
	while not a.pending.is_empty():
		b._step()
	var s0: float = b.time
	var side_on := 0.0
	while b.time - s0 < 240.0 and not (e in a.engaged):
		b._step()
		if absf(angle_difference(a.angle, (e.pos - a.pos).angle())) > deg_to_rad(60.0):
			side_on += Rules.STEP
	var front_on := false
	for t in e.touches:
		if t["foe"] == a and t["edge"] == "front":
			front_on = true
	_check(e in a.engaged and absf(angle_difference(a.angle, (e.pos - a.pos).angle())) < deg_to_rad(20.0), "sent at an enemy off its side, it turns to face him and meets him (%.0f s; facing off by %.0f deg)" % [b.time - s0, rad_to_deg(absf(angle_difference(a.angle, (e.pos - a.pos).angle())))])
	_check(front_on, "it meets his front with its front, not its side")
	_check(b.time - s0 < 150.0, "turning and walking 120 m takes less than creeping sideways would (%.0f s; sideways at a fifth of the pace: %.0f s)" % [b.time - s0, 120.0 / (Rules.pace_speed("infantry", "walk") * 0.2)])
	_done(fb)

	# 5. Fights start on purpose (your words, 10 Dec 2026): two groups standing 3 m apart, face to
	#    face, neither sent at the other: their men don't step up, and nobody fights
	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "infantry", 1000, 10, AT, UP)
	e = _unit(b, 1, "infantry", 1000, 10, Vector2.ZERO, DOWN)
	a.w = a.width()
	a.d = a.depth()
	e.w = e.width()
	e.d = e.depth()
	e.pos = a.pos + Vector2.from_angle(UP) * (a.d * 0.5 + e.d * 0.5 + 3.0)
	b._step()
	m0 = a.men + e.men
	_run_for(b, 60.0)
	_check(not (e in a.engaged) and a.state != "fighting" and e.state != "fighting" and m0 - a.men - e.men < 0.001, "3 m apart, neither sent at the other: nobody steps up, nobody fights (%s, %s; %.2f men out)" % [a.state, e.state, m0 - a.men - e.men])
	# sent at him: now they step up and fight
	b.command({"kind": "attack", "unit": a.id, "target": e.id, "fast": false})
	_run_for(b, 60.0)
	_check(e in a.engaged and m0 - a.men - e.men > 0.0, "sent at him, they close and fight (%.1f men out)" % (m0 - a.men - e.men))
	_done(fb)
	print("ALL PASS" if fails == 0 else "%d FAILED" % fails)
	quit()
