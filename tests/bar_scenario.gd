extends SceneTree
## The danger bar on the game's own fighting (8.5): 1,000 foot against 1,500 foot front to front,
## the same width (the 1,500 deeper). At 15 minutes 1,000 riders of the 1,000's side ride round
## the 1,500's end along a route to charge its rear.
##   free:  nobody stops them.
##   block: the 1,500's own mobile unit (1,000 riders) stands behind it and rides at them.
## Run: --headless --path . --script res://tests/bar_scenario.gd -- <free|block>

const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Unit = preload("res://scripts/battle/unit.gd")
const UnitTypes = preload("res://scripts/battle/unit_types.gd")
const Rules = preload("res://scripts/rules/rules.gd")

const UP := -PI / 2.0
const DOWN := PI / 2.0
const AT := Vector2(4000, 2600)


func _initialize() -> void:
	_run.call_deferred()


func _unit(b, side: int, type: String, unit_name: String, men: int, ranks: int, pos: Vector2, angle: float):
	var u = Unit.new()
	u.setup(b.units.size(), side, type, unit_name, UnitTypes.TYPES, float(men) / float(UnitTypes.TYPES[type]["men"]))
	u.name = unit_name
	u.ranks = ranks
	u.pos = pos
	u.angle = angle
	u.w = u.width()
	u.d = u.depth()
	b.units.append(u)
	return u


func _clock(t: float) -> String:
	return "%2d:%02d" % [int(t / 60.0), int(fmod(t, 60.0))]


func _bar_text(u) -> String:
	if u.state == "gone":
		return "   gone"
	if u.fleeing:
		return "  FLEES"
	if u.state == "routing":
		return "re-form" if u.run_stop else "falls b"
	return "%6.1f%%" % (100.0 * u.bar)


func _run() -> void:
	var args: Array = OS.get_cmdline_user_args()
	var mode: String = args[0] if not args.is_empty() else "free"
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
	b.couriers.clear()
	b.victory_rules = false
	b.camp_front = [AT + Vector2(0, 700), AT + Vector2(0, -1000)]
	b.camp_back = [Vector2.DOWN, Vector2.UP]
	var small = _unit(b, 0, "infantry", "the 1,000", 1000, 8, AT, UP)
	var big = _unit(b, 1, "infantry", "the 1,500", 1500, 12, Vector2.ZERO, DOWN)
	big.pos = small.pos + Vector2.from_angle(small.angle) * (small.depth() / 2.0 + big.depth() / 2.0 + 0.3)
	var ours = _unit(b, 0, "mobile", "our riders", 1000, 6, AT + Vector2(big.width() / 2.0 + 200.0, 200.0), UP)
	var theirs = null
	if mode == "block":
		theirs = _unit(b, 1, "mobile", "his riders", 1000, 6, big.pos + Vector2(0, -(big.depth() / 2.0 + 200.0)), DOWN)
	for u in b.units:
		u.gen_pos = u.gen_station()
	print("mode: %s.  1,000 foot %.0f m wide, 8 deep; 1,500 foot %.0f m wide, 12 deep; 1,000 riders %s." % [
		mode, small.width(), big.width(), "each side" if mode == "block" else "on the 1,000's side only"])
	var start_y: float = small.pos.y
	var printed := {}
	var sent_ours := false
	var sent_theirs := false
	print("   time | 1,000: men    bar  pushed | 1,500: men    bar | our riders     bar | his riders     bar")
	while b.time < 60.0 * 60.0:
		b._step()
		if not sent_ours and b.time >= 15.0 * 60.0:
			sent_ours = true
			var x: float = big.pos.x + big.width() / 2.0 + 90.0
			var behind: float = big.pos.y - big.depth() / 2.0 - 250.0
			b.command({"kind": "route", "unit": ours.id, "path": [Vector2(x, ours.pos.y - 100.0), Vector2(x, behind), Vector2(big.pos.x, behind), Vector2(big.pos.x, big.pos.y - big.depth() / 2.0 - 30.0)]})
			print("  %s | our riders are ordered round the 1,500's end, to charge its rear" % _clock(b.time))
		if theirs != null and not sent_theirs and ours.col and ours.pos.distance_to(theirs.pos) < 500.0:
			sent_theirs = true
			b.command({"kind": "attack", "unit": theirs.id, "target": ours.id, "fast": true})
			print("  %s | his riders see ours coming and are ordered at them" % _clock(b.time))
		for side in 2:
			for txt in b.events_for[side]:
				var s: String = str(txt)
				var key: String = s.substr(s.find("]") + 1)
				if printed.has(key) or s.find("form a column") >= 0:
					continue
				printed[key] = true
				print("  %s |   %s" % [_clock(b.time), key.strip_edges()])
		if b.step_count % 1200 == 0:
			var hr: String = "      -" if theirs == null else "%5d %s" % [int(theirs.men), _bar_text(theirs)]
			print("  %s |   %5d %s %5.1f m |   %5d %s | %5d %s | %s" % [_clock(b.time), int(small.men), _bar_text(small),
				absf(small.pos.y - start_y), int(big.men), _bar_text(big), int(ours.men), _bar_text(ours), hr])
	quit()
