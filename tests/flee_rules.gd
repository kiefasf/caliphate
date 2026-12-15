extends SceneTree
## A group that flees the field is gone for good (3.4a C; your words, 15 Dec 2026: "any group that flees,
## keeps fleeing until out of sight and never returns. They shouldn't appear on the field again. Gone for
## good."). A group in a fight is made to flee (its danger bar past the 40% mark, by the game's own rule),
## on foot and on horse, and watched every step: it keeps fleeing (never stops, rallies or turns back), is
## taken off only once its last man is out of sight (past what the view shows beyond the field's edge), and
## once off never comes back, for two minutes after.
## Run: --headless --path . --script res://tests/flee_rules.gd

const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Unit = preload("res://scripts/battle/unit.gd")
const UnitTypes = preload("res://scripts/battle/unit_types.gd")
const Rules = preload("res://scripts/rules/rules.gd")

const SIGHT := Rules.OUT_OF_SIGHT   # the view never shows more than this past the field's edge (camera_rig.view_margin)

var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, text: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", text])
	if not ok:
		fails += 1


func _unit(b, side: int, type: String, men: int, ranks: int, pos: Vector2, angle: float):
	var u = Unit.new()
	u.setup(b.units.size(), side, type, "%s %d" % [type, b.units.size()], UnitTypes.TYPES, float(men) / float(UnitTypes.TYPES[type]["men"]))
	u.ranks = ranks
	u.pos = pos
	u.angle = angle
	b.units.append(u)
	return u


## How far a point is past the field's edge (below 0: on the field).
func _out(p: Vector2, size: Vector2) -> float:
	return maxf(maxf(-p.x, p.x - size.x), maxf(-p.y, p.y - size.y))


func _case(type: String, both := false) -> void:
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
	var size: Vector2 = field.SIZE
	var back: Vector2 = b.camp_back[0]
	# ours 100 m in from our own edge, facing the enemy, the enemy's foot against its front: it flees at once, and is soon out of sight (your words: "do the fleeing directly")
	var at: Vector2 = size * 0.5 + back * (absf(back.dot(size)) * 0.5 - 100.0)
	var a = _unit(b, 0, type, 400, 4, at, (-back).angle())
	var e = _unit(b, 1, "infantry", 800, 8, Vector2.ZERO, back.angle())
	e.pos = at - back * ((a.depth() + e.depth()) * 0.5 + 0.5)
	b.begin_fight(a, e)   # (the fight under way, on purpose, 3.4c)
	if both:
		# (your words, 15 Dec 2026: "make them flee while because of being attacked from both sides front back and see if
		# they get stuck. Already put them in that position rather than making a battle.") the enemy's foot at its back too
		var e2 = _unit(b, 1, "infantry", 800, 8, Vector2.ZERO, (-back).angle())
		e2.pos = at + back * ((a.depth() + e2.depth()) * 0.5 + 0.5)
		b.begin_fight(a, e2)
		type += " (front and back)"
	var t := 0.0
	while a.touches.is_empty() and t < 20.0:
		b._step()
		t += Rules.STEP
	_check(not a.touches.is_empty(), "%s: in a fight with the enemy's foot" % type)
	a.fight_n0 = a.men * 2.0   # (as if half its men had fallen in this fight: the bar is past the 40% mark)
	t = 0.0
	while not a.fleeing and t < 20.0:
		b._step()
		t += Rules.STEP
	_check(a.fleeing and a.state == "routing", "%s: its bar past the %d%% mark, it flees the field" % [type, roundi(100.0 * Rules.BAR_FLEE)])
	var bad := []
	var best: float = a.pos.dot(back)
	var near := true
	var gone_at := -1.0
	var speed: float = Rules.RUN_SPEED * (4.0 if a.is_cav() else 1.0)
	var limit: float = (absf(back.dot(size)) * 0.5 + SIGHT + 100.0) / speed * 1.5 + 120.0
	t = 0.0
	while t < limit and (gone_at < 0.0 or t < gone_at + 120.0):
		b._step()
		t += Rules.STEP
		if gone_at >= 0.0:
			if a.state != "gone" or b.bodies.crowd.bodies(a.id).size() > 0:
				bad.append("back on the field %.0f s after it was taken off (%s at %s, %d men)" % [t - gone_at, a.state, a.pos, b.bodies.crowd.bodies(a.id).size() / 3])
				break
			continue
		if a.state == "gone":
			gone_at = t
			if near:
				bad.append("taken off after %.0f s with men still in sight" % t)
			continue
		if not a.fleeing or a.state != "routing":
			bad.append("stopped fleeing after %.0f s: %s" % [t, a.state])
			break
		var pr: float = a.pos.dot(back)
		if pr < best - 20.0:
			bad.append("turned back toward the field after %.0f s (%.0f m back from its furthest)" % [t, best - pr])
			break
		best = maxf(best, pr)
		near = false
		var m: PackedFloat32Array = b.bodies.men_now(a)
		for i in range(0, m.size(), 3):
			if _out(Vector2(m[i], m[i + 1]), size) <= SIGHT:
				near = true
				break
	if gone_at < 0.0 and bad.is_empty():
		bad.append("still on its way after %.0f s, %.0f m past the edge" % [t, _out(a.pos, size)])
	print("  %s: %s" % [type, "; ".join(bad) if not bad.is_empty() else "ran off, taken off out of sight after %.0f s, not back in two minutes" % gone_at])
	_check(bad.is_empty(), "%s: kept fleeing, went out of sight and never came back" % type)
	b.free()
	field.free()


func _run() -> void:
	await _case("infantry")
	await _case("light_cav")
	await _case("infantry", true)
	await _case("light_cav", true)
	print("ALL PASS" if fails == 0 else "%d FAILED" % fails)
	quit(fails)
