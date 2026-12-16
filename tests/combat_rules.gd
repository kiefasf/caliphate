extends SceneTree
## Checks the combat maths (Game Design, section 8) against the worked examples there.
## Run: --headless --path . --script res://tests/combat_rules.gd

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


func _run() -> void:
	# 1. Two equal groups of 1,000 (100 wide) face to face: 30 men each in 30 minutes, 100 front men
	#    at 0.01 a minute, without a break (the rests struck 13 Dec 2026, 8.4).
	var fb: Array = await _battle()
	var b = fb[1]
	var a = _unit(b, 0, "infantry", 1000, 10, AT, UP)
	var e = _unit(b, 1, "infantry", 1000, 10, Vector2.ZERO, DOWN)
	_facing(b, a, e)
	_run_for(b, SETTLE)
	var t: Dictionary = _touch(a, e)
	_check(t.get("edge") == "front" and t.get("foe_edge") == "front", "face to face: both touch front to front (%s, %s)" % [t.get("edge"), t.get("foe_edge")])
	_check(absf(float(t.get("foe_men", 0)) - 100.0) < 0.01, "face to face: 100 enemy men touching (%.1f): every front man body to body with one of ours" % float(t.get("foe_men", 0)))
	_run_for(b, 15.0 * 60.0 - b.time - 1.0)
	var at15: float = 1000.0 - a.men
	_check(absf(at15 - 15.0) < 0.15, "after 15 minutes each has lost 15 (%.2f)" % at15)
	_run_for(b, 30.0 * 60.0 - b.time)
	var lost: float = 1000.0 - a.men
	_check(absf(lost - 30.0) < 0.6 and absf((1000.0 - e.men) - lost) < 0.5, "after 30 minutes each has lost 30, fighting without a break, within half a man of each other (%.3f and %.3f)" % [lost, 1000.0 - e.men])
	_check(absf(a.dead - lost / 3.0) < 0.01, "a third of them dead in a frontal fight (%.2f dead, %.2f wounded)" % [a.dead, a.wounded])
	var gap: float = a.pos.distance_to(e.pos) - (a.depth() + e.depth()) / 2.0
	_check(gap < 1.2, "they never step apart: still front to front at 30 minutes (%.2f m apart)" % gap)
	_done(fb)

	# 2. The example in 8.5: Infantry 1 (1,000) fights 1,000 face to face; 250 riders hit its
	#    rear; about 105 touch the rear edge (the riders stand in irregular bands, 6.5). Its danger
	#    bar jumps past the mark and it falls back at once, out through an open side, since the
	#    riders stand behind it.
	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "infantry", 1000, 10, AT, UP)
	e = _unit(b, 1, "infantry", 1000, 10, Vector2.ZERO, DOWN)
	_facing(b, a, e)
	var r = _unit(b, 1, "mobile", 250, 2, Vector2.ZERO, UP)
	r.pos = a.pos - Vector2.from_angle(a.angle) * (a.depth() / 2.0 + r.depth() / 2.0 + 1.0)
	b.begin_fight(a, r)   # (riders who rode in on it: the fight under way, on purpose, 3.4c)
	while a.state != "routing" and b.time < SETTLE:
		b._step()
	var rear_n := 0.0
	var side_n := 0.0
	for x in a.touches:
		if x["foe"] == r:
			rear_n += float(x["foe_men"]) if x["edge"] == "rear" else 0.0
			side_n += float(x["foe_men"]) if x["edge"] == "side" else 0.0
	_check(rear_n > 0.0, "riders behind it strike its rear (%.0f, and %.0f round its corners on a side)" % [rear_n, side_n])
	# riders ride up wherever there is room: no more than its rear rank holds, one to a pace
	# (13 Dec 2026: riders on a back now kill in seconds, so it falls back as the first of them strike,
	# before the rest have ridden up into the gaps)
	_check(rear_n <= 100.0, "%.0f riders strike its 100 m rear: no more than one a pace" % rear_n)
	_check(a.trapped, "a group hit in the rear is trapped")
	# its bar: each enemy man touching it at the bar's forecast rate for his edge (13 Dec 2026: front 0.01,
	# a horseman behind 0.65, on a side 0.35 or 0.50 by which side), over the bar.s 15 minutes
	var front_n: float = float(_touch(a, e).get("foe_men", 0))
	var coming := 0.0
	for x in a.touches:
		coming += float(x["foe_men"]) * b._kill(a, b._edge_for(a, x["edge"]), true, x["foe"], true) * Rules.BAR_HORIZON / 60.0
	var want_bar: float = (1000.0 - a.men + minf(coming, a.men)) / 1000.0
	_check(absf(a.bar - want_bar) < 0.002 and a.bar >= Rules.BAR_BACK * 0.75, "its danger bar: %.1f%% (%.0f front men x %s and %.0f riders x %s behind for %d min: %.1f%%)" % [100.0 * a.bar, front_n, str(Rules.BAR_RATE["front"]), rear_n, str(Rules.BAR_REAR["rider"]), roundi(Rules.BAR_HORIZON / 60.0), 100.0 * want_bar])
	while a.state != "routing" and b.time < 30.0:
		b._step()
	_check(a.state == "routing" and not a.fleeing, "past the %d%% mark it falls back at once (it doesn't flee)" % roundi(100.0 * Rules.BAR_BACK))
	# (11 Dec 2026: each man runs for the nearest gap a man fits through: between the riders'
	# bands (6.5) or round them; the map of the way out shuts every square a rider stands on)
	var way_o: Vector2 = (a.run_out - a.run_from).normalized() if a.run_out != Vector2.INF else Vector2.ZERO
	_check(way_o != Vector2.ZERO and a.run_to != Vector2.INF, "riders behind it: it falls back by the nearest gap a man fits through, between their bands or round them (the way out comes out %.0f degrees off its facing)" % rad_to_deg(absf(way_o.angle_to(a.facing()))))
	_check(r.men == 250.0, "the riders lose nobody: the infantry face the other way")
	_done(fb)

	# 3. Riders hitting a side: the side edge is the end man of each rank. (16 Dec 2026: a line struck first on its end turns
	#    to face him; so, as a commander would, they charge the end of a line already fighting to its front.)
	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "infantry", 1000, 10, AT, UP)
	e = _unit(b, 1, "infantry", 1000, 10, Vector2.ZERO, DOWN)
	_facing(b, a, e)
	_run_for(b, 1.0)
	r = _unit(b, 1, "mobile", 250, 2, Vector2.ZERO, PI)   # facing west, at a's east end
	r.pos = a.pos + Vector2(a.width() / 2.0 + r.depth() / 2.0 + 1.0, 0.0)
	b.begin_fight(a, r)   # (riders who rode in on it: the fight under way, on purpose, 3.4c)
	_run_for(b, SETTLE)
	t = _touch(a, r)
	_check(t.get("edge") == "side", "riders at its end touch its side (%s)" % t.get("edge"))
	_check(_sum(r, a).x <= 10.0, "of its men on that side only those with a rider before them strike back (%.0f: the corner men; the rest face the front)" % _sum(r, a).x)
	var on_side: float = _sum(a, r).x
	# (13 Dec 2026: its end men now fall in seconds, so for a moment riders at the corners strike its
	# front and back edges instead: how many are on the side comes and goes)
	_check(on_side >= 3.0 and on_side <= a.depth() / 0.6 + 1.0, "%.0f riders strike its %.0f m side (no more than fit along it, a horse 0.6 m wide)" % [on_side, a.depth()])
	var m0: float = a.men
	var struck := 0.0
	var killing := 0.0   # (each blow at its edge's rate: a rider round its corner strikes its front)
	for i in 600:
		b._step()
		struck += _sum(a, r).x
		for x in a.touches:
			if x["foe"] == r or x["foe"] == e:   # (and the 1,000 at its front, at the front rate)
				killing += float(x["foe_men"]) * b._kill(a, b._edge_for(a, x["edge"]), true, r)   # (the rate with the pressure on its men, 3.4d; a horseman's, by which side, 13 Dec 2026)
	_check(absf((m0 - a.men) - killing / 600.0) < 0.02 * maxf(1.0, (m0 - a.men) / 10.0), "it loses %.2f a minute (%.1f riders on average and the 100 at its front, each at his edge's rate: %.2f)" % [m0 - a.men, struck / 600.0, killing / 600.0])
	_done(fb)

	# 4. Pushing (PUSH, 7.3, 15 Dec 2026): the 1,500, 15 deep on the same 100 m front as the 1,000, set to PUSH. They
	#    step a rank in, and shove him a rank back, for every rank of his 100 files they cut down at the front, and
	#    only then: a whole number of ranks (1.5 m each), and they follow.
	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "infantry", 1500, 15, AT, UP)
	e = _unit(b, 1, "infantry", 1000, 10, Vector2.ZERO, DOWN)
	_facing(b, a, e)
	a.stance = "push"
	a.force = 1.0
	var e0: Vector2 = e.pos
	var a0: Vector2 = a.pos
	var men0: float = e.men
	_run_for(b, 5.0 * 60.0)
	var pushed: float = e.pos.distance_to(e0)
	var ranks: float = pushed / b.rank_step(e)
	_check(absf(ranks - roundf(ranks)) < 0.15 and roundf(ranks) <= floorf((men0 - e.men) / 100.0 + 0.001), "the 1,000 are pushed back %.1f m in 5 minutes: %d whole ranks for the %.1f of his men cut down (100 a rank)" % [pushed, roundi(ranks), men0 - e.men])
	_check(absf(a.pos.distance_to(a0) - pushed) < 1.2, "the 1,500 follow them (%.1f m)" % a.pos.distance_to(a0))
	_done(fb)

	# 5. Equal numbers: nobody is pushed.
	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "infantry", 1000, 10, AT, UP)
	e = _unit(b, 1, "infantry", 1000, 10, Vector2.ZERO, DOWN)
	_facing(b, a, e)
	e0 = e.pos
	_run_for(b, 5.0 * 60.0)
	_check(e.pos.distance_to(e0) < 0.05, "equal numbers: nobody moves (%.3f m)" % e.pos.distance_to(e0))
	_done(fb)

	# 6. Ringed (11 Dec 2026: each man runs for the nearest gap a man fits through; with none at
	#    all, they stand). (a) The riders behind are narrower than the block: a gap at each rear
	#    corner. Past the mark it falls back out through one, not ahead through the enemy.
	#    (b) The riders as wide as the whole ring: shut. It stands past both marks.
	for shut in [false, true]:
		fb = await _battle()
		b = fb[1]
		a = _unit(b, 0, "infantry", 1000, 10, AT, UP)
		e = _unit(b, 1, "infantry", 1000, 10, Vector2.ZERO, DOWN)
		_facing(b, a, e)
		r = _unit(b, 1, "infantry" if shut else "mobile", 1000 if shut else 300, 10 if shut else 3, Vector2.ZERO, UP)   # (shut: foot behind, in close ranks; riders stand in bands with gaps, 6.5)
		if shut:
			while r.width() < a.width() + 2.0 * 16.0 + 2.0:
				r.wide = (r.wide if r.wide > 0 else 100) + 2
		r.pos = a.pos - Vector2.from_angle(a.angle) * (a.depth() / 2.0 + r.depth() / 2.0 + 1.0)
		b.begin_fight(a, r)   # (riders who rode in on it: the fight under way, on purpose, 3.4c)
		for s in [-1.0, 1.0]:
			var f = _unit(b, 1, "infantry", 300, 10, Vector2.ZERO, PI if s > 0.0 else 0.0)
			f.pos = a.pos + Vector2(s * (a.width() / 2.0 + f.depth() / 2.0 + 0.5), 0.0)
			if shut:
				while f.width() < a.depth() + e.depth() + 2.0:
					f.wide = (f.wide if f.wide > 0 else 30) + 1
				f.pos = a.pos + Vector2(s * (a.width() / 2.0 + f.depth() / 2.0 + 0.5), -e.depth() / 2.0)
			b.begin_fight(a, f)
			if not shut:   # (shut: they stand where they shut it; on the attack they move and open a corner)
				b.command({"kind": "attack", "unit": f.id, "target": a.id, "fast": false})   # they keep pressing in as its line shrinks
		var peak := 0.0
		var stood := 0.0   # (seconds past the mark, standing)
		# (13 Dec 2026: ringed by men killing in seconds it is past both marks at once; it must stand)
		var limit: float = 20.0 if shut else 60.0
		while b.time < limit and a.state != "routing" and a.state != "gone":
			b._step()
			peak = maxf(peak, a.bar)
			if a.bar >= Rules.BAR_BACK and a.state != "routing":
				stood += Rules.STEP
		if not shut:
			var way6: Vector2 = (a.run_out - a.run_from).normalized() if a.run_out != Vector2.INF else Vector2.ZERO
			_check(a.state == "routing" and not a.fleeing and way6.dot(a.facing()) < 0.0, "a gap at its rear corners: past the %d%% mark it falls back out through one, not ahead through the enemy (%s; the way out comes out %.0f degrees off its facing)" % [roundi(100.0 * Rules.BAR_BACK), a.state, rad_to_deg(absf(way6.angle_to(a.facing())))])
		else:
			# (it breaks only once the ring opens: as men fall the ring's men shift, and a gap a man
			# fits through is a way out, 11 Dec 2026)
			_check(stood >= 15.0 and (a.state != "routing" or a.run_out != Vector2.INF), "ringed with no gap: past the %d%% mark it stands while the ring is shut (%.0f s past it; %s at %.1f%%, %s in)" % [roundi(100.0 * Rules.BAR_BACK), stood, a.state, 100.0 * peak, Rules.time_text(b.time)])
		_done(fb)

	# 6b. A new fight counts afresh: re-formed after falling back, its count starts from the men
	#     it has then.
	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "infantry", 1000, 10, AT, UP)
	b.camp_front[0] = AT + Vector2(0, 5000)
	b.camp_back[0] = Vector2.DOWN
	a.men = 900.0
	a.fight_n0 = 1000.0
	b._start_rout(a, "test")
	while a.state == "routing" and b.time < 600.0:
		b._step()
	e = _unit(b, 1, "infantry", 1000, 10, Vector2.ZERO, DOWN)
	_facing(b, a, e)
	b._step()
	b._step()
	_check(absf(a.fight_n0 - a.men) < 0.1 and a.bar < 0.05, "re-formed and struck again: the new fight counts from %d men (bar %.1f%%)" % [int(a.fight_n0), 100.0 * a.bar])
	_done(fb)

	# 7. Chasing: riders behind running men cut them down at 0.3 each a minute.
	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "infantry", 1000, 10, AT, DOWN)   # running south, away from the riders
	r = _unit(b, 1, "mobile", 250, 2, Vector2.ZERO, DOWN)
	r.pos = a.pos - Vector2.from_angle(a.angle) * (a.depth() / 2.0 + r.depth() / 2.0 + 1.0)
	b.begin_fight(a, r)   # (riders who rode in on it: the fight under way, on purpose, 3.4c)
	b.running_rules = false   # (settling: the riders would break it in 2 s)
	_run_for(b, SETTLE)
	a.state = "routing"
	a.run_stop = true   # (standing: only the chasing rate is checked here)
	m0 = a.men
	b._step()
	var on_them: float = _sum(a, r).x
	var want: float = on_them * Rules.KILL_CHASE_RIDER * Rules.STEP / 60.0
	_check(absf((m0 - a.men) - want) < 1e-6 and want > 0.0, "running men lose %.4f in one step (%.1f riders x 0.3 a minute)" % [m0 - a.men, on_them])
	_done(fb)

	# 8. Running back (8.6): a bowshot back, then they stop and re-form; on while the enemy is on
	# their heels, at most two bowshots; never past their camp.
	fb = await _battle()
	b = fb[1]
	a = _unit(b, 0, "infantry", 1000, 10, AT, DOWN)
	e = _unit(b, 1, "infantry", 1000, 10, AT + Vector2(0, -1000), DOWN)
	b.camp_front[0] = AT + Vector2(0, 5000)
	b.camp_back[0] = Vector2.DOWN
	b._start_rout(a, "test")
	while not a.run_stop and b.time < 600.0:
		b._step()
	var ran: float = a.pos.distance_to(a.run_from)
	_check(absf(ran - Rules.RUN_BACK) < 1.0, "running men stop %.0f m back (a bowshot, %.0f m)" % [ran, Rules.RUN_BACK])
	_run_for(b, Rules.REFORM_TIME - 1.0)
	var still_running: bool = a.state == "routing"
	_run_for(b, 2.0)
	_check(still_running and a.state == "idle", "then re-form in %s and take orders again" % Rules.time_text(Rules.REFORM_TIME))
	# an enemy on their heels: on to two bowshots
	a.state = "idle"
	e.pos = a.pos + Vector2(0, -(a.depth() + e.depth()) * 0.5 - 10.0)
	b._start_rout(a, "test")
	while not a.run_stop and b.time < 1200.0:
		e.pos = a.pos + Vector2(0, -(a.depth() + e.depth()) * 0.5 - 10.0)   # (kept on their heels)
		b._step()
	ran = a.pos.distance_to(a.run_from)
	_check(absf(ran - Rules.RUN_BACK_MAX) < 1.0, "chased, they run on to %.0f m (two bowshots, %.0f m)" % [ran, Rules.RUN_BACK_MAX])
	# their camp 100 m behind: they stop at its front
	a.state = "idle"
	e.pos = AT + Vector2(0, -3000)
	b.camp_front[0] = a.pos + Vector2(0, 100.0 + a.depth() * 0.5)
	b._start_rout(a, "test")
	while not a.run_stop and b.time < 1800.0:
		b._step()
	ran = a.pos.distance_to(a.run_from)
	_check(ran > 99.0 and ran < 102.0, "their camp 100 m behind: they stop at it, %.0f m back" % ran)
	_done(fb)

	# 9. Arrows (9.2): 100 archers at 100 m shoot 7 minutes at riders facing them: 7 of their 15
	#    minutes of arrows used (shooting into a box over them); the riders hit twice as often as foot, their shields counting from
	#    the front (x0.25 straight, x0.10 lobbed), x1.6 for 10 deep.
	fb = await _battle()
	b = fb[1]
	var arch = _unit(b, 0, "archers", 100, 4, AT, UP)
	e = _unit(b, 1, "mobile", 1000, 10, Vector2.ZERO, DOWN)
	e.pos = arch.pos + Vector2(0, -(arch.depth() / 2.0 + 100.0 + e.depth() / 2.0))
	var bw: float = e.width() + 4.0
	var bd: float = e.depth() + 4.0
	b.command({"kind": "fire_box", "unit": arch.id, "pos": e.pos, "angle": arch.angle, "w": bw, "d": bd})   # (over the whole of them: archers shoot only into a box)
	while arch.fire_box.is_empty():
		b._step()
	var ammo0: float = arch.ammo
	_run_for(b, 7.0 * 60.0)
	var rider_c: float = (0.75 * 0.005 * 0.25 + 0.25 * 0.0025 * 0.1) * 2.0 * minf(2.0, 0.6 + 0.1 * e.ranks) * minf(1.0, 600.0 / (bw * bd))
	_check(absf(arch.ammo - (ammo0 - 7.0)) < 0.01 and absf((1000.0 - e.men) - 100.0 * 6.0 * 7.0 * rider_c) < 0.2, "100 archers at 100 m, a box over the riders, 7 minutes: %s of arrows left (7 used), %.1f riders put out (by hand %.1f, the box thinning the arrows)" % [Rules.mm_ss(arch.ammo), 1000.0 - e.men, 100.0 * 6.0 * 7.0 * rider_c])
	_done(fb)

	# 10. The battle ends only when every group of one side is running (your decision).
	fb = await _battle()
	b = fb[1]
	b.victory_rules = true
	var p1 = _unit(b, 0, "infantry", 1000, 10, AT, UP)
	var q1 = _unit(b, 1, "infantry", 1000, 10, AT + Vector2(0, -2000), DOWN)
	var q2 = _unit(b, 1, "infantry", 1000, 10, AT + Vector2(400, -2000), DOWN)
	q1.state = "routing"
	q1.can_rally = false
	b._step()
	var one_left: bool = b.winner == -1
	q2.state = "routing"
	q2.can_rally = false
	b._step()
	_check(one_left and b.winner == 0, "one enemy group still standing: the battle goes on; all running: it ends")
	_done(fb)

	print("ALL PASS" if fails == 0 else "%d FAILED" % fails)
	quit()
