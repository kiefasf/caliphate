extends SceneTree
## Game Design 3.4d (11 Dec 2026): the pressure on men (N) in each kind of moment, to set where crushing begins.
## mark. Squeeze (decided 8 Dec 2026) = the shoves on a man added up, minus how far they moved him;
## his own step never counts. Each case is set up by hand on an empty field and run for a minute
## after contact; every man of our group is read every step.
## Run: --headless --path . --script res://tests/squeeze_measure.gd

const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Rules = preload("res://scripts/rules/rules.gd")
const Unit = preload("res://scripts/battle/unit.gd")
const UnitTypes = preload("res://scripts/battle/unit_types.gd")

const UP := -PI / 2.0
const DOWN := PI / 2.0
const AT := Vector2(4000, 2600)


func _initialize() -> void:
	_run.call_deferred()
	create_timer(900.0).timeout.connect(func():
		print("FAIL: gave up")
		quit(1))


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
	b.running_rules = false   # measure the press, not the running
	return [field, b]


func _unit(b, side: int, type: String, men: int, ranks: int, pos: Vector2, angle: float):
	var u = Unit.new()
	u.setup(b.units.size(), side, type, "%s %d" % [type, b.units.size()], UnitTypes.TYPES, float(men) / float(UnitTypes.TYPES[type]["men"]))
	u.ranks = ranks
	u.pos = pos
	u.angle = angle
	b.units.append(u)
	return u


func _facing(a, other, gap := 0.05) -> void:
	other.pos = a.pos + Vector2.from_angle(a.angle) * (a.depth() / 2.0 + other.depth() / 2.0 + gap)
	other.angle = a.angle + PI


## Squeeze of every man of u, every step for `secs` (after `settle` seconds): cm per step.
func _measure(b, u, settle := 5.0, secs := 60.0) -> PackedFloat32Array:
	var end: float = b.time + settle
	while b.time < end - 0.0001:
		b._step()
	var all := PackedFloat32Array()
	end = b.time + secs
	while b.time < end - 0.0001:
		b._step()
		if u.state == "gone":
			break
		for q in b.bodies.crowd.pressure(u.id):
			all.append(q)
	return all


func _report(name: String, v: PackedFloat32Array) -> void:
	var s := Array(v)
	s.sort()
	var n := s.size()
	if n == 0:
		print("%-44s no men" % name)
		return
	var some := 0
	for x in s:
		if x > 0.001:
			some += 1
	var at := func(p: float) -> float: return s[mini(int(p * n), n - 1)]
	print("%-44s pressed at all %5.1f%%   median %.3f   1 in 10 %.3f   1 in 100 %.3f   1 in 1000 %.3f   most %.3f   (N)" % [name, 100.0 * some / n, at.call(0.5), at.call(0.9), at.call(0.99), at.call(0.999), s[n - 1]])


func _done(fb: Array) -> void:
	fb[1].free()
	fb[0].free()


func _run() -> void:
	print("pressure: the forces on a man that cancel, in newtons (3.4d)")
	var fb: Array
	var b
	var a
	var e

	# 1. standing alone: nothing should squeeze anyone
	fb = await _battle(); b = fb[1]
	a = _unit(b, 0, "infantry", 1000, 8, AT, UP)
	_report("foot standing alone", _measure(b, a))
	_done(fb)

	# 2. an ordinary front fight, both pushing
	fb = await _battle(); b = fb[1]
	a = _unit(b, 0, "infantry", 1000, 8, AT, UP)
	e = _unit(b, 1, "infantry", 1000, 8, Vector2.ZERO, DOWN)
	_facing(a, e)
	_report("foot front fight, both push", _measure(b, a))
	_done(fb)

	# 3. ours holding, the enemy pushing
	fb = await _battle(); b = fb[1]
	a = _unit(b, 0, "infantry", 1000, 8, AT, UP)
	e = _unit(b, 1, "infantry", 1000, 8, Vector2.ZERO, DOWN)
	_facing(a, e)
	a.engage = "hold"
	_report("foot front fight, ours hold", _measure(b, a))
	_done(fb)

	# 4. shield wall, the enemy pushing into it
	fb = await _battle(); b = fb[1]
	a = _unit(b, 0, "infantry", 1000, 8, AT, UP)
	b.command({"kind": "shield", "unit": a.id, "on": true})
	for k in int((Rules.ORDER_DELAY + 5.0) / Rules.STEP):
		b._step()
	e = _unit(b, 1, "infantry", 1000, 8, Vector2.ZERO, DOWN)
	_facing(a, e)
	print("    (in shield wall: %s)" % str(a.shield))
	_report("foot in shield wall, the enemy pushing", _measure(b, a))
	_done(fb)

	# 5. a bigger enemy pushing: 1000 against 3000 in the same width, deeper
	fb = await _battle(); b = fb[1]
	a = _unit(b, 0, "infantry", 1000, 8, AT, UP)
	e = _unit(b, 1, "infantry", 3000, 24, Vector2.ZERO, DOWN)
	_facing(a, e)
	_report("foot front fight, 3 to 1 against", _measure(b, a))
	_done(fb)

	# 6. surrounded: front, rear and both sides pressing in
	fb = await _battle(); b = fb[1]
	a = _unit(b, 0, "infantry", 1000, 10, AT, UP)
	e = _unit(b, 1, "infantry", 1000, 10, Vector2.ZERO, DOWN)
	_facing(a, e)
	var r = _unit(b, 1, "infantry", 1000, 10, Vector2.ZERO, UP)
	r.pos = a.pos - Vector2.from_angle(a.angle) * (a.depth() / 2.0 + r.depth() / 2.0 + 0.05)
	for s in [-1.0, 1.0]:
		var f = _unit(b, 1, "infantry", 300, 10, Vector2.ZERO, PI if s > 0.0 else 0.0)
		f.pos = a.pos + Vector2(s * (a.width() / 2.0 + f.depth() / 2.0 + 0.05), 0.0)
		b.command({"kind": "attack", "unit": f.id, "target": a.id, "fast": false})
	b.command({"kind": "attack", "unit": r.id, "target": a.id, "fast": false})
	_report("foot surrounded, pressed on four sides", _measure(b, a, 15.0))
	_done(fb)

	# 7. riders charging foot, and riders against riders
	fb = await _battle(); b = fb[1]
	a = _unit(b, 0, "mobile", 400, 4, AT, UP)
	e = _unit(b, 1, "infantry", 1000, 8, Vector2.ZERO, DOWN)
	_facing(a, e, 30.0)
	b.command({"kind": "attack", "unit": a.id, "target": e.id, "fast": true})
	_report("riders charging into foot", _measure(b, a, 15.0))
	_done(fb)

	fb = await _battle(); b = fb[1]
	a = _unit(b, 0, "mobile", 400, 4, AT, UP)
	e = _unit(b, 1, "mobile", 400, 4, Vector2.ZERO, DOWN)
	_facing(a, e)
	_report("riders against riders", _measure(b, a))
	_done(fb)
	await _gap()
	quit()


## Your case (11 Dec 2026): a group of foot surrounded but for a gap a few men wide breaks and
## runs for it. Every second: men inside, out, dead; the pressure on them.
func _gap() -> void:
	var fb: Array = await _battle()
	var b = fb[1]
	b.running_rules = true
	var a = _unit(b, 0, "infantry", 1200, 8, AT, UP)
	var ring := []
	var e = _unit(b, 1, "infantry", 1200, 8, Vector2.ZERO, DOWN)
	_facing(a, e)
	ring.append(e)
	var r = _unit(b, 1, "infantry", 1200, 8, Vector2.ZERO, UP)
	r.pos = a.pos - Vector2.from_angle(a.angle) * (a.depth() / 2.0 + r.depth() / 2.0 + 0.05)
	ring.append(r)
	var gap := 3.0
	# the left end closed by a group standing across it; the right end too, but for the gap at its front corner
	var l = _unit(b, 1, "infantry", 300, 4, Vector2.ZERO, 0.0)
	l.wide = 12
	l.pos = a.pos + Vector2(-(a.width() / 2.0 + l.depth() / 2.0 + 0.05), 0.0)
	ring.append(l)
	var rr = _unit(b, 1, "infantry", 300, 4, Vector2.ZERO, PI)
	rr.wide = 9
	rr.pos = a.pos + Vector2(a.width() / 2.0 + rr.depth() / 2.0 + 0.05, gap / 2.0)
	ring.append(rr)
	for x in ring:
		b.begin_fight(x, a)
	var t0: float = b.time
	var n0: float = a.men
	var broke_at := -1.0
	var last_print := -10.0
	while b.time < t0 + 900.0 and a.state != "gone":
		b._step()
		if broke_at < 0.0 and a.state == "routing":
			broke_at = b.time
			print("    broke and ran at %.0f s, %d men left" % [b.time - t0, a.count()])
		if b.time - last_print >= 30.0:
			last_print = b.time
			var p: PackedFloat32Array = b.bodies.crowd.pressure(a.id)
			var most := 0.0
			var over := 0
			for q in p:
				most = maxf(most, q)
				if q > 1100.0:
					over += 1
			print("    %4.0f s  %s  men %4d  dead %5.0f  pressure most %6.0f N, men over 1,100 N %d" % [b.time - t0, a.state, a.count(), a.dead, most, over])
	print("gap case: %d of %d men lost in all" % [roundi(n0 - a.men), roundi(n0)])
	_done(fb)
