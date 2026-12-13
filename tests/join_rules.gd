extends SceneTree
## Joining infantry and archers (Game Design 6.6c, your words 13 Dec 2026): groups of the same kind
## whose ranks touch (2 m at most), or touch one already chosen, become one group in one grid; the
## danger bar and the arrows carried over; the join called off if the groups part, fight, fall
## back or flee before it arrives; a split into four joined back is the group it was. Every group's
## formation is measured in every case that moves.
## Run: --headless --path . --script res://tests/join_rules.gd

const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Unit = preload("res://scripts/battle/unit.gd")
const UnitTypes = preload("res://scripts/battle/unit_types.gd")
const Rules = preload("res://scripts/rules/rules.gd")
const Ride = preload("res://scripts/battle/ride.gd")
const FootSplit = preload("res://scripts/battle/foot_split.gd")
const FootJoin = preload("res://scripts/battle/foot_join.gd")

const UP := -PI / 2.0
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
	b.me = 0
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
	u.lead = b.seat
	b.units.append(u)
	return u


## A group of `men` standing `gap` metres to the right of g (facing up: its right is east).
func _beside(b, g, type: String, men: int, ranks: int, gap: float):
	var x = _unit(b, g.side, type, men, ranks, Vector2.ZERO, g.angle)
	x.pos = g.pos + Vector2(g.width() * 0.5 + gap + x.width() * 0.5, 0.0)
	return x


func _run_for(b, seconds: float) -> void:
	var end: float = b.time + seconds
	while b.time < end - 0.0001:
		b._step()


func _arrive(b, u) -> void:
	var t0: float = b.time
	while (not u.pending.is_empty() or not u.msg_queue.is_empty()) and b.time - t0 < 60.0:
		b._step()


func _said(b, side: int, text: String) -> bool:
	for ev in b.events_for[side]:
		if text in str(ev):
			return true
	return false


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


func _formations(b, label: String, mean_max: float, most_max: float) -> void:
	for u in b.units:
		if u.state == "gone":
			continue
		var o := _off(b, u)
		var g := FootSplit.grid(u)
		print("    %s: %d men, %d files x %d ranks, at (%.1f, %.1f), %s; off its places %.2f m on average, %.2f m at most" % [u.name, u.count(), g.x, g.y, u.pos.x, u.pos.y, u.state, o.x, o.y])
		_check(o.x <= mean_max and o.y <= most_max, "%s: %s keeps its grid (%.2f / %.2f m)" % [label, u.name, o.x, o.y])


func _names(list: Array) -> String:
	return ", ".join(list.map(func(x): return x.name))


func _run() -> void:
	# 1. Three foot groups in a line, 1 m apart; another 3 m off; archers against the first's back
	var fb: Array = await _battle()
	var b = fb[1]
	var a = _unit(b, 0, "infantry", 300, 6, AT, UP)
	var bb = _beside(b, a, "infantry", 300, 6, 1.0)
	var c = _beside(b, bb, "infantry", 240, 6, 1.0)
	var far = _unit(b, 0, "infantry", 300, 6, Vector2.ZERO, UP)
	far.pos = a.pos - Vector2(a.width() * 0.5 + 3.0 + far.width() * 0.5, 0.0)
	var arch = _unit(b, 0, "archers", 200, 4, Vector2.ZERO, UP)
	arch.pos = a.pos + Vector2(0.0, a.depth() * 0.5 + 0.5 + arch.depth() * 0.5)
	b.bodies = BattleScript.Bodies.new(b)
	_run_for(b, 3.0)
	print("1. %s, %s, %s in a line 1 m apart; %s 3 m off; %s against %s's back" % [a.name, bb.name, c.name, far.name, arch.name, a.name])
	var first: Array = FootJoin.choosable(b, a, [])
	_check(first == [bb], "at first only the group touching it can be chosen (%s): not the one 3 m off, not the archers" % _names(first))
	var then: Array = FootJoin.choosable(b, a, [bb])
	_check(then == [c], "with %s chosen, the group touching it can be chosen too (%s)" % [bb.name, _names(then)])
	b.begin_join(a)
	_check(b.joining(), "Choose the groups: the picking begins")
	b.order_mode["chosen"].append(bb)
	b.order_mode["chosen"].append(c)
	b.send_join()
	_check(b.joining() and b.order_on_way(a, "join_foot") == null, "Join groups before Finalize selection sends nothing")
	b.begin_join(a)
	b.order_mode["chosen"].append(bb)
	b.order_mode["chosen"].append(c)
	b.clear_join()
	_check(b.order_mode["chosen"].is_empty(), "Cancel selection clears the groups chosen")
	b.order_mode["chosen"].append(bb)
	b.order_mode["chosen"].append(c)
	b.finalize_join()
	b.send_join()
	_check(not b.joining() and b.order_on_way(a, "join_foot") != null, "Finalize selection, then Join groups: the order goes")
	var men0: float = a.men + bb.men + c.men
	var max0: float = a.max_men + bb.max_men + c.max_men
	_arrive(b, a)
	b._step()
	var bodies_n: int = b.bodies.crowd.bodies(a.id).size() / 3
	_check(a.is_active() and bb.state == "gone" and c.state == "gone" and absf(a.men - men0) < 0.01 and absf(a.max_men - max0) < 0.01, "one group: %s, %.0f of %.0f men (%s and %s gone)" % [a.name, a.men, a.max_men, bb.name, c.name])
	_check(bodies_n == a.count(), "every man has his body in the one group (%d of %d)" % [bodies_n, a.count()])
	_check(far.is_active() and arch.is_active() and far.men == 300.0 and arch.men == 200.0, "the group 3 m off and the archers are untouched")
	var g := FootSplit.grid(a)
	_check(g.x * g.y >= a.count() and g.x >= 140, "one grid: %d files x %d ranks for %d men (their line was %d files)" % [g.x, g.y, a.count(), 50 + 50 + 40])
	_run_for(b, 60.0)
	_formations(b, "a minute after joining", 0.25, 1.2)
	_check(a.state == "idle" and not a.has_move, "they stand where they joined till ordered (%s)" % a.state)
	_done(fb)

	# 2. the danger bar and the arrows carried over
	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "infantry", 300, 6, AT, UP)
	bb = _beside(b, a, "infantry", 300, 6, 0.5)
	var x1 = _unit(b, 0, "archers", 200, 4, AT + Vector2(0, 300), UP)
	var x2 = _beside(b, x1, "archers", 200, 4, 1.0)
	b.bodies = BattleScript.Bodies.new(b)
	_run_for(b, 1.0)
	bb.fight_n0 = 360.0   # (it began its last fight 360 strong: 60 lost)
	b._apply_order(a, {"kind": "join_foot", "unit": a.id, "with": [bb.id], "seq": 99})
	_check(absf(a.fight_n0 - 660.0) < 0.01, "danger bar: the men at the start of their fights added up: %.0f (300 + 360), the 60 lost still lost" % a.fight_n0)
	x1.ammo = 0.0
	x1.ammo_lock = true
	x2.ammo = 15.0
	b._apply_order(x1, {"kind": "join_foot", "unit": x1.id, "with": [x2.id], "seq": 99})
	_check(absf(x1.ammo - 7.5) < 1e-6 and not x1.ammo_lock, "arrows: an empty group joined to a full one of the same size: %s (07:30), and they can shoot" % Rules.mm_ss(x1.ammo))
	var mix = _beside(b, x1, "infantry", 300, 6, 0.5)
	_check(not FootJoin.choosable(b, x1, []).has(mix), "infantry beside archers can't be chosen: never a mixed group")
	_done(fb)

	# 3. greyed out: fighting, falling back, fleeing, a split or join on its way
	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "infantry", 300, 6, AT, UP)
	bb = _beside(b, a, "infantry", 300, 6, 0.5)
	a.state = "routing"
	var w1: String = FootJoin.why_not(b, a)
	a.fleeing = true
	var w2: String = FootJoin.why_not(b, a)
	a.state = "fighting"
	a.fleeing = false
	var w3: String = FootJoin.why_not(b, a)
	a.state = "idle"
	b.command({"kind": "split", "unit": a.id, "parts": [[0, 25, 0, 6], [25, 50, 0, 6]], "grid": [50, 6]})
	var w4: String = FootJoin.why_not(b, a)
	_check(w1 == "falling back" and w2 == "fleeing" and w3 == "fighting" and w4 != "", "Join greyed: \"%s\", \"%s\", \"%s\", \"%s\"" % [w1, w2, w3, w4])
	_check(not FootJoin.choosable(b, bb, []).has(a), "a group with a split on its way can't be chosen either")
	_done(fb)

	# 4. called off on the way: a group moves apart, or is attacked
	for how in ["moves apart", "falls back"]:
		fb = await _battle()
		b = fb[1]
		b.messengers = true
		a = _unit(b, 0, "infantry", 300, 6, AT, UP)
		bb = _beside(b, a, "infantry", 300, 6, 0.5)
		a.gen_back = 300.0
		a.gen_pos = a.pos + Vector2(0, 300)
		b.command({"kind": "join_foot", "unit": a.id, "with": [bb.id]})
		_run_for(b, 2.0)
		if how == "moves apart":
			bb.pos += Vector2(4.0, 0.0)
		else:
			bb.state = "routing"
		_run_for(b, 0.2)
		var off: bool = _said(b, 0, "is called off")
		_run_for(b, 120.0)
		_check(off and bb.is_active() and a.men == 300.0 and bb.men == 300.0, "%s before the messenger arrives: the join is called off at once, both groups as they were" % how)
		_done(fb)

	# 5. a group split into four, joined back: the group it was (your words: "Only men who have died")
	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "infantry", 600, 6, AT, UP)
	b.bodies = BattleScript.Bodies.new(b)
	_run_for(b, 3.0)
	b._apply_order(a, {"kind": "split", "unit": a.id, "parts": [[0, 25, 0, 6], [25, 50, 0, 6], [50, 75, 0, 6], [75, 100, 0, 6]], "grid": [100, 6], "seq": 99})
	var parts: Array = []
	for x in b.units:
		if x != a and x.is_active():
			parts.append(x)
	var fill_ok := true
	for x in [a] + parts:
		fill_ok = fill_ok and absf(x.men - x.max_men) < 0.01
	_check(parts.size() == 3 and fill_ok, "split into four: each part whole on the map (%s)" % ", ".join(([a] + parts).map(func(x): return "%s %.0f of %.0f" % [x.name, x.men, x.max_men])))
	_run_for(b, 3.0)
	var ids: Array = parts.map(func(x): return x.id)
	b._apply_order(a, {"kind": "join_foot", "unit": a.id, "with": ids, "seq": 100})
	_check(a.is_active() and absf(a.men - 600.0) < 0.01 and absf(a.max_men - 600.0) < 0.01 and FootSplit.grid(a).x == 100, "joined back: %s, %.0f of %.0f men, %d files as before" % [a.name, a.men, a.max_men, FootSplit.grid(a).x])
	_run_for(b, 30.0)
	_formations(b, "joined back, 30 s on", 0.25, 1.2)
	_done(fb)

	print("%d FAILED" % fails if fails else "all passed")
	quit()
