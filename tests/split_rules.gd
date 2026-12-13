extends SceneTree
## Foot split by hand (Game Design 6.6b): parts chosen as whole rows or columns become groups of
## their own, every man where he stands, each part its own grid; standing, marching and fighting;
## never falling back or fleeing. Every group's formation is measured in every case.
## Run: --headless --path . --script res://tests/split_rules.gd

const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Unit = preload("res://scripts/battle/unit.gd")
const UnitTypes = preload("res://scripts/battle/unit_types.gd")
const Rules = preload("res://scripts/rules/rules.gd")
const Ride = preload("res://scripts/battle/ride.gd")
const FootSplit = preload("res://scripts/battle/foot_split.gd")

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


func _run_for(b, seconds: float) -> void:
	var end: float = b.time + seconds
	while b.time < end - 0.0001:
		b._step()


## How far each man of u stands from his place in its grid: [the mean, the most] (metres).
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


## Every group's formation, written out, and checked: each man near his place in his own grid.
func _formations(b, label: String, mean_max: float, most_max: float) -> void:
	for u in b.units:
		if u.state == "gone":
			continue
		var o := _off(b, u)
		var g := FootSplit.grid(u)
		print("    %s: %d men, %d files x %d ranks, at (%.1f, %.1f), %s; off its places %.2f m on average, %.2f m at most" % [u.name, u.count(), g.x, g.y, u.pos.x, u.pos.y, u.state, o.x, o.y])
		_check(o.x <= mean_max and o.y <= most_max, "%s: %s keeps its grid (%.2f / %.2f m)" % [label, u.name, o.x, o.y])


## Splits u by the parts (blocks of its grid as it stands) and checks every man stays where he
## stood, in the right group, at his place in its grid. Returns the groups made.
func _split_and_check(b, u, parts: Array, label: String, march := false) -> Array:
	var g := FootSplit.grid(u)
	b.bodies._take_fallen(u)
	var before: PackedFloat32Array = b.bodies.crowd.bodies(u.id)
	var slots0 := Ride.line_men(u.type, u.count(), u.shape(), u.pos, u.angle)
	var o0 := _off(b, u)
	print("    before: %s off its places %.2f m on average, %.2f m at most" % [u.name, o0.x, o0.y])
	var had: int = b.units.size()
	var men0: float = u.men
	var max0: float = u.max_men
	var dead0: float = u.dead
	var wounded0: float = u.wounded
	b._apply_order(u, {"kind": "split", "unit": u.id, "parts": parts, "grid": [g.x, g.y], "seq": 100000 + b.step_count})
	var groups: Array = [u]
	for i in range(had, b.units.size()):
		groups.append(b.units[i])
	_check(groups.size() == parts.size(), "%s: %d groups made (%d)" % [label, parts.size(), groups.size()])
	var total := 0.0
	for x in groups:
		total += x.men
	_check(absf(total - men0) < 0.01, "%s: no man lost or made (%.1f of %.1f)" % [label, total, men0])
	# your words (13 Dec 2026): "Splitting into groups must not cause this. Only men who have died."
	# Each part is as whole as the group was: its full strength, dead and wounded its share of the
	# group's, by its men; so on the map no part looks bitten more than the group did.
	var fair := true
	var lines := []
	var bodies_all := 0
	for x in groups:
		bodies_all += b.bodies.crowd.bodies(x.id).size() / 3
	for x in groups:
		var share: float = float(b.bodies.crowd.bodies(x.id).size() / 3) / float(bodies_all)   # (by its men, each one a body)
		fair = fair and absf(x.max_men - max0 * share) < 0.01 and absf(x.dead - dead0 * share) < 0.01 and absf(x.wounded - wounded0 * share) < 0.01
		lines.append("%s %.1f of %.1f, %.2f dead, %.2f wounded" % [x.name, x.men, x.max_men, x.dead, x.wounded])
	_check(fair, "%s: each part's full strength, dead and wounded are its share of the group's (%s; the group %.1f of %.1f, %.2f dead, %.2f wounded)" % [label, ", ".join(lines), men0, max0, dead0, wounded0])
	# each man is the same body, where he stood: part by part, by the rows and columns chosen
	var worst := 0.0
	var keep: int = 0
	for i in parts.size():
		if FootSplit.men_in(parts[i], g.x, g.z) > FootSplit.men_in(parts[keep], g.x, g.z):
			keep = i
	var order: Array = [keep]
	for i in parts.size():
		if i != keep:
			order.append(i)
	for j in groups.size():
		var x = groups[j]
		var idx := FootSplit.men_of_block(parts[order[j]], g.x, g.z)
		var now: PackedFloat32Array = b.bodies.crowd.bodies(x.id)
		var sl := Ride.line_men(x.type, x.count(), x.shape(), x.pos, x.angle)
		var place_off := 0.0
		for m in mini(idx.size(), sl.size()):
			place_off = maxf(place_off, Vector2(sl[m].x, sl[m].y).distance_to(Vector2(slots0[idx[m]].x, slots0[idx[m]].y)))
		_check(place_off < 0.01, "%s: in %s each man's place is his place in the old grid (%.4f m)" % [label, x.name, place_off])
		_check(now.size() == idx.size() * 3, "%s: %s has its %d men" % [label, x.name, idx.size()])
		for m in mini(idx.size(), now.size() / 3):
			worst = maxf(worst, Vector2(now[m * 3], now[m * 3 + 1]).distance_to(Vector2(before[idx[m] * 3], before[idx[m] * 3 + 1])))
			worst = maxf(worst, absf(angle_difference(now[m * 3 + 2], before[idx[m] * 3 + 2])))
	_check(worst < 0.001, "%s: every man stays exactly where he stood, facing as he faced (%.4f)" % [label, worst])
	# and each man's place in his new group's grid is where he stands
	var names := {}
	var tints := {}
	for x in groups:
		names[x.name] = true
		tints[x.tint] = true
		_check(x.has_move == march and x.attack_target == null, "%s: %s %s" % [label, x.name, "marches on" if march else "stands till ordered"])
		_check(x.bar == 0.0 and (x.fight_n0 == 0.0 or absf(x.fight_n0 - x.men) < 0.01), "%s: %s's danger bar starts afresh (%.0f men at the start, bar %.2f)" % [label, x.name, x.fight_n0, x.bar])
	_check(names.size() == groups.size(), "%s: each group its own name" % label)
	_check(tints.size() == groups.size(), "%s: each group its own shade" % label)
	return groups


func _run() -> void:
	# 1. Standing: three blocks of columns
	var fb: Array = await _battle()
	var b = fb[1]
	var u = _unit(b, 0, "infantry", 600, 6, AT, UP)
	b.bodies = BattleScript.Bodies.new(b)
	_run_for(b, 3.0)
	print("1. 600 men standing, 100 files x 6 ranks, split into columns 30 / 40 / 30")
	var gs := _split_and_check(b, u, [[0, 30, 0, 6], [30, 70, 0, 6], [70, 100, 0, 6]], "standing")
	var where: Array = []
	for x in gs:
		where.append(x.pos)
	_run_for(b, 20.0)
	var moved := 0.0
	for i in gs.size():
		moved = maxf(moved, (gs[i].pos as Vector2).distance_to(where[i]))
	_check(moved < 0.01, "standing: the groups stay where they are for 20 s (%.3f m)" % moved)
	_formations(b, "standing, 20 s on", 0.15, 0.6)
	_check(FootSplit.grid(gs[0]).x == 40 and FootSplit.grid(gs[1]).x == 30 and FootSplit.grid(gs[2]).x == 30, "standing: each part as many files as columns chosen (40, 30, 30)")
	_done(fb)

	# 2. Rows, then columns of the rest; a last rank not full
	fb = await _battle()
	b = fb[1]
	u = _unit(b, 0, "infantry", 590, 6, AT, UP)
	b.bodies = BattleScript.Bodies.new(b)
	_run_for(b, 3.0)
	var g := FootSplit.grid(u)
	print("2. 590 men (%d files x %d ranks, the last rank %d men): the front 2 ranks, then the rest left and right" % [g.x, g.y, g.z - (g.y - 1) * g.x])
	gs = _split_and_check(b, u, [[0, g.x, 0, 2], [0, 50, 2, g.y], [50, g.x, 2, g.y]], "rows and columns")
	_run_for(b, 20.0)
	_formations(b, "rows and columns, 20 s on", 0.15, 0.6)
	_done(fb)

	# 3. Marching: split on the march, the parts halt where they are
	fb = await _battle()
	b = fb[1]
	u = _unit(b, 0, "infantry", 800, 8, AT, UP)
	b.bodies = BattleScript.Bodies.new(b)
	_run_for(b, 2.0)
	b._apply_order(u, {"kind": "move", "unit": u.id, "pos": AT + Vector2(0, -400), "angle": UP, "fast": false, "seq": 50})
	_run_for(b, 20.0)
	print("3. 800 men marching (%.1f m/s), split into two halves of columns" % u.speed_now)
	_check(u.state == "moving", "marching: the group is on the march (%s)" % u.state)
	gs = _split_and_check(b, u, [[0, 50, 0, 8], [50, 100, 0, 8]], "marching", true)
	var apart0: Vector2 = gs[1].pos - gs[0].pos
	where.clear()
	for x in gs:
		where.append(x.pos)
	_run_for(b, 15.0)
	var went0: float = (gs[0].pos as Vector2).distance_to(where[0])
	var went1: float = (gs[1].pos as Vector2).distance_to(where[1])
	var apart1: Vector2 = gs[1].pos - gs[0].pos
	print("    the parts went %.1f m and %.1f m; %.1f m apart, were %.1f m" % [went0, went1, apart1.length(), apart0.length()])
	_check(went0 > 10.0 and went1 > 10.0, "marching: both parts march on (%.1f, %.1f m in 15 s)" % [went0, went1])
	_check(apart1.distance_to(apart0) < 0.5, "marching: side by side as they stood (%.2f m off)" % apart1.distance_to(apart0))
	_formations(b, "marching, 15 s on", 0.25, 1.2)
	_done(fb)

	# 4. Fighting: a group in a fight splits, both parts fight on
	fb = await _battle()
	b = fb[1]
	u = _unit(b, 0, "infantry", 600, 6, AT, UP)
	var e = _unit(b, 1, "infantry", 600, 6, AT, -UP)
	e.pos = u.pos + Vector2.from_angle(u.angle) * (u.depth() / 2.0 + e.depth() / 2.0 + 0.05)
	b.bodies = BattleScript.Bodies.new(b)
	b.begin_fight(u, e)
	_run_for(b, 20.0)
	print("4. 600 men fighting 600 head-on for 20 s, split into left and right halves")
	_check(u.state == "fighting", "fighting: in the fight (%s)" % u.state)
	u.engage = "hold"   # (set just before the order arrives: the fight moves the slider by itself, 7.3)
	u.ratio = 1.0
	gs = _split_and_check(b, u, [[0, 50, 0, 6], [50, u.count() / 6 if u.count() % 6 == 0 else FootSplit.grid(u).x, 0, FootSplit.grid(u).y]], "fighting")
	for x in gs:
		_check(x.engage == "hold", "fighting: %s holds, as the group was set (%s)" % [x.name, x.engage])
	b._step()
	for x in gs:
		print("    a step on: %s %s (its men pressing against his: %.2f)" % [x.name, x.engage, x.ratio])
	_run_for(b, 20.0)
	for x in gs:
		_check(x.state == "fighting" and not x.engaged.is_empty(), "fighting: %s fights on (%s, %d foes in contact)" % [x.name, x.state, x.engaged.size()])
	_formations(b, "fighting, 20 s on (they stood 0.64 m / 0.83 m off before the split: pressing into the fight)", 0.75, 1.0)
	_done(fb)

	# 5. Not when falling back or fleeing (your words, 13 Dec 2026)
	fb = await _battle()
	b = fb[1]
	u = _unit(b, 0, "infantry", 600, 6, AT, UP)
	b.bodies = BattleScript.Bodies.new(b)
	_run_for(b, 1.0)
	u.state = "routing"
	_check(FootSplit.why_not(u) == "falling back", "falling back: no split (%s)" % FootSplit.why_not(u))
	u.fleeing = true
	_check(FootSplit.why_not(u) == "fleeing", "fleeing: no split (%s)" % FootSplit.why_not(u))
	var n0: int = b.units.size()
	b._apply_order(u, {"kind": "split", "unit": u.id, "parts": [[0, 50, 0, 6], [50, 100, 0, 6]], "grid": [100, 6], "seq": 99})
	_check(b.units.size() == n0, "fleeing: the order arriving splits nothing")
	u.state = "idle"
	u.fleeing = false
	u.withdrawing = true
	_check(FootSplit.why_not(u) != "", "pulling back out of a fight: no split (%s)" % FootSplit.why_not(u))
	_done(fb)

	# 6. Men lost between the order and its arrival: the same share of the rows and columns
	fb = await _battle()
	b = fb[1]
	u = _unit(b, 0, "infantry", 600, 6, AT, UP)
	b.bodies = BattleScript.Bodies.new(b)
	_run_for(b, 1.0)
	u.men -= 120.0
	u.fallen += 120
	_run_for(b, 60.0)   # (the ranks close up over the dead)
	var ol := _off(b, u)
	print("    before: %s off its places %.2f m on average, %.2f m at most, %d files" % [u.name, ol.x, ol.y, FootSplit.grid(u).x])
	print("6. ordered at 100 files x 6 ranks, 120 men lost before it arrives")
	n0 = b.units.size()
	b._apply_order(u, {"kind": "split", "unit": u.id, "parts": [[0, 25, 0, 6], [25, 100, 0, 6]], "grid": [100, 6], "seq": 99})
	_check(b.units.size() == n0 + 1, "men lost: still split in two")
	_check(absf(b.units[n0].men + u.men - 480.0) < 0.01, "men lost: 480 men in the two (%.0f + %.0f)" % [u.men, b.units[n0].men])
	_run_for(b, 10.0)
	# (120 men put out at once leave men far from their places before any split: not the split's doing,
	# 13 Dec 2026; here the split must leave them no further off than they were)
	var sum := 0.0
	for x in [u, b.units[n0]]:
		var ox := _off(b, x)
		sum += ox.x * x.count()
		print("    %s: %d men, %d files; off its places %.2f m on average" % [x.name, x.count(), FootSplit.grid(x).x, ox.x])
	_check(sum / 480.0 <= ol.x + 0.05, "men lost: the men no further off their places than before the split (%.2f m on average, before %.2f)" % [sum / 480.0, ol.x])
	_done(fb)

	# 6b. Too many lost before the order arrives: a part would be under 50 men, so no split at all
	fb = await _battle()
	b = fb[1]
	u = _unit(b, 0, "infantry", 600, 6, AT, UP)
	b.bodies = BattleScript.Bodies.new(b)
	_run_for(b, 1.0)
	u.men -= 300.0
	u.fallen += 300
	n0 = b.units.size()
	b._apply_order(u, {"kind": "split", "unit": u.id, "parts": [[0, 10, 0, 6], [10, 100, 0, 6]], "grid": [100, 6], "seq": 99})
	_check(b.units.size() == n0 and u.count() == 300, "too many lost: a 60-man part would now be 30: nothing is split (%d groups, %d men)" % [b.units.size(), u.count()])
	var said: bool = b.events_for[0].any(func(e) -> bool: return String(e).contains("can't be made as chosen"))
	_check(said, "too many lost: the news says why")
	u.men = 90.0
	_check(FootSplit.why_not(u) == "too few men to split", "under 100 men: no split (%s)" % FootSplit.why_not(u))
	_done(fb)

	# 7. Choosing: what can and can't be a part
	var left: Array = [[0, 100, 0, 6]]
	_check(FootSplit.check([0, 8, 0, 6], left, 0, 0, 0, 100, 600) != "", "choosing: 48 men can't be a part")
	_check(FootSplit.check([0, 92, 0, 6], left, 0, 0, 0, 100, 600) != "", "choosing: a part leaving 48 men on their own can't be")
	_check(FootSplit.band([0, 100, 0, 6], true, 40, 60) == [0, 61, 0, 6], "choosing: a drag begun left of the middle reaches the left edge (%s)" % str(FootSplit.band([0, 100, 0, 6], true, 40, 60)))
	_check(FootSplit.band([0, 100, 0, 6], true, 70, 55) == [55, 100, 0, 6], "choosing: a drag begun right of the middle reaches the right edge (%s)" % str(FootSplit.band([0, 100, 0, 6], true, 70, 55)))
	_check(FootSplit.band([0, 100, 0, 6], false, 4, 4) == [0, 100, 4, 6], "choosing: rows begun at the back reach the back (%s)" % str(FootSplit.band([0, 100, 0, 6], false, 4, 4)))
	_check(FootSplit.cut([0, 100, 0, 6], [0, 61, 0, 6], 100, 600).size() == 1, "choosing: what is left is always one block")
	_check(FootSplit.check([0, 100, 0, 6], left, 0, 0, 3, 100, 600) != "", "choosing: 3 groups asked, all the men in one can't be")
	_check(FootSplit.check([0, 100, 0, 2], left, 0, 0, 0, 100, 600) == "", "choosing: the front 2 ranks can")

	# 8. The cursor: drag across the front, finalize, the number typed fills the last group in
	fb = await _battle()
	b = fb[1]
	u = _unit(b, 0, "infantry", 600, 6, AT, UP)
	b.bodies = BattleScript.Bodies.new(b)
	_run_for(b, 1.0)
	b.begin_split(u, 3)
	var s: Dictionary = b.order_mode["snap"]
	var cell := func(f: int, r: int) -> Vector2:
		var c := FootSplit.corners(s, [f, f + 1, r, r + 1])
		return (c[0] + c[2]) * 0.5
	b.command({"kind": "move", "unit": u.id, "pos": AT + Vector2(300, 0), "angle": UP, "fast": false})
	_run_for(b, 10.0)   # (the real group marches on: the picture stays where it was)
	var moved_on: float = u.pos.distance_to(AT)
	print("    the group has marched %.1f m since the picture" % moved_on)
	b.dbg_mouse = cell.call(0, 2)
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	b._split_input(ev)
	b.dbg_mouse = cell.call(24, 3)
	b._split_input(InputEventMouseMotion.new())
	ev = ev.duplicate()
	ev.pressed = false
	b._split_input(ev)
	_check(b.order_mode["cand"] == [0, 25, 0, 6], "cursor: dragged across the front, the first 25 columns, whole (%s)" % str(b.order_mode["cand"]))
	b.finalize_split()
	b.dbg_mouse = cell.call(30, 0)
	ev = ev.duplicate()
	ev.pressed = true
	b._split_input(ev)
	b.dbg_mouse = cell.call(31, 1)
	b._split_input(InputEventMouseMotion.new())
	ev = ev.duplicate()
	ev.pressed = false
	b._split_input(ev)
	_check(b.order_mode["cand"] == [25, 100, 0, 2], "cursor: dragged front to back, the front 2 ranks of the rest (%s)" % str(b.order_mode["cand"]))
	b.reselect_split()
	_check(b.order_mode["cand"].is_empty() and b.order_mode["parts"].size() == 1, "cursor: Re-select lets the band go, the part finalized stays")
	b.reselect_split()
	_check(b.order_mode["parts"].is_empty() and b.order_mode["left"].size() == 1, "cursor: Re-select again undoes the part finalized")
	b.dbg_mouse = cell.call(0, 2)
	ev = ev.duplicate()
	ev.pressed = true
	b._split_input(ev)
	b.dbg_mouse = cell.call(24, 3)
	b._split_input(InputEventMouseMotion.new())
	ev = ev.duplicate()
	ev.pressed = false
	b._split_input(ev)
	b.finalize_split()
	b.dbg_mouse = cell.call(30, 0)
	ev = ev.duplicate()
	ev.pressed = true
	b._split_input(ev)
	b.dbg_mouse = cell.call(31, 1)
	b._split_input(InputEventMouseMotion.new())
	ev = ev.duplicate()
	ev.pressed = false
	b._split_input(ev)
	b.finalize_split()
	_check(b.order_mode.is_empty(), "cursor: 3 typed, two parts finalized: the men left over are the third, the order goes")
	_check(b.order_on_way(u, "split") != null, "cursor: the order on its way: Split is shut till it arrives")
	n0 = b.units.size()
	_run_for(b, 15.0)
	_check(b.units.size() == n0 + 2, "cursor: the order arrives, 3 groups (%d made)" % (b.units.size() - n0 + 1))
	for i in range(n0 - 1, b.units.size()):
		_check(b.units[i].has_move, "cursor: %s marches on" % b.units[i].name)
	_formations(b, "cursor, marching, 15 s on", 0.25, 1.2)
	_done(fb)

	# 8b. Esc, and a right-click, drop the choice: nothing sent, no boxes
	fb = await _battle()
	b = fb[1]
	u = _unit(b, 0, "infantry", 600, 6, AT, UP)
	b.bodies = BattleScript.Bodies.new(b)
	_run_for(b, 1.0)
	for how in ["Esc", "right-click"]:
		b.begin_split(u, 0)
		var quit_ev: InputEvent
		if how == "Esc":
			quit_ev = InputEventKey.new()
			quit_ev.keycode = KEY_ESCAPE
			quit_ev.pressed = true
		else:
			quit_ev = InputEventMouseButton.new()
			quit_ev.button_index = MOUSE_BUTTON_RIGHT
			quit_ev.pressed = true
		b._split_input(quit_ev)
		_check(not b.splitting() and not b._split_view.visible and b.order_on_way(u, "split") == null, "%s: the choice is dropped, the boxes gone, nothing sent" % how)
	_done(fb)

	# 9. No number typed: as many parts as you like, then Separate the groups
	fb = await _battle()
	b = fb[1]
	u = _unit(b, 0, "archers", 400, 4, AT, UP)
	b.bodies = BattleScript.Bodies.new(b)
	_run_for(b, 1.0)
	b.begin_split(u, 0)
	s = b.order_mode["snap"]
	for f in [[0, 19], [20, 39]]:
		b.dbg_mouse = cell.call(f[0], 1)
		ev = ev.duplicate()
		ev.pressed = true
		b._split_input(ev)
		b.dbg_mouse = cell.call(f[1], 1)
		b._split_input(InputEventMouseMotion.new())
		ev = ev.duplicate()
		ev.pressed = false
		b._split_input(ev)
		b.finalize_split()
	_check(b.splitting() and b.order_mode["parts"].size() == 2, "no number: two parts chosen, still choosing")
	b.separate_split()
	n0 = b.units.size()
	_run_for(b, 15.0)
	_check(b.units.size() == n0 + 2, "no number: Separate the groups: the two and the men left over, 3 groups (%d)" % (b.units.size() - n0 + 1))
	_formations(b, "archers, 15 s on", 0.15, 0.6)
	_done(fb)

	print("split_rules: %d failed" % fails)
	quit(1 if fails > 0 else 0)
