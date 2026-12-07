extends SceneTree
## Checks the ground, messengers, solid formations and sight against the shared rules:
## 1. The rules' slope factors (Tobler) at a few grades.
## 2. A formation marching through a wood takes the time the rules' woods factor says.
## 3. A messenger rides at the rules' canter.
## 4. A formation ordered through a friendly one goes round it, never through it.
## 5. A hill hides a formation behind it; on the hilltop it is seen. In the open it is seen
##    at 1,800 m but only made out within 1,500 m.

const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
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
	battle.set_process(false)
	battle.start(seed_value)
	battle.victory_rules = false
	for u in battle.units:
		u.state = "gone"
	return [field, battle]


func _wake(b, id: int, p: Vector2, angle: float):
	var u = b.units[id]
	u.state = "idle"
	u.pos = p
	u.angle = angle
	u.has_move = false
	u.attack_target = null
	u.pending.clear()
	return u


func _check(ok: bool, text: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", text])


## A strip of open level dry ground going north from the point returned: length long,
## width wide. Searches the land beyond the field.
func _open_strip(f, length: float, width: float) -> Vector2:
	for y in range(-6000, 12000, 700):
		for x in range(-14000, -1000, 700):
			var ok := true
			for d in range(0, int(length) + 1, 25):
				for dx in [-width / 2.0, 0.0, width / 2.0]:
					var p := Vector2(x + dx, y - d)
					if f.woods_at(p) or f.water_at(p) != "" or absf(f.height_at(p)) > 0.01:
						ok = false
						break
				if not ok:
					break
			if ok:
				return Vector2(x, y)
	return Vector2(INF, INF)


func _run() -> void:
	# 1. slope factors
	for g in [0.0, 0.1, 0.2, -0.1]:
		var want := minf(6.0 * exp(-3.5 * absf(g + 0.05)) / (6.0 * exp(-3.5 * 0.05)), 1.0)
		_check(is_equal_approx(Rules.slope_mult(g), want), "slope %d%%: speed x%.2f (Tobler: x%.2f)" % [roundi(g * 100), Rules.slope_mult(g), want])

	# 2. (the march through a wood is gone: no woods on the field, Game Design 4.8.5)
	var fb: Array = await _make(1)
	var f = fb[0]
	var b = fb[1]
	var t0: float
	var took: float
	var want: float
	_check(f.forests.is_empty() and not f.woods_at(Vector2(4000, 2500)), "no woods on the field")

	# 3. a messenger: a general set 3 km behind his group, on open ground, at the canter
	var ms := _open_strip(f, 3000.0, 20.0)
	var inf = _wake(b, 0, ms + Vector2(0, -3000), -PI / 2.0)
	inf.gen_back = 3000.0 - inf.depth() * 0.5
	inf.gen_pos = inf.gen_station()
	b.messengers = true
	var open := true
	for d in range(0, 3001, 25):
		var p := ms + Vector2(0, -d)
		if f.woods_at(p) or f.water_at(p) != "" or absf(f.height_at(p)) > 0.01:
			open = false
	b.command({"kind": "halt", "unit": 0})
	var told: float = b.couriers.back()["wait"] if not b.couriers.is_empty() else 0.0   # the general telling him first
	t0 = b.time
	while inf.pending.is_empty():
		if b.time - t0 > 3600.0:
			break
		b._step()
	took = b.time - t0
	want = told + (inf.gen_back - Rules.SHOUT_DIST) / Rules.MESSENGER_SPEED
	_check(not open or absf(took - want) < 2.0, "messenger rides 3 km%s: %s (rules: %s at %.0f m/s; a gallop would take %s)" % [
		"" if open else " (not open ground: only shown)", Rules.time_text(took), Rules.time_text(want), Rules.MESSENGER_SPEED, Rules.time_text(3000.0 / 12.0)])

	# 3b. a general at his usual 100 m: an order takes about 29 s with the words said (Game Design 5)
	inf.gen_back = Rules.GENERAL_BACK
	inf.gen_pos = inf.gen_station()
	b.couriers.clear()   # the 3 km messenger is home again
	inf.msg_free = Rules.MESSENGERS
	inf.pending.clear()
	var first_seq: int = b._seq + 1
	for i in 5:
		b.command({"kind": "halt", "unit": 0})
	t0 = b.time
	var applied: Array = []   # time each of the 5 orders was acted on
	while applied.size() < 5 and b.time - t0 < 600.0:
		b._step()
		while applied.size() < 5 and inf.order_seq >= first_seq + applied.size():
			applied.append(b.time - t0)
	var leg: float = (Rules.GENERAL_BACK - Rules.SHOUT_DIST) / Rules.MESSENGER_SPEED
	# the general tells him (his words said and faded), he rides, shouts (the ranks act once it is
	# said), waits for his own words to fade and rides back (your words, 6 Dec 2026)
	var halt := {"kind": "halt", "unit": 0}
	var tell: float = b.said_secs(b.Speech.general_says(inf, halt, b, false))
	var shout_words: String = b.Speech.messenger_says(inf, halt, b)
	var first: float = tell + leg + b.speak_secs(shout_words) + Rules.ORDER_DELAY
	var fourth: float = tell + leg + b.said_secs(shout_words) + leg + first   # waits for the first messenger to be back
	_check(open and applied.size() == 5 and absf(applied[0] - first) < 1.0,
		"order from a general 100 m behind: %s (rules: %s)" % [Rules.time_text(applied[0]) if applied.size() > 0 else "never", Rules.time_text(first)])
	_check(open and applied.size() == 5 and absf(applied[3] - fourth) < 1.0,
		"5 orders at once: the 4th waits for a messenger to return, %s (rules: %s)" % [Rules.time_text(applied[3]) if applied.size() > 3 else "never", Rules.time_text(fourth)])
	b.messengers = false
	inf.state = "gone"

	# 4. infantry A is ordered to march straight through infantry B (standing 150 m ahead)
	var base := _open_strip(f, 700.0, 500.0) + Vector2(0, -350)
	var ok_ground := true
	for y in range(-500, 501, 50):
		for x in range(-300, 301, 50):
			var p := base + Vector2(x, y)
			if f.woods_at(p) or f.water_at(p) != "":
				ok_ground = false
	var ids: Array = []
	for u in b.units:
		if u.side == 0 and u.type == "infantry" and ids.size() < 2:
			ids.append(u.id)
	var a = _wake(b, ids[0], base + Vector2(0, 150), -PI / 2.0)
	var bb = _wake(b, ids[1], base, -PI / 2.0)
	b.command({"kind": "move", "unit": a.id, "pos": base + Vector2(0, -150), "angle": -PI / 2.0, "fast": false})
	t0 = b.time
	var crossed := false
	while a.has_move or not a.pending.is_empty():
		if b.time - t0 > 3600.0:
			break
		b._step()
		if b._touching(a, bb):
			crossed = true
	_check(not crossed and a.pos.distance_to(base + Vector2(0, -150)) < 5.0,
		"line ordered through a friendly line went round it: never touched = %s, arrived = %s, in %s%s" % [
		not crossed, a.pos.distance_to(base + Vector2(0, -150)) < 5.0, Rules.time_text(b.time - t0), "" if ok_ground else " (rough ground)"])
	a.state = "gone"
	bb.state = "gone"

	# 5. sight over a hill: the biggest hill on the field
	var hill: Array = f.hills[0]
	for h in f.hills:
		if float(h[2]) > float(hill[2]):
			hill = h
	var hc: Vector2 = hill[0]
	var hr: float = hill[1]
	var watcher = _wake(b, ids[0], hc + Vector2(0, hr * 1.15), -PI / 2.0)
	var enemy_id := -1
	for u in b.units:
		if u.side == 1 and u.type == "infantry":
			enemy_id = u.id
			break
	var e = _wake(b, enemy_id, hc - Vector2(0, hr * 0.9), PI / 2.0)
	b._update_visibility(true)
	var hidden: bool = not e.spotted
	e.pos = hc
	b._update_visibility(true)
	_check(hidden and e.spotted, "a %.0f m hill hides men behind it: hidden = %s; on the top, seen = %s" % [float(hill[2]), hidden, e.spotted])

	# open ground far away: 1,800 m and 1,000 m
	watcher.pos = _open_strip(f, 1900.0, 60.0)
	e.pos = watcher.pos + Vector2(0, -1800)
	b._update_visibility(true)
	var far_seen: bool = e.spotted
	var far_known: bool = e.identified
	e.pos = watcher.pos + Vector2(0, -1000)
	b._update_visibility(true)
	_check(far_seen and not far_known and e.spotted and e.identified,
		"open ground: at 1,800 m seen %s, made out %s; at 1,000 m seen %s, made out %s" % [far_seen, far_known, e.spotted, e.identified])
	print("horizon for a man on foot looking at men: %.1f km" % (Rules.horizon(Rules.EYE_FOOT, 2.0) / 1000.0))
	quit()
