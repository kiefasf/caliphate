extends SceneTree
## The arrangement orders (Game Design 4.1, 4.3, 4.4):
## 1. A new depth: the files follow from the men, the men walk to their new places in the time
##    of the longest walk, and an arrangement that would run into a neighbour is refused.
## 2. Shield wall: arrows hit a tenth as often; a move is refused until it leaves it.
## 3. Face both ways: an enemy on the rear now meets men who fight back, at front rates.

const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Rules = preload("res://scripts/rules/rules.gd")


func _initialize() -> void:
	_run.call_deferred()


func _make() -> Array:
	var field = BattlefieldScript.new()
	root.add_child(field)
	var battle = BattleScript.new()
	battle.field = field
	battle.messengers = false
	root.add_child(battle)
	await process_frame
	battle.set_process(false)
	battle.start(4242)
	return [field, battle]


func _order(b, o: Dictionary) -> void:
	b.command(o)
	b.advance((Rules.ORDER_DELAY + _said(b)) + 0.2)


## Only these groups stay on the field.
func _only(b, keep: Array) -> void:
	for u in b.units:
		if not (u in keep):
			u.state = "gone"
			u.pos = Vector2(-90000 - u.id * 500, -90000)


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])


func _run() -> void:
	# 1. depth
	var fb: Array = await _make()
	var b = fb[1]
	var u = b.units[2]   # a group in the middle of the line
	var w0: float = u.width()
	var r0: int = u.ranks
	_order(b, {"kind": "arrange", "unit": u.id, "ranks": r0 * 2})
	_check(u.ranks == r0 * 2 and absf(u.width() - w0 * 0.5) <= 1.0, "%d deep instead of %d: %.0f m wide instead of %.0f" % [u.ranks, r0, u.width(), w0])
	var need: float = u.reform_len
	var far := Vector2((w0 - u.width()) * 0.5, u.depth() - Rules.size_of(u.type, u.count(), r0).y).length()
	_check(u.reform_t < 1.0 and absf(need - maxf(far / Rules.walk_speed(u.type), 3.0)) < 0.01, "the men walk to their new places: %.1f s (the longest walk %.1f m at the walk)" % [need, far])
	b.advance(need + 0.2)
	_check(u.reform_t >= 1.0 and u.reform_from == 0, "re-formed after %.1f s" % need)
	var r1: int = u.ranks
	_order(b, {"kind": "arrange", "unit": u.id, "ranks": 1})
	_check(u.ranks == r1, "one rank deep (%.0f m wide) refused: the neighbours are in the way (log: %s)" % [Rules.size_of(u.type, u.count(), 1).x, b.events[-1] if not b.events.is_empty() else "-"])
	b.free()
	fb[0].free()

	# 2. shield wall against arrows
	var lost := []
	var wants := []   # (a minute of arrows by the rules of 9.2, worked out from the chance an arrow then)
	for on in [false, true]:
		fb = await _make()
		b = fb[1]
		var foot = b.units[0]
		var arch = null
		for x in b.units:
			if x.side == 1 and x.type == "archers":
				arch = x
		_only(b, [foot, arch])
		b.ais.clear()
		arch.pos = foot.pos + foot.facing() * (foot.depth() * 0.5 + 100.0)
		arch.angle = foot.angle + PI
		if on:
			_order(b, {"kind": "shield", "unit": foot.id, "on": true})
		var m0: float = foot.men
		# a box dragged over the whole of it (archers shoot only into a box, 13 Dec 2026)
		var bw: float = foot.width() + 4.0
		var bd: float = foot.depth() + 4.0
		b.command({"kind": "fire_box", "unit": arch.id, "pos": foot.pos, "angle": arch.angle, "w": bw, "d": bd})
		while arch.fire_box.is_empty():
			b.advance(Rules.STEP)
		var dense: float = minf(1.0, arch.men * 6.0 / (bw * bd))
		m0 = foot.men
		var an: int = arch.count()
		var straight: float = minf(3.0 * Rules.files_of(an, arch.shape()), an) / an   # (100 m: rows 1-3 straight, the rest lob)
		wants.append(arch.men * 6.0 * (straight * 0.005 * (0.1 if on else 0.25) + (1.0 - straight) * 0.0025 * 0.1) * minf(2.0, 0.6 + 0.1 * foot.ranks) * dense)
		b.advance(60.0)
		lost.append(m0 - foot.men)
		if on:
			var p0: Vector2 = foot.pos
			_order(b, {"kind": "move", "unit": foot.id, "pos": foot.pos - foot.facing() * 50.0, "angle": foot.angle, "fast": false})
			b.advance(10.0)
			_check(foot.pos.distance_to(p0) < 0.01 and not foot.has_move, "in shield wall a move is refused (log: %s)" % b.events[-1])
			b.command({"kind": "stop_fire", "unit": arch.id})
			_order(b, {"kind": "shield", "unit": foot.id, "on": false})
			_order(b, {"kind": "move", "unit": foot.id, "pos": foot.pos - foot.facing() * 50.0, "angle": foot.angle, "fast": false})
			b.advance(Rules.COVER_QUIET + 10.0)
			_check(foot.pos.distance_to(p0) > 1.0, "out of it, once the arrows stop, it moves (%.1f m)" % foot.pos.distance_to(p0))
		b.free()
		fb[0].free()
	_check(absf(lost[1] - wants[1]) < wants[1] * 0.01, "a minute of arrows in shield wall, 100 m off: %.2f men lost (x0.1 straight and lobbed, by hand: %.2f)" % [lost[1], wants[1]])
	_check(absf(lost[0] - wants[0]) < wants[0] * 0.01, "without the order their own shields count from the front (9.2): %.2f lost (x0.25 straight, x0.10 lobbed, by hand: %.2f)" % [lost[0], wants[0]])

	# 3. an enemy on the rear, without and with facing both ways
	var res := []
	for on in [false, true]:
		fb = await _make()
		b = fb[1]
		var foot = b.units[0]
		var foe = null
		for x in b.units:
			if x.side == 1 and x.type == "infantry":
				foe = x
				break
		_only(b, [foot, foe])
		b.running_rules = false  # measure the strike rates, not the running
		# already fighting one at its front, so its men face him, its back to the next (the first-attacker lock, 16 Dec 2026: struck
		# first from behind, it would turn about to face him)
		var fr = null
		for x in b.units:
			if x.side == 1 and x.type == "infantry" and x != foe and fr == null:
				fr = x
		fr.state = "idle"
		fr.has_move = false
		fr.attack_target = null
		fr.angle = foot.angle + PI
		fr.pos = foot.pos + foot.facing() * (foot.depth() * 0.5 + fr.depth() * 0.5 + 0.3)
		b.bodies.place_all()
		b.begin_fight(foot, fr)
		b.advance(0.5)
		fr.stance = ""
		if on:
			_order(b, {"kind": "both", "unit": foot.id, "on": true})
		foe.angle = foot.angle
		foe.pos = foot.pos - foot.facing() * (foot.depth() * 0.5 + foe.depth() * 0.5 + 0.3)
		b.begin_fight(foot, foe)   # (he is on our rear, the fight under way: fights start on purpose, 3.4c)
		foe.stance = ""
		foot.stance = ""
		var a0: float = foot.men
		var e0: float = foe.men
		# step by step: what he loses, and what our men whose fronts reach him should take (each man
		# strikes with his front only; over half a minute a man or two at the ends can come round)
		var want := 0.0
		var on_back := 0.0   # (enemy man-minutes on our back: our losses there per enemy man, 8.2)
		var lost_back := 0.0
		for st in int(30.0 / Rules.STEP):
			var m0: float = foot.men
			var side_cut := 0.0
			for t in foot.touches:
				if t["edge"] != "rear":
					side_cut += float(t["foe_men"]) * b._kill(foot, b._edge_for(foot, t["edge"]), true, t["foe"]) * Rules.STEP / 60.0
			b.advance(Rules.STEP)
			for t in foe.touches:
				if t["foe"] == foot and t["foe_edge"] == "front":
					# (the rate by who strikes and which side, your table of 13 Dec 2026; with the pressure on his men, 3.4d, as
					# the combat checks count it: 16 Dec 2026, our front no longer gapped, his men are pressed now and then)
					want += float(t["foe_men"]) * b._kill(foe, b._edge_for(foe, t["edge"]), true, foot) * Rules.STEP / 60.0
			for t in foot.touches:
				if t["edge"] == "rear":
					on_back += float(t["foe_men"]) * Rules.STEP / 60.0
			lost_back += maxf(m0 - foot.men - side_cut, 0.0)
		res.append([lost_back / maxf(on_back, 0.001), e0 - foe.men, b._edge_for(foot, "rear"), want])
		b.free()
		fb[0].free()
	# (13 Dec 2026: no longer "next to nothing until the back ranks turn": our end men who come round
	# strike his side at the side rate, faster than our turned ranks strike his front)
	_check(absf(res[0][1] - res[0][3]) < 0.001 and res[1][1] > 0.0, "the enemy behind loses only to men whose fronts reach him (%.4f, they'd take %.4f); once the back ranks turn, they strike him too (%.2f)" % [res[0][1], res[0][3], res[1][1]])
	# (13 Dec 2026: per enemy man on our back, as the rule is set; at the fast rates the group loses a
	# third of its men in the half minute and its shape, and so how many reach it, changes)
	_check(res[1][0] < res[0][0] and res[1][0] > res[0][0] * 0.7, "facing him helps only a little: we lose %.1f men a minute per enemy man on our back with our backs to him, %.1f facing him" % [res[0][0], res[1][0]])
	_check(res[0][2] == "rear" and res[1][2] == "turned", "a blow behind counts on our bar as %s with our backs to him, %s facing him" % [res[0][2], res[1][2]])
	quit()


## The time the last order took to be shouted (it reaches the ranks only once it is said).
static func _said(b) -> float:
	return b.speak_secs(b.speech.back()["text"]) if not b.speech.is_empty() else 0.0
