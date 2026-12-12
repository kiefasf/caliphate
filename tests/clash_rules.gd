extends SceneTree
## Groups clashing mid-order (your words, 11 Dec 2026: "We have to make a robust system where
## groups clashing mid orders should not create bugs or break the game"). One rule for every
## order: an enemy stepping into a group's way ends its order and it fights him there; an enemy
## at its side or rear does not stop it. In every case, no group with an order ever stands still
## near an enemy without fighting.

const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Unit = preload("res://scripts/battle/unit.gd")
const UnitTypes = preload("res://scripts/battle/unit_types.gd")
const Rules = preload("res://scripts/rules/rules.gd")

const UP := -PI / 2.0
const DOWN := PI / 2.0
const LEFT := PI
const AT := Vector2(4000, 2600)
const IDLE_MAX := 5.0   # seconds a group with an order may stand still near an enemy, not fighting

var fails := 0
var idle := {}       # unit id -> seconds standing still near an enemy, with an order, not fighting
var worst := {}      # unit id -> the longest such wait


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
	idle.clear()
	worst.clear()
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


func _facing(a, other) -> void:
	other.pos = a.pos + Vector2.from_angle(a.angle) * (a.depth() / 2.0 + other.depth() / 2.0 + 0.05)
	other.angle = a.angle + PI


func _order(b, u, o: Dictionary) -> void:
	o["unit"] = u.id
	b.command(o)
	_step(b)
	while not u.pending.is_empty():
		_step(b)


func _move(b, u, to: Vector2, angle: float, fast := false) -> void:
	_order(b, u, {"kind": "move", "pos": to, "angle": angle, "fast": fast})


## One step, and the watch: a group with an order (going somewhere, sent at someone, riding a
## route or to join) standing still near an enemy, and not fighting.
func _step(b) -> void:
	b._step()
	for u in b.units:
		if not u.is_active() or u.cover:
			idle.erase(u.id)
			continue
		var has_order: bool = b._order_goal(u) != Vector2.INF or u.col or u.join_with != null
		var near := false
		for e in b.units:
			if e.side != u.side and e.is_active() and b._depth(u, e) > -3.0:
				near = true
				break
		if has_order and near and u.speed_now < 0.1 and u.state != "fighting":
			idle[u.id] = float(idle.get(u.id, 0.0)) + Rules.STEP
			worst[u.id] = maxf(float(worst.get(u.id, 0.0)), idle[u.id])
		else:
			idle.erase(u.id)


func _run_for(b, seconds: float) -> void:
	var end: float = b.time + seconds
	while b.time < end - 0.0001:
		_step(b)


## Run until f() is true, at most `seconds`; true if it came true.
func _until(b, seconds: float, f: Callable) -> bool:
	var end: float = b.time + seconds
	while b.time < end - 0.0001:
		_step(b)
		if f.call():
			return true
	return false


func _no_idle(b, what: String) -> void:
	var w := 0.0
	var who := ""
	for id in worst:
		if float(worst[id]) > w:
			w = float(worst[id])
			who = b.unit_by_id(id).name
	_check(w <= IDLE_MAX, "%s: no group with an order stood still near an enemy unfought (longest %.1f s%s)" % [what, w, (" " + who) if who != "" else ""])


func _run() -> void:
	# 1. Move: riders ride into the marching line's way; the move ends and the line fights them
	var fb: Array = await _battle()
	var b = fb[1]
	var a = _unit(b, 0, "infantry", 1200, 8, AT, UP)
	var e = _unit(b, 1, "light_cav", 500, 4, AT + Vector2(90, -100), LEFT)
	_move(b, a, AT + Vector2(0, -250), UP)
	_move(b, e, AT + Vector2(0, -100), DOWN, true)
	var met := _until(b, 180.0, func(): return a.state == "fighting" and e in a.engaged)
	_check(met and not a.has_move, "move: the enemy rides into the way; the move ends and they fight him")
	_run_for(b, 20.0)
	_no_idle(b, "move")
	_done(fb)

	# 2. Attack: on the way to the group it was sent at, an enemy steps into the way; it fights him
	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "infantry", 1200, 8, AT, UP)
	var t = _unit(b, 1, "infantry", 1200, 8, AT + Vector2(0, -260), DOWN)
	e = _unit(b, 1, "light_cav", 500, 4, AT + Vector2(90, -100), LEFT)
	_order(b, a, {"kind": "attack", "target": t.id, "fast": false})
	_move(b, e, AT + Vector2(0, -100), DOWN, true)
	met = _until(b, 180.0, func(): return a.state == "fighting" and e in a.engaged)
	_check(met and a.pos.y > AT.y - 150.0, "attack: an enemy steps into the way; they fight him where they meet")
	_run_for(b, 20.0)
	_no_idle(b, "attack")
	_done(fb)

	# 3. Withdraw: pulling back out of a fight, an enemy rides into the way back; they fight him
	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "infantry", 1200, 8, AT, UP)
	var f = _unit(b, 1, "infantry", 1200, 8, Vector2.ZERO, 0.0)
	_facing(a, f)
	b.begin_fight(a, f)
	_run_for(b, 5.0)
	_move(b, a, AT + Vector2(0, 200), UP)
	var was_withdrawing: bool = a.withdrawing
	e = _unit(b, 1, "light_cav", 500, 4, AT + Vector2(0, 400), UP)
	_move(b, e, AT + Vector2(0, 100), UP, true)
	met = _until(b, 180.0, func(): return e in a.engaged and not a.has_move)
	_check(was_withdrawing and met and not a.withdrawing and a.state == "fighting", "withdraw: an enemy in the way back ends the withdrawal; they fight there")
	_run_for(b, 20.0)
	_no_idle(b, "withdraw")
	_done(fb)

	# 4. Feigned retreat: riders galloping back meet an enemy riding into their way; the retreat
	# ends, they fight him, and stay turned about (their backs to the men who were chasing them)
	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "light_cav", 500, 4, AT, UP)
	f = _unit(b, 1, "infantry", 1200, 8, Vector2.ZERO, 0.0)
	_facing(a, f)
	f.pos += a.facing() * 30.0   # (standing off: 500 light riders broke against these foot in 5 s)
	_order(b, a, {"kind": "feign", "pos": AT + Vector2(0, 300)})
	var feigning: bool = a.feign
	e = _unit(b, 1, "light_cav", 500, 4, AT + Vector2(0, 230), UP)
	_move(b, e, AT + Vector2(0, 180), UP, true)
	met = _until(b, 120.0, func(): return e in a.engaged and not a.feign)
	_check(feigning and met and a.turn > 0.5 and a.state == "fighting", "feigned retreat: an enemy in the way back ends it; they fight him, turned about")
	_run_for(b, 20.0)
	_no_idle(b, "feigned retreat")
	_done(fb)

	# 5. Backstep U: the foot stepping back meet an enemy behind; the backstep ends, they fight
	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "infantry", 1200, 8, AT, UP)
	_order(b, a, {"kind": "backstep", "pos": AT + Vector2(0, 60)})
	var stepping: bool = a.feign
	e = _unit(b, 1, "light_cav", 500, 4, AT + Vector2(0, 300), UP)
	_move(b, e, AT + Vector2(0, 35), UP, true)
	met = _until(b, 180.0, func(): return e in a.engaged and not a.feign)
	_check(stepping and met and a.state == "fighting", "backstep U: an enemy behind in the way ends it; they fight him")
	_run_for(b, 20.0)
	_no_idle(b, "backstep U")
	_done(fb)

	# 6. Side: marching past an enemy standing at the side of the way (no order, his flank to the
	# path): it does not stop them, and they reach the place
	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "infantry", 1200, 8, AT, UP)
	e = _unit(b, 1, "infantry", 1200, 8, Vector2.ZERO, LEFT)
	e.pos = AT + Vector2(a.width() * 0.5 + e.depth() * 0.5 + 1.0, -120)
	_move(b, a, AT + Vector2(0, -250), UP)
	var there := _until(b, 400.0, func(): return not a.has_move)
	_check(there and a.pos.distance_to(AT + Vector2(0, -250)) < 1.0, "side: an enemy beside the way does not stop the march (%.0f m short)" % a.pos.distance_to(AT + Vector2(0, -250)))
	_no_idle(b, "side")
	_done(fb)

	# 7. Rear: riders sent at a marching line strike its rear; the line carries on with its order
	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "infantry", 1200, 8, AT, UP)
	e = _unit(b, 1, "light_cav", 500, 4, AT + Vector2(0, 80), UP)
	_move(b, a, AT + Vector2(0, -300), UP)
	_order(b, e, {"kind": "attack", "target": a.id, "fast": true})
	met = _until(b, 120.0, func(): return e in a.engaged)
	var y0: float = a.pos.y
	_run_for(b, 20.0)
	# (13 Dec 2026: riders on a back now kill in seconds; a charge this big puts the line past its
	# danger mark and it breaks, as it should: either way it never stops to turn and fight them)
	var broke: bool = a.state == "routing"   # (its bar then falls again, the riders no longer on it)
	_check(met and (a.pos.y < y0 - 5.0 or broke), "rear: struck from behind, they carry on with the move, or break (%.1f m in 20 s, %s, bar %d%%)" % [y0 - a.pos.y, a.state, roundi(a.bar * 100.0)])
	_no_idle(b, "rear")
	_done(fb)

	# 8. Route column: riders riding a route meet an enemy riding into it; they form line and fight
	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "mobile", 1000, 4, AT, UP)
	_order(b, a, {"kind": "route", "path": [AT + Vector2(0, -20), AT + Vector2(0, -400)]})
	var col: bool = a.col
	e = _unit(b, 1, "infantry", 1200, 8, AT + Vector2(80, -200), LEFT)
	_move(b, e, AT + Vector2(0, -200), DOWN, true)
	met = _until(b, 180.0, func(): return e in a.engaged and a.state == "fighting")
	_check(col and met, "route: an enemy in the column's way; they form line and fight him")
	_run_for(b, 20.0)
	_no_idle(b, "route")
	_done(fb)

	# 9. Join: riders riding to join a friend meet an enemy in the way; they fight him
	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "mobile", 300, 4, AT, UP)
	var j = _unit(b, 0, "mobile", 700, 4, AT + Vector2(0, -300), UP)
	_order(b, a, {"kind": "join", "with": j.id})
	var joining: bool = a.join_with == j
	e = _unit(b, 1, "infantry", 1200, 8, AT + Vector2(80, -130), LEFT)
	_move(b, e, AT + Vector2(0, -130), DOWN, true)
	met = _until(b, 180.0, func(): return e in a.engaged and a.state == "fighting")
	_check(joining and met, "join: an enemy in the way; they fight him")
	_run_for(b, 20.0)
	_no_idle(b, "join")
	_done(fb)

	# 10. Open ground for a feigned retreat (11 Dec 2026): no enemy may be able to get into the
	# riders' way before they are past; a friend only may not stand in it
	var room := func(where: String) -> bool:
		var fb2: Array = await _battle()
		var b2 = fb2[1]
		var r = _unit(b2, 0, "mobile", 1000, 4, AT, UP)
		var half: float = r.width() * 0.5
		match where:
			"foot_far":     _unit(b2, 1, "infantry", 1200, 8, AT + Vector2(half + 80.0 + 75.0, 150), UP)
			"foot_at_place": _unit(b2, 1, "infantry", 1200, 8, AT + Vector2(half + 10.0 + 75.0, 300), UP)
			"riders_side":  _unit(b2, 1, "light_cav", 500, 4, AT + Vector2(half + 150.0 + 60.0, 150), UP)
			"friend_in_way": _unit(b2, 0, "infantry", 1200, 8, AT + Vector2(0, 200), UP)
			"friend_beside": _unit(b2, 0, "infantry", 1200, 8, AT + Vector2(half + 1.0 + 75.0, 0), UP)
			"fighting":
				var g = _unit(b2, 1, "infantry", 300, 8, Vector2.ZERO, 0.0)
				_facing(r, g)
				b2.begin_fight(r, g)
		_order(b2, r, {"kind": "feign", "pos": AT + Vector2(0, 300)})
		var went: bool = r.feign
		_done(fb2)
		return went
	_check(await room.call("foot_far"), "open ground: foot standing 80 m beside the way can't get there first; the feign goes")
	_check(not await room.call("foot_at_place"), "open ground: foot standing 10 m beside the place could; the feign is refused")
	_check(not await room.call("riders_side"), "open ground: enemy riders 150 m beside the way could cut them off; refused")
	_check(not await room.call("friend_in_way"), "open ground: a friend standing in the way back; refused")
	_check(await room.call("friend_beside"), "open ground: a friend standing beside them where they start; the feign goes")
	_check(await room.call("fighting"), "open ground: the enemy they are fighting is not counted (he chases them); the feign goes")

	print("ALL PASS" if fails == 0 else "%d FAILED" % fails)
	quit(1 if fails > 0 else 0)
