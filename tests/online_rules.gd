extends SceneTree
## Online play: every order the game gives reaches the host whole (your words, 13 Dec 2026: "the
## other person can do" all the same things). Each kind of order the battle carries out is
## sent through the host's check as the game sends it; every field must come through unchanged.
## Run: --headless --path . --script res://tests/online_rules.gd
const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Net = preload("res://scripts/net.gd")

var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, text: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", text])
	if not ok:
		fails += 1


func _run() -> void:
	var field = BattlefieldScript.new()
	root.add_child(field)
	var b = BattleScript.new()
	b.field = field
	b.messengers = false
	root.add_child(b)
	await process_frame
	b.set_process(false)
	b.start(4242)
	var mine := []
	for u in b.units:
		if u.side == 0:
			mine.append(u)
	var u = mine[0]
	var other = mine[1]
	var foe = null
	for x in b.units:
		if x.side == 1:
			foe = x
			break
	var net = Net.new()
	net.battle = b
	var seat: int = b.commander(u)
	var p: Vector2 = u.pos + Vector2(0, -50)
	# each order as the game itself sends it
	var orders := [
		{"kind": "move", "unit": u.id, "pos": p, "angle": 1.0, "fast": true},
		{"kind": "attack", "unit": u.id, "target": foe.id, "fast": false},
		{"kind": "halt", "unit": u.id},
		{"kind": "arrange", "unit": u.id, "ranks": 6},
		{"kind": "shape", "unit": u.id, "formation": "wedge"},
		{"kind": "shield", "unit": u.id, "on": true},
		{"kind": "both", "unit": u.id, "on": true},
		{"kind": "stance", "unit": u.id, "stance": "push", "force": 0.5},
		{"kind": "shell", "unit": u.id, "legs": [[0, 0, 0, -1], [1, -1, 0, 3]], "target": foe.id, "colour": 2, "mode": "focus"},
		{"kind": "shell_mode", "unit": u.id, "sel": 0, "mode": "closest"},
		{"kind": "shell_mode", "unit": u.id, "sel": 0, "mode": "focus", "target": foe.id},
		{"kind": "shell_on", "unit": u.id, "sel": 0, "on": false},
		{"kind": "shell_del", "unit": u.id, "sel": 0},
		{"kind": "shell_all", "unit": u.id, "on": true},
		{"kind": "feign", "unit": u.id, "pos": p, "angle": 1.0, "speed": 3.0},
		{"kind": "backstep", "unit": u.id, "pos": p, "angle": 1.0, "speed": 1.0},
		{"kind": "wings", "unit": u.id, "pos": p, "angle": 1.0, "speed": 1.0},
		{"kind": "feign_end", "unit": u.id},
		{"kind": "cancel", "unit": u.id},
		{"kind": "route", "unit": u.id, "path": [u.pos, p, p + Vector2(10, 0)]},
		{"kind": "split", "unit": u.id, "men": 300},
		{"kind": "split", "unit": u.id, "parts": [[0, 4, 0, 50], [0, 4, 50, 100]], "grid": [100, 4]},
		{"kind": "join", "unit": u.id, "with": other.id},
		{"kind": "join_foot", "unit": u.id, "with": [other.id]},
		{"kind": "general", "unit": u.id, "back": 150.0},
		{"kind": "fire_box", "unit": u.id, "pos": p, "angle": 1.0, "w": 40.0, "d": 12.0},
		{"kind": "stop_fire", "unit": u.id},
	]
	var kinds := {}
	for o in orders:
		kinds[o["kind"]] = true
		var c: Dictionary = net.clean_order(o, u.side, seat)
		var whole := not c.is_empty()
		for k in o:
			if k == "fast" and not o.has("fast"):
				continue
			whole = whole and c.has(k) and str(c[k]) == str(o[k])
		_check(whole, "%s: comes through whole (%s)" % [o["kind"], str(c) if not whole else "ok"])
	# every order the battle carries out is in the list above
	var src := FileAccess.get_file_as_string("res://scripts/battle/battle.gd")
	var at := src.find("\tmatch o[\"kind\"]:")
	var end := src.find("\nfunc ", at)
	var re := RegEx.create_from_string("\\n\\t\\t\"([a-z_]+)\"(?:, \"([a-z_]+)\")?:")
	var missing := []
	for m in re.search_all(src.substr(at, end - at)):
		for i in [1, 2]:
			var k := m.get_string(i)
			if k != "" and not kinds.has(k):
				missing.append(k)
	_check(at > 0 and missing.is_empty(), "every order the battle carries out is checked here (missing: %s)" % [missing])
	for k in Net.ORDERS:
		_check(kinds.has(k), "%s, let through online, is checked here" % k)
	# a friend can't give orders to the other side's groups
	_check(net.clean_order({"kind": "halt", "unit": foe.id}, u.side, seat).is_empty(), "an order for the enemy's group is refused")
	net.free()
	b.free()
	field.free()
	print("%d FAILED" % fails if fails else "all passed")
	quit()
