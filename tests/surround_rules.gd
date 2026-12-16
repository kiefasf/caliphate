extends SceneTree
## A group surrounded on four sides (playtest note, build 0.2: "one of the side groups' middle moves in 3 m a minute"),
## set up straight in the fight: no enemy man gets in among our men (the grid law: inside our block no deeper than the
## part of our last rank left empty, under one rank, 1.5 m), and our men stay at their places (16 Dec 2026: with nobody
## behind a fallen man, the last of our back rank walked up to 100 m to take his place, and the enemy stepped in).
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


func _inside(b, a, x) -> Array:
	# x's men standing inside a's block, more than 1 m in; and the deepest
	var mm: PackedFloat32Array = b.bodies.men_now(x)
	var n := 0
	var deep := 0.0
	var hw: float = a.width() * 0.5
	var hd: float = a.depth() * 0.5
	for i in mm.size() / 3:
		var l: Vector2 = (Vector2(mm[i * 3], mm[i * 3 + 1]) - a.pos).rotated(-a.angle)
		var inx: float = hd - absf(l.x)
		var iny: float = hw - absf(l.y)
		var into: float = minf(inx, iny)
		if into > 1.0:
			n += 1
		deep = maxf(deep, into)
	return [n, deep]


func _run() -> void:
	var fb = await _battle()
	var b = fb[1]
	var a = _unit(b, 0, "infantry", 1000, 10, AT, UP)
	var e = _unit(b, 1, "infantry", 1000, 10, Vector2.ZERO, DOWN)
	_facing(a, e)
	var r = _unit(b, 1, "infantry", 1000, 10, Vector2.ZERO, UP)
	r.pos = a.pos - Vector2.from_angle(a.angle) * (a.depth() / 2.0 + r.depth() / 2.0 + 0.05)
	var sides := []
	for s in [-1.0, 1.0]:
		var f = _unit(b, 1, "infantry", 300, 10, Vector2.ZERO, PI if s > 0.0 else 0.0)
		f.pos = a.pos + Vector2(s * (a.width() / 2.0 + f.depth() / 2.0 + 0.05), 0.0)
		b.command({"kind": "attack", "unit": f.id, "target": a.id, "fast": false})
		sides.append(f)
	b.command({"kind": "attack", "unit": r.id, "target": a.id, "fast": false})
	b.bodies.place_all()
	var worst := 0.0
	var worst_n := 0
	var worst_off := 0.0
	for q in 4:
		for k in int(15.0 / Rules.STEP):
			b._step()
		var line := "%4.1f min  ours %4.0f men, %4.1f x %4.1f m |" % [b.time / 60.0, a.men, a.width(), a.depth()]
		for x in [e, r] + sides:
			var got: Array = _inside(b, a, x)
			worst = maxf(worst, got[1])
			worst_n = maxi(worst_n, got[0])
			line += "  %s: %d in, deepest %.2f m" % [x.name, got[0], got[1]]
		print(line)
		var pl: PackedFloat32Array = b.bodies.local_places(a, a.count(), false)
		var mm: PackedFloat32Array = b.bodies.men_now(a)
		var off_r := 0.0
		var off_l := 0.0
		for i in a.count():
			var at: Vector2 = a.pos + Vector2(pl[i * 3], pl[i * 3 + 1]).rotated(a.angle + PI / 2.0)
			var dv: Vector2 = Vector2(mm[i * 3], mm[i * 3 + 1]) - at
			if pl[i * 3] > a.width() * 0.5 - 3.0:
				off_r = maxf(off_r, dv.length())
			if pl[i * 3] < -a.width() * 0.5 + 3.0:
				off_l = maxf(off_l, dv.length())
		print("   our end men off their places: right %.2f m, left %.2f m" % [off_r, off_l])
		worst_off = maxf(worst_off, maxf(off_r, off_l))
	print("%s  no enemy man gets in among ours: deepest inside our block %.2f m, under one rank (1.5 m)" % ["PASS" if worst < 1.5 else "FAIL", worst])
	print("%s  our end men stay at their places as men fall: at most %.2f m off (was 78 m)" % ["PASS" if worst_off < 5.0 else "FAIL", worst_off])
	quit()


func _facing(a, other, gap := 0.05) -> void:
	other.pos = a.pos + Vector2.from_angle(a.angle) * (a.depth() / 2.0 + other.depth() / 2.0 + gap)
	other.angle = a.angle + PI
