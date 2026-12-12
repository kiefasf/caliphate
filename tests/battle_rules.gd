extends SceneTree
## Checks that the battle obeys the shared rules:
## 1. The same battle at x1 and at x30 comes out exactly the same (fixed time steps).
## 2. A formation marches 1 km in the time the rules say: order delay + distance / pace.
## 3. Formations are the size the rules say (files x frontage, ranks x rank depth).
## 4. A line never turns: backwards it walks at half the walk, sideways it keeps its facing.

const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const EnemyAI = preload("res://scripts/battle/enemy_ai.gd")
const Rules = preload("res://scripts/rules/rules.gd")


func _initialize() -> void:
	_run.call_deferred()


func _make(seed_value: int) -> Array:
	var field = BattlefieldScript.new()
	root.add_child(field)
	var battle = BattleScript.new()
	battle.field = field
	battle.messengers = false
	root.add_child(battle)
	await process_frame
	battle.set_process(false)   # driven by hand
	battle.start(seed_value)
	return [field, battle]


func _fingerprint(battle) -> String:
	var parts := []
	for u in battle.units:
		parts.append("%d:%.6f,%.6f,%.6f,%.6f,%.6f,%s" % [u.id, u.pos.x, u.pos.y, u.angle, u.men, u.dead, u.state])
	return str(hash("|".join(parts))) + " t=%.1f" % battle.time


## The suite in parts, so they can run side by side: "-- --part=x1" or "--part=x30" (only check 1's battle at
## that speed, its print to be compared by whoever runs both), "--part=rest" (checks 2 on). Without it, all.
static func _part() -> String:
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--part="):
			return x.substr(7)
	return ""


func _run() -> void:
	var part := _part()
	# 1. x1 against x30: 20 minutes of game time, fed in as 60 frames a second would be
	var prints := []
	var speeds := [1.0, 30.0] if part == "" else ([1.0] if part == "x1" else ([30.0] if part == "x30" else []))
	for speed in speeds:
		var fb: Array = await _make(4242)
		var battle = fb[1]
		battle.add_ai(0)
		var frame := 1.0 / 60.0
		while battle.time < 1200.0 - 0.001 and battle.winner == -1:
			battle.advance(frame * speed)
		prints.append(_fingerprint(battle))
		battle.free()
		fb[0].free()
	if part == "x1" or part == "x30":
		print("%s : " % part, prints[0])
		quit()
		return
	if part == "":
		print("x1  : ", prints[0])
		print("x30 : ", prints[1])
		print("%s  same battle at x1 and x30" % ("PASS" if prints[0] == prints[1] else "FAIL"))

	# 2-4 on open ground: one formation alone
	var fb2: Array = await _make(4242)
	var b = fb2[1]
	var f = fb2[0]
	for u in b.units:
		if u.id != 0:
			u.state = "gone"
	var inf = b.units[0]
	b.victory_rules = false   # alone on the field: no army to break
	# find 1 km of open ground (no woods, no river, flat) going north from somewhere
	var start := Vector2.ZERO
	var found := false
	for y in range(-12000, -3000, 500):
		for x in range(-12000, 12000, 500):
			var ok := true
			for d in range(0, 2201, 25):   # both 1 km marches
				for dx in [-90, 0, 90]:   # the whole width of the line, not only its middle
					var p := Vector2(x + dx, y - d)
					if f.woods_at(p) or f.river_distance(p) < 200.0 or f.height_at(p) > 0.01:
						ok = false
				if not ok:
					break
			if ok:
				start = Vector2(x, y)
				found = true
				break
		if found:
			break
	# (the battle treats ground beyond the field as out of bounds only for fleeing men)
	inf.pos = start
	inf.angle = -PI / 2.0
	var expect_size := Rules.size_of("infantry", inf.count(), inf.ranks)
	print("%s  size %d men in %d ranks: %.1f x %.1f m (rules: %.1f x %.1f)" % [
		"PASS" if is_equal_approx(inf.width(), expect_size.x) and is_equal_approx(inf.depth(), expect_size.y) else "FAIL",
		inf.count(), inf.ranks, inf.width(), inf.depth(), expect_size.x, expect_size.y])

	b.command({"kind": "move", "unit": 0, "pos": start + Vector2(0, -1000), "angle": -PI / 2.0, "fast": false})
	var t0: float = b.time
	while inf.has_move or not inf.pending.is_empty():
		if b.time - t0 > 1800.0:
			break
		b._step()
	var took: float = b.time - t0
	var want := (Rules.ORDER_DELAY + _said(b)) + 1000.0 / Rules.walk_speed("infantry")
	print("%s  march 1 km at the walk: %s (rules: %s, from a standing start)" % [
		"PASS" if absf(took - want) < 3.0 else "FAIL", Rules.time_text(took), Rules.time_text(want)])

	b.command({"kind": "move", "unit": 0, "pos": inf.pos + Vector2(0, -1000), "angle": -PI / 2.0, "fast": true})
	t0 = b.time

	while inf.has_move or not inf.pending.is_empty():
		if b.time - t0 > 1800.0:
			break
		b._step()
	took = b.time - t0
	want = (Rules.ORDER_DELAY + _said(b)) + 1000.0 / Rules.pace_speed("infantry", "quick")
	print("%s  march 1 km at the full step: %s (rules: %s)" % [
		"PASS" if absf(took - want) < 3.0 else "FAIL", Rules.time_text(took), Rules.time_text(want)])

	# back 100 m: the line walks backwards at half the walk, still facing the enemy
	b.command({"kind": "move", "unit": 0, "pos": inf.pos + Vector2(0, 100), "angle": 0.0, "fast": false})
	t0 = b.time
	var turned := false
	while inf.has_move or not inf.pending.is_empty():
		if b.time - t0 > 1800.0:
			break
		b._step()
		turned = turned or absf(angle_difference(inf.angle, -PI / 2.0)) > 0.0001
	took = b.time - t0
	want = (Rules.ORDER_DELAY + _said(b)) + 100.0 / Rules.BACKWARDS   # it goes all the way: a group stops exactly at its place (6.3)
	print("%s  100 m backwards: %s (rules: %s at %.2f m/s)" % [
		"PASS" if absf(took - want) < 3.0 else "FAIL", Rules.time_text(took), Rules.time_text(want), Rules.BACKWARDS])

	# 200 m to the side: it moves there without turning at all
	b.command({"kind": "move", "unit": 0, "pos": inf.pos + Vector2(200, 0), "angle": 0.0, "fast": false})
	t0 = b.time
	while inf.has_move or not inf.pending.is_empty():
		if b.time - t0 > 3600.0:
			break
		b._step()
		turned = turned or absf(angle_difference(inf.angle, -PI / 2.0)) > 0.0001
	print("%s  no order ever turned the line (it still faces the enemy)" % ("FAIL" if turned else "PASS"))
	quit()


## The time the last order took to be shouted (it reaches the ranks only once it is said).
static func _said(b) -> float:
	return b.speak_secs(b.speech.back()["text"]) if not b.speech.is_empty() else 0.0
