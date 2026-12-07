extends RefCounted
## A simple enemy general. Every few seconds it looks at the field and sends orders
## (through messengers, like the player). Its behaviour:
## - waits a while, then advances the infantry line toward your army
## - keeps archers just behind its infantry, pulling them back from cavalry
## - sends cavalry after exposed targets (archers, units already fighting, fleeing units)
##   and avoids charging braced spearmen head-on
## (A stand-in until the real enemy AI, build step 9.)

var battle
var side := 1   # which army this AI commands
var _timer := 0.0
var _last := {}   # unit id -> last order sent, to avoid flooding messengers


func update(dt: float) -> void:
	_timer -= dt
	if _timer > 0.0:
		return
	_timer = 3.0

	var mine: Array = battle.units_of(side, true)
	var theirs: Array = battle.units_of(1 - side, true)
	if mine.is_empty() or theirs.is_empty():
		return

	var engage: bool = battle.time > 300.0 or _closest_gap(mine, theirs) < 2600.0
	var my_center := _center(mine)
	var their_center := _center(theirs)
	var forward := (their_center - my_center).normalized()

	for u in mine:
		match u.type:
			"infantry", "spearmen":
				_infantry(u, theirs, engage)
			"archers":
				_archers(u, mine, theirs, forward)
			_:
				_cavalry(u, theirs, engage)


## The line advances as one: each infantry group marches straight ahead in its own lane, so
## groups keep their places and never slide across each other. It walks into whatever enemy
## stands in its lane; with nobody there it stops level with the enemy's foot.
func _infantry(u, theirs: Array, engage: bool) -> void:
	if not engage or not u.engaged.is_empty():
		return
	var in_lane := INF
	var line := INF
	for e in theirs:
		var l: Vector2 = (e.pos - u.pos).rotated(-u.angle)
		if l.x <= 0.0:
			continue   # behind it
		var gap: float = l.x - (u.depth() + e.depth()) * 0.5
		if e.type == "infantry" or e.type == "spearmen":
			line = minf(line, gap)
		if absf(l.y) < (u.width() + e.width()) * 0.5 - battle.MIN_CONTACT:
			in_lane = minf(in_lane, gap)
	var go: float = in_lane if in_lane < INF else line
	if go == INF:
		return
	var dist := minf(go + 10.0, 800.0)   # 10 m more: on into contact
	if dist < 2.0:
		return
	_send(u, {"kind": "move", "pos": u.pos + u.facing() * dist, "angle": u.angle, "fast": go < 150.0})


func _archers(u, mine: Array, theirs: Array, forward: Vector2) -> void:
	if not u.engaged.is_empty():
		return
	var guard = null
	var bd := INF
	for f in mine:
		if f.type == "infantry" or f.type == "spearmen":
			var d: float = u.pos.distance_to(f.pos)
			if d < bd:
				bd = d
				guard = f
	if guard == null:
		return
	var want: Vector2 = guard.pos - forward * (guard.depth() / 2.0 + 40.0 + u.depth() / 2.0)   # just behind the line
	for e in theirs:
		if e.is_cav() and e.pos.distance_to(u.pos) < 400.0:
			want = guard.pos - forward * 150.0  # further back behind the infantry, away from horsemen
			break
	if u.pos.distance_to(want) > 40.0:
		_send(u, {"kind": "move", "pos": want, "angle": forward.angle(), "fast": false})


func _cavalry(u, theirs: Array, engage: bool) -> void:
	# In a fight: stay in it (there is no charge shock to gain by pulling out and charging again).
	if not u.engaged.is_empty():
		return
	# Let a pull-back finish so the next charge has a run-up.
	var last = _last.get(u.id)
	if u.has_move and last != null and last["kind"] == "move":
		return
	if not engage:
		return
	var best = null
	var best_score := -INF
	for t in theirs:
		var d: float = u.pos.distance_to(t.pos)
		var s := -d / 1000.0
		if t.type == "archers":
			s += 2.5
		if t.state == "routing":
			s += 1.0
		if not t.engaged.is_empty():
			s += 2.0  # already busy: hit them in the flank
		if t.type == "spearmen" and t.engaged.is_empty():
			s -= 4.0
		if t.is_cav():
			s -= 0.5
		if s > best_score:
			best_score = s
			best = t
	if best != null and u.pos.distance_to(best.pos) < 2500.0:
		_send(u, {"kind": "attack", "target": best, "fast": u.pos.distance_to(best.pos) < 700.0})


func _send(u, order: Dictionary) -> void:
	var last = _last.get(u.id)
	if last != null and last["kind"] == order["kind"]:
		if order["kind"] == "attack" and last["target"] == order["target"] and last["fast"] == order["fast"]:
			return
		# much the same move, sent less than a minute ago: it is still on its way
		if order["kind"] == "move" and (last["pos"] as Vector2).distance_to(order["pos"]) < 150.0 \
				and battle.time - float(last.get("sent", -INF)) < 60.0:
			return
	_last[u.id] = order.duplicate()
	_last[u.id]["sent"] = battle.time
	var o := order.duplicate()
	o["unit"] = u.id
	if o.has("target"):
		o["target"] = o["target"].id
	battle.command(o)


func _nearest(u, list: Array, prefer_foot: bool):
	var best = null
	var bd := INF
	for e in list:
		var d: float = u.pos.distance_to(e.pos)
		if prefer_foot and e.is_cav():
			d += 800.0
		if d < bd:
			bd = d
			best = e
	return best


func _center(list: Array) -> Vector2:
	var c := Vector2.ZERO
	for u in list:
		c += u.pos
	return c / maxf(1.0, list.size())


func _closest_gap(a: Array, b: Array) -> float:
	var best := INF
	for x in a:
		for y in b:
			best = minf(best, x.pos.distance_to(y.pos))
	return best
