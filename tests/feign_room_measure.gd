extends SceneTree
## Measure (11 Dec 2026): how much open ground a feigned retreat needs. Riders gallop back 300 m
## past a group standing at a clearance c from the edge of their way (beside the way, beside the
## place, beyond the place). For each c: the nearest any rider came to any of its men, whether
## they touched, and how much later they got there than with the field empty.

const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Unit = preload("res://scripts/battle/unit.gd")
const UnitTypes = preload("res://scripts/battle/unit_types.gd")

const UP := -PI / 2.0
const LEFT := PI
const AT := Vector2(4000, 2600)
const RUN := 300.0


func _initialize() -> void:
	_run.call_deferred()
	create_timer(1400.0).timeout.connect(func(): quit(1))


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


func _unit(b, side: int, type: String, men: int, ranks: int, pos: Vector2, angle: float):
	var u = Unit.new()
	u.setup(b.units.size(), side, type, "%s %d" % [type, b.units.size()], UnitTypes.TYPES, float(men) / float(UnitTypes.TYPES[type]["men"]))
	u.ranks = ranks
	u.pos = pos
	u.angle = angle
	b.units.append(u)
	return u


func _nearest(b, u, o) -> float:
	var m: PackedFloat32Array = b.bodies.crowd.bodies(u.id)
	var f: PackedFloat32Array = b.bodies.crowd.bodies(o.id)
	var best := 1e18
	for i in range(0, m.size(), 3):
		var p := Vector2(m[i], m[i + 1])
		if p.distance_squared_to(o.pos) > 400.0 * 400.0:
			continue
		for j in range(0, f.size(), 3):
			best = minf(best, p.distance_squared_to(Vector2(f[j], f[j + 1])))
	return sqrt(best)


## One run: riders of `kind` gallop back RUN m; `where` is "none", "side", "end_side" or
## "beyond"; the other group (enemy or friend) stands c m off the edge of their way.
func _one(kind: String, where: String, c: float, friend: bool) -> Array:
	var fb: Array = await _battle()
	var b = fb[1]
	var a = _unit(b, 0, kind, 500, 4, AT, UP)
	var half: float = a.width() * 0.5
	var o = null
	if where != "none":
		o = _unit(b, 0 if friend else 1, "infantry", 1200, 8, Vector2.ZERO, UP)
		var ow: float = o.width() * 0.5
		var od: float = o.depth() * 0.5
		match where:
			"side":     o.pos = AT + Vector2(half + c + ow, RUN * 0.5)
			"end_side": o.pos = AT + Vector2(half + c + ow, RUN)
			"beyond":   o.pos = AT + Vector2(0, RUN + a.depth() * 0.5 + c + od)
	b.command({"kind": "feign", "unit": a.id, "pos": AT + Vector2(0, RUN)})
	b._step()
	while not a.pending.is_empty():
		b._step()
	var t0: float = b.time
	var near := 1e9
	var touched := false
	var k := 0
	while b.time < t0 + 90.0 and a.feign:
		b._step()
		k += 1
		if o != null:
			if not a.engaged.is_empty() or b.bodies.hits_of(a).has(o.id):
				touched = true
			if k % 5 == 0:
				near = minf(near, _nearest(b, a, o))
	var took: float = b.time - t0
	var off: float = a.pos.distance_to(AT + Vector2(0, RUN))
	fb[1].free()
	fb[0].free()
	return [took, near, touched, off]


func _run() -> void:
	for kind in ["light_cav", "camel"]:
		var free: Array = await _one(kind, "none", 0.0, false)
		print("%s: the field empty, %.1f s to get there" % [kind, free[0]])
		for where in ["side", "end_side", "beyond"]:
			for c in [0.0, 2.0, 5.0, 10.0, 15.0, 20.0, 30.0]:
				var r: Array = await _one(kind, where, c, false)
				print("%s %-8s c=%4.0f m: nearest rider %5.1f m, touched %-5s, %+.1f s late, %.1f m off the place" % [kind, where, c, r[1], r[2], r[0] - free[0], r[3]])
	quit(0)
