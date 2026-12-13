extends SceneTree
## Falling back and re-forming (8.6, decided 13 Dec 2026). Found in play: "they fall back and arrange
## themselves but some of them end up staying like this" (men two to a place, gaps beside them). Each
## case checks every group's formation, and that no man ever jumps (6.5: "Is teleportation necessary?").
##  A. Falls back, loses 60 men on the way and 30 re-forming: every place filled, front first; nobody
##     off his place, no hole, within 60 s of the re-forming's end.
##  B. Touched by riders while re-forming: it stops re-forming at once and fights.
##  C. A new order while re-forming: it stops re-forming and carries the order out.
##  D. One of its own groups right behind it: it stops falling back there and re-forms, none of its men
##     inside the other group.
##  E. The edge of the field right behind it: it stops there and re-forms on the field.
## Run: --headless --path . --script res://tests/reform_rules.gd

const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Unit = preload("res://scripts/battle/unit.gd")
const UnitTypes = preload("res://scripts/battle/unit_types.gd")
const Rules = preload("res://scripts/rules/rules.gd")

const AT := Vector2(4000, 2600)
const JUMP_MOST := 0.6   # m in one 0.1 s step for a man on foot: more than a running man covers (2.6 m/s), well short of a jump
const JUMP_RIDER := 2.0  # m for a rider: more than a charge covers (12.5 m/s)

var fails := 0
var b
var field
var _was := {}   # group id -> its men a step before
var worst_jump := 0.0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		fails += 1


func _unit(side: int, type: String, men: int, ranks: int, pos: Vector2, angle: float):
	var u = Unit.new()
	u.setup(b.units.size(), side, type, "%s %d" % [type, b.units.size()], UnitTypes.TYPES, float(men) / float(UnitTypes.TYPES[type]["men"]))
	u.ranks = ranks
	u.pos = pos
	u.angle = angle
	b.units.append(u)
	return u


func _fresh() -> void:
	if b != null:
		b.queue_free()
		await process_frame
	b = BattleScript.new()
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
	_was.clear()


## One step, watching every man of every group for a jump. A man is numbered anew when his group is
## paired with places again, so one that seems to have moved far is looked for among all its men.
func _step() -> void:
	b._step()
	for u in b.units:
		if u.state == "gone" or b.bodies == null:
			continue
		var at: PackedFloat32Array = b.bodies.crowd.bodies(u.id)
		var was = _was.get(u.id)
		_was[u.id] = at
		if was == null or (was as PackedFloat32Array).size() == 0:
			continue
		var w: PackedFloat32Array = was
		var most: float = JUMP_RIDER if u.is_cav() else JUMP_MOST
		var n: int = at.size() / 3
		for i in n:
			var p := Vector2(at[i * 3], at[i * 3 + 1])
			if i * 3 + 1 < w.size() and p.distance_to(Vector2(w[i * 3], w[i * 3 + 1])) <= most:
				continue
			var near := INF
			for k in w.size() / 3:
				near = minf(near, p.distance_to(Vector2(w[k * 3], w[k * 3 + 1])))
			if near > most:
				worst_jump = maxf(worst_jump, near)


func _steps(secs: float) -> void:
	for i in int(round(secs / Rules.STEP)):
		_step()


## Every man of u against his own place: [men off by more than 0.5 m, places with nobody within 0.6 m,
## men, places].
func _places(u) -> Array:
	var at: PackedFloat32Array = b.bodies.crowd.bodies(u.id)
	var n: int = at.size() / 3
	var lp: PackedFloat32Array = b.bodies.local_places(u, n, u.reform_t < 1.0 and u.reform_from > 0)
	var rot: float = u.angle + PI / 2.0
	var off := 0
	var holes := 0
	for i in n:
		var pl: Vector2 = u.pos + Vector2(lp[i * 3], lp[i * 3 + 1]).rotated(rot)
		if Vector2(at[i * 3], at[i * 3 + 1]).distance_to(pl) > 0.5:
			off += 1
		var anyone := false
		for k in n:
			if Vector2(at[k * 3], at[k * 3 + 1]).distance_to(pl) < 0.6:
				anyone = true
				break
		if not anyone:
			holes += 1
	return [off, holes, n, lp.size() / 3]


## Every group's formation: its men against its places, and its ranks as set.
func _formations(what: String, ranks: Dictionary) -> void:
	for u in b.units:
		if u.state == "gone":
			continue
		var p := _places(u)
		print("      %s: %s %s, %d men, %d places, %d off their places, %d holes, ranks %d" % [what, u.name, u.state, p[2], p[3], p[0], p[1], u.ranks])
		_check(p[0] == 0 and p[1] == 0 and p[2] == p[3], "%s: %s in its ranks, every place filled, nobody off his place" % [what, u.name])
		if ranks.has(u.id):
			_check(u.ranks == ranks[u.id], "%s: %s keeps its %d ranks" % [what, u.name, ranks[u.id]])


func _until(cond: Callable, most: float) -> float:
	var t0: float = b.time
	while not cond.call() and b.time - t0 < most:
		_step()
	return b.time - t0


func _run() -> void:
	field = BattlefieldScript.new()
	root.add_child(field)

	# A: falls back, men lost on the way and while re-forming
	await _fresh()
	var foot = _unit(1, "infantry", 1200, 8, AT, PI / 2.0)
	_steps(3.0)
	worst_jump = 0.0
	b._start_rout(foot, "test")
	_steps(20.0)
	b._lose(foot, 60.0, 1.0)
	var t_run: float = _until(func(): return foot.run_stop, 400.0)
	_check(foot.run_stop, "A: stopped to re-form (after %.0f s falling back)" % (t_run + 20.0))
	_steps(10.0)
	b._lose(foot, 30.0, 1.0)
	_until(func(): return foot.state != "routing", 60.0)
	_check(foot.state == "idle", "A: re-formed and takes orders (%s)" % foot.state)
	_steps(60.0)
	_formations("A, 60 s after re-forming", {foot.id: 8})
	_check(worst_jump <= JUMP_MOST, "A: nobody jumped (most a man moved in one step %.2f m)" % worst_jump)

	# B: attacked while re-forming
	await _fresh()
	foot = _unit(1, "infantry", 1200, 8, AT, PI / 2.0)
	_steps(3.0)
	b._start_rout(foot, "test")
	_until(func(): return foot.run_stop, 400.0)
	_steps(5.0)
	var ahead: Vector2 = foot.facing()
	var riders = _unit(0, "infantry", 200, 4, foot.pos + ahead * (foot.depth() * 0.5 + 40.0), (-ahead).angle())   # (a small group of foot at its front)
	_steps(1.0)
	worst_jump = 0.0
	b.command({"kind": "attack", "unit": riders.id, "target": foot.id, "fast": false})
	var t_b: float = _until(func(): return not foot.touches.is_empty(), 60.0)
	_steps(1.0)
	for ev in b.events_for[1]:
		print("      B event: ", ev)
	_check(not foot.touches.is_empty() and foot.state != "routing", "B: touched while re-forming (%.0f s), it stops re-forming and fights at its front (%s)" % [t_b, foot.state])
	_check(worst_jump <= JUMP_MOST, "B: nobody jumped (most %.2f m)" % worst_jump)

	# C: a new order while re-forming
	await _fresh()
	foot = _unit(1, "infantry", 1200, 8, AT, PI / 2.0)
	_steps(3.0)
	b._start_rout(foot, "test")
	_until(func(): return foot.run_stop, 400.0)
	_steps(5.0)
	worst_jump = 0.0
	var from: Vector2 = foot.pos
	b.command({"kind": "move", "unit": foot.id, "pos": foot.pos + foot.facing() * 60.0, "fast": false})
	_steps(20.0)
	_check(foot.state != "routing" and foot.pos.distance_to(from) > 10.0, "C: given a move while re-forming, it stops re-forming and marches (%s, %.0f m on)" % [foot.state, foot.pos.distance_to(from)])
	_until(func(): return foot.state == "idle", 120.0)
	_steps(30.0)
	_formations("C, after the march", {foot.id: 8})
	_check(worst_jump <= JUMP_MOST, "C: nobody jumped (most %.2f m)" % worst_jump)

	# C0: the same march with no falling back before it, to compare
	await _fresh()
	foot = _unit(1, "infantry", 1200, 8, AT, PI / 2.0)
	_steps(3.0)
	b.command({"kind": "move", "unit": foot.id, "pos": foot.pos + foot.facing() * 60.0, "fast": false})
	_steps(20.0)
	_until(func(): return foot.state == "idle", 120.0)
	_steps(30.0)
	_formations("C0, a plain march", {foot.id: 8})

	# D: one of its own groups right behind it
	await _fresh()
	foot = _unit(1, "infantry", 1200, 8, AT, PI / 2.0)
	var behind = _unit(1, "infantry", 1200, 8, AT - Vector2(0, 1).rotated(0.0) * (12.0 + 3.0), PI / 2.0)   # (facing south: behind is north)
	_steps(3.0)
	worst_jump = 0.0
	var start: Vector2 = foot.pos
	b._start_rout(foot, "test")
	var t_d: float = _until(func(): return foot.run_stop or foot.state != "routing", 60.0)
	print("      D: run %.1f m in %.0f s, stopped %s" % [foot.pos.distance_to(start), t_d, foot.run_stop])
	_check(foot.run_stop and t_d < 20.0, "D: way back blocked by its own group, it stops and re-forms (%.0f s)" % t_d)
	_until(func(): return foot.state == "idle", 60.0)
	_steps(40.0)
	var inside := 0
	var at: PackedFloat32Array = b.bodies.crowd.bodies(foot.id)
	for i in at.size() / 3:
		if b._dist_to_block(Vector2(at[i * 3], at[i * 3 + 1]), behind) < 0.01:
			inside += 1
			var lo: Vector2 = (Vector2(at[i * 3], at[i * 3 + 1]) - behind.pos).rotated(-behind.angle)
			print("      D: man %d inside the group behind at (%.2f ahead of its middle, %.2f across); its front edge %.2f, block front %.2f" % [i, lo.x, lo.y, behind.d * 0.5, (foot.pos - behind.pos).rotated(-behind.angle).x - foot.d * 0.5])
	_check(inside == 0, "D: re-formed, none of its men inside the group behind (%d)" % inside)
	_formations("D, re-formed", {foot.id: 8, behind.id: 8})
	_check(worst_jump <= JUMP_MOST, "D: nobody jumped (most %.2f m)" % worst_jump)

	# E: the edge of the field right behind it
	await _fresh()
	foot = _unit(1, "infantry", 1200, 8, Vector2(AT.x, 6.0 + 4.0), PI / 2.0)   # (facing south, its back 4 m from the north edge)
	_steps(3.0)
	worst_jump = 0.0
	b._start_rout(foot, "test")
	var t_e: float = _until(func(): return foot.run_stop or foot.state != "routing", 60.0)
	_check(foot.run_stop and foot.state == "routing", "E: at the edge of the field it stops and re-forms (%.0f s, %s)" % [t_e, foot.state])
	_until(func(): return foot.state == "idle", 60.0)
	_steps(40.0)
	var off_map := 0
	var ae: PackedFloat32Array = b.bodies.crowd.bodies(foot.id)
	for i in ae.size() / 3:
		if not field.in_bounds(Vector2(ae[i * 3], ae[i * 3 + 1])):
			off_map += 1
	_check(off_map == 0 and foot.state == "idle", "E: re-formed on the field, none of its men off it (%d, %s)" % [off_map, foot.state])
	_formations("E, re-formed", {foot.id: 8})
	_check(worst_jump <= JUMP_MOST, "E: nobody jumped (most %.2f m)" % worst_jump)

	print("reform_rules: %d failed" % fails)
	quit(1 if fails > 0 else 0)
