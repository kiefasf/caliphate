extends SceneTree
## The list of shield selections (Game Design 7.4; your checklist and edge cases of 16 Dec 2026), each situation set up
## straight away on our infantry, 400 men, 40 files x 10:
## 1. Colours: each new one the lowest free; × frees its colour; the order carries the colour fixed at the drag.
## 2. OFF keeps it (the men face the front); ON turns them again; × deletes it.
## 3. Activate All / Deactivate All with some ON and some OFF; a card's Shield tab and its two buttons for its own group only.
## 4. Where two ON selections hold a man, the newer turns him.
## 5. Kept from the nearer edges: the back rank stays the back rank as the group thins.
## 6. Too few men: the newest goes OFF, its ON greyed "too few men remaining"; under 100, all OFF.
## 7. Shield wall holds them, lowered they go on as they were.
## 8. Falling back: all OFF, kept; fleeing: all gone, their lights too.
## 9. New ranks, or a split: all gone.
## 10. Lights: a click lights, a second puts out; several at once; OFF keeps its light; × puts it out.
## 11. The target modes: Focus Selected Enemy keeps to the one clicked; Lock to Closest Enemy, switched on the bar, takes the
##     closest, not for 2 m but for 6; skips one running from the field, keeps one falling back; none left, holds.
## 12. The one faced runs: ON, held; in shield wall no tracking.

const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Rules = preload("res://scripts/rules/rules.gd")
const Shell = preload("res://scripts/battle/shell.gd")

const FRONT := [{"line": "row", "at": 0, "a": 0, "b": 39}]
const BACK := [{"line": "row", "at": 9, "a": 0, "b": 39}]
const LEFT := [{"line": "file", "at": 0, "a": 0, "b": 9}]
const RIGHT := [{"line": "file", "at": 39, "a": 0, "b": 9}]


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])


func _make() -> Array:
	var field = BattlefieldScript.new()
	root.add_child(field)
	var b = BattleScript.new()
	b.field = field
	b.messengers = false
	root.add_child(b)
	await process_frame
	b.set_process(false)
	b.start(4242)
	b.ais = []
	var u = b.units[0]
	var u2 = null
	var e = null
	for x in b.units:
		if x.side == 0 and x != u and x.type == "infantry" and u2 == null:
			u2 = x
		elif x.side == 1 and x.type == "infantry" and e == null:
			e = x
	for x in b.units:
		if x != u and x != u2 and x != e:
			x.state = "gone"
			x.pos = Vector2(-90000 - x.id * 500, -90000)
	for g in [u, u2]:
		g.men = 400.0
		g.max_men = 400.0
		g.wide = 40
		g.ranks = 10
		g.w = g.width()
		g.d = g.depth()
	u2.pos = u.pos + Vector2.from_angle(u.angle) * 0.0 + Vector2.from_angle(u.angle + PI / 2.0) * 120.0
	e.pos = u.pos + Vector2(0.0, 1500.0)
	b.advance(0.5)
	return [field, b, u, e, u2]


func _free(s: Array) -> void:
	s[1].free()
	s[0].free()


func _wait(b) -> void:
	b.advance(Rules.ORDER_DELAY + _said(b) + 0.3)


func _add(b, u, legs: Array, target := -1, colour := -1) -> void:
	b.command({"kind": "shell", "unit": u.id, "legs": Shell.to_edges(legs, Shell.grid(u)), "target": target, "colour": colour if colour >= 0 else Shell.free_colour(u)})
	_wait(b)


func _turn(b, u, i: int, on: bool) -> void:
	b.command({"kind": "shell_on", "unit": u.id, "sel": int(u.sels[i]["id"]), "on": on})
	_wait(b)


func _face(b, u, i: int) -> float:
	var pl: PackedFloat32Array = b.bodies.local_places(u, u.count(), false)
	return pl[i * 3 + 2]


func _ons(u) -> Array:
	var out: Array = []
	for s in u.sels:
		out.append(bool(s["on"]))
	return out


func _run() -> void:
	# 1. colours
	var s: Array = await _make()
	var b = s[1]
	var u = s[2]
	var e = s[3]
	var u2 = s[4]
	_add(b, u, LEFT)
	_add(b, u, RIGHT)
	_add(b, u, FRONT)
	_check(u.sels.size() == 3 and int(u.sels[0]["colour"]) == 0 and int(u.sels[1]["colour"]) == 1 and int(u.sels[2]["colour"]) == 2, "three kept, colours 0, 1, 2 (cyan, gold, magenta)")
	b.command({"kind": "shell_del", "unit": u.id, "sel": int(u.sels[0]["id"])})
	_wait(b)
	_check(u.sels.size() == 2 and Shell.free_colour(u) == 0, "× deletes the first: its colour, cyan, is free again")
	_add(b, u, BACK)
	_check(u.sels.size() == 3 and int(u.sels[2]["colour"]) == 0, "the next one takes cyan")
	_add(b, u, [{"line": "row", "at": 2, "a": 0, "b": 5}], -1, 1)
	_check(u.sels.size() == 4 and int(u.sels[3]["colour"]) == 3, "a colour taken since the drag began: it takes the lowest free (lime)")
	_check(Shell.COLOURS[0] == Color("22d3ee") and Shell.COLOURS.size() == Shell.MAX, "12 colours, one for each kept selection")
	_free(s)

	# 2. OFF keeps it, ON again, ×
	s = await _make()
	b = s[1]
	u = s[2]
	_add(b, u, LEFT)
	var i_l := 5 * 40
	_check(absf(_face(b, u, i_l) + PI / 2.0) < 0.01, "ON: the left file faces left")
	_turn(b, u, 0, false)
	_check(u.sels.size() == 1 and not u.sels[0]["on"] and absf(_face(b, u, i_l)) < 0.01, "OFF: kept in the list, the men face the front")
	_turn(b, u, 0, true)
	_check(u.sels[0]["on"] and absf(_face(b, u, i_l) + PI / 2.0) < 0.01, "ON again: they face left")
	b.command({"kind": "shell_del", "unit": u.id, "sel": int(u.sels[0]["id"])})
	_wait(b)
	_check(u.sels.is_empty() and absf(_face(b, u, i_l)) < 0.01, "×: gone from the list, the men face the front")
	_free(s)

	# 3. Activate All / Deactivate All, mixed; only the card's own group (your words, 16 Dec 2026: "Keep Activate All /
	#    Deactivate All scoped to that card's group only"), its Shield tab showing only its own bars though both are selected
	s = await _make()
	b = s[1]
	u = s[2]
	u2 = s[4]
	_add(b, u, LEFT)
	_add(b, u, RIGHT)
	_add(b, u, FRONT)
	_add(b, u2, BACK)
	_turn(b, u, 1, false)
	_check(_ons(u) == [true, false, true], "some ON, some OFF: %s" % str(_ons(u)))
	u.selected = true
	u2.selected = true
	var layer := CanvasLayer.new()
	root.add_child(layer)
	var pop = preload("res://scripts/battle/order_popup.gd").new()
	pop.battle = b
	layer.add_child(pop)
	b.popup = pop
	pop.open(u, Vector2(400, 300), Rect2(380, 280, 40, 40))
	pop._tab = 6
	pop._fill()
	var bars := 0
	var other_named := false
	var off_all = null
	for n in _all_nodes(b.popup):
		if n is Button and n.text == "Lock to closest enemy":
			bars += 1
		if n is Label and String(n.text).contains(u2.name):
			other_named = true
		if n is Button and n.text == "Deactivate All":
			off_all = n
	_check(bars == 3 and not other_named, "%s's Shield tab, %s selected too: its own %d bars only, no %s" % [u.name, u2.name, bars, u2.name])
	off_all.pressed.emit()
	b.advance(0.2)
	_check(b.order_on_way(u, "shell_all") != null and b.order_on_way(u2, "shell_all") == null, "Deactivate All on its card: an order to %s alone" % u.name)
	pop.close()
	b.popup = null
	layer.free()
	_wait(b)
	b.advance(5.0)
	_check(_ons(u) == [false, false, false] and _ons(u2) == [true], "every one of its own OFF, still kept; %s's still ON (%s, %s)" % [u2.name, str(_ons(u)), str(_ons(u2))])
	b.command({"kind": "shell_all", "unit": u.id, "on": true})
	_wait(b)
	b.advance(5.0)
	_check(_ons(u) == [true, true, true] and _ons(u2) == [true], "Activate All: every one of its own ON")
	_free(s)

	# 4. the newer turns a man two hold
	s = await _make()
	b = s[1]
	u = s[2]
	_add(b, u, FRONT)
	_add(b, u, LEFT)
	_check(absf(_face(b, u, 0) + PI / 2.0) < 0.01 and absf(_face(b, u, 20)) < 0.01, "the front-left man, in both: he faces left, as the newer says (%.2f)" % _face(b, u, 0))
	_free(s)

	# 5. kept from the nearer edges
	s = await _make()
	b = s[1]
	u = s[2]
	_add(b, u, BACK)
	_check(u.sels[0]["legs"][0][1] == -1, "the back rank is kept as the last rank (-1)")
	u.men = 320.0
	u.ranks = 8
	u.w = u.width()
	u.d = u.depth()
	b.advance(0.3)
	var g: Vector3i = Shell.grid(u)
	var m: Dictionary = b.shield_men(u)
	var all_back := m.size() == g.x
	for i in m:
		all_back = all_back and int(i) / g.x == g.y - 1
	_check(g.y == 8 and all_back, "80 fallen, 8 ranks now: the selection is still the back rank (%d men, rank %d of %d)" % [m.size(), g.y, g.y])
	_free(s)

	# 6. too few men
	s = await _make()
	b = s[1]
	u = s[2]
	u.men = 480.0
	u.max_men = 480.0
	u.ranks = 12
	u.w = u.width()
	u.d = u.depth()
	b.advance(0.3)
	var top: Array = []
	var bottom: Array = []
	for r in 5:
		top.append({"line": "row", "at": r, "a": 0, "b": 39})
		bottom.append({"line": "row", "at": 11 - r, "a": 0, "b": 39})
	_add(b, u, top)
	_add(b, u, bottom)
	_check(_ons(u) == [true, true] and b.shield_men(u).size() == 400, "12 ranks: the front five and the back five, both ON, two ranks between them left out")
	u.men = 400.0
	u.ranks = 10
	u.w = u.width()
	u.d = u.depth()
	b.advance(0.3)
	_check(_ons(u) == [true, false], "80 fallen, 10 ranks: both would hold every man, so the newer goes OFF by itself (%s)" % str(_ons(u)))
	_check(b._sel_why(u, u.sels[1]) == "too few men remaining", "its ON greyed: \"%s\"" % b._sel_why(u, u.sels[1]))
	_turn(b, u, 1, true)
	_check(_ons(u) == [true, false], "an ON order for it anyway is refused")
	u.men = 90.0
	b.advance(0.3)
	_check(_ons(u) == [false, false] and b._sel_why(u, u.sels[0]) == "too few men remaining", "90 left: every one OFF, kept, greyed (\"%s\")" % b._sel_why(u, u.sels[0]))
	_free(s)

	# 7. the shield wall holds them
	s = await _make()
	b = s[1]
	u = s[2]
	_add(b, u, LEFT)
	_add(b, u, RIGHT)
	_turn(b, u, 1, false)
	b.command({"kind": "shield", "unit": u.id, "on": true})
	_wait(b)
	_check(u.shield and not b.has_shields(u) and _ons(u) == [true, false] and absf(_face(b, u, 200)) < 0.01, "Shield wall up: the selections are held, the men stand as the wall does, the list as it was")
	b.command({"kind": "shield", "unit": u.id, "on": false})
	_wait(b)
	_check(not u.shield and _ons(u) == [true, false] and absf(_face(b, u, 200) + PI / 2.0) < 0.01, "Shield wall lowered: the left one ON again, the right one still OFF")
	_free(s)

	# 8. falling back, fleeing
	s = await _make()
	b = s[1]
	u = s[2]
	_add(b, u, LEFT)
	_add(b, u, RIGHT)
	b.pin_toggle(u, int(u.sels[0]["id"]))
	u.state = "routing"
	b.advance(0.3)
	_check(_ons(u) == [false, false] and u.sels.size() == 2, "falling back: every one OFF, both kept")
	u.fleeing = true
	b.advance(0.3)
	_check(u.sels.is_empty() and b.pinned.is_empty(), "fleeing: all gone, and their lights")
	_free(s)

	# 9. new ranks; a split
	s = await _make()
	b = s[1]
	u = s[2]
	_add(b, u, LEFT)
	b.command({"kind": "arrange", "unit": u.id, "ranks": 8})
	_wait(b)
	b.advance(2.0)
	_check(u.ranks == 8 and u.sels.is_empty(), "formed 8 deep: the list is cleared")
	b.command({"kind": "arrange", "unit": u.id, "ranks": 10})
	_wait(b)
	b.advance(30.0)
	_add(b, u, RIGHT)
	var before: int = b.units.size()
	b._split_foot(u, {"grid": [40, 10], "parts": [[0, 20, 0, 10], [20, 40, 0, 10]]})
	_check(b.units.size() == before + 1 and u.sels.is_empty() and b.units.back().sels.is_empty(), "split in two: neither part keeps any")
	_free(s)

	# 10. lights
	s = await _make()
	b = s[1]
	u = s[2]
	_add(b, u, LEFT)
	_add(b, u, RIGHT)
	var a0: int = int(u.sels[0]["id"])
	var a1: int = int(u.sels[1]["id"])
	b.pin_toggle(u, a0)
	b.pin_toggle(u, a1)
	_check(b.is_pinned(u, a0) and b.is_pinned(u, a1), "two bars clicked: both lit at once")
	b.pin_toggle(u, a0)
	_check(not b.is_pinned(u, a0) and b.is_pinned(u, a1), "the first clicked again: its light out, the other's kept")
	_turn(b, u, 1, false)
	_check(b.is_pinned(u, a1), "the lit one OFF: still lit (fainter)")
	b.command({"kind": "shell_del", "unit": u.id, "sel": a1})
	_wait(b)
	_check(not b.is_pinned(u, a1) and b.pinned.is_empty(), "×: its light goes")
	_free(s)

	# 11. the target modes (your words, 16 Dec 2026): Focus Selected Enemy, Lock to Closest Enemy, held facings
	s = await _make()
	b = s[1]
	u = s[2]
	e = s[3]
	var e2 = null
	for x in b.units:
		if x.side == 1 and x != e and x.type == "infantry" and e2 == null:
			e2 = x
	var right: Vector2 = Vector2.from_angle(u.angle + PI / 2.0)
	for x in [e, e2]:
		x.state = "idle"
		x.has_move = false
		x.attack_target = null
		x.spotted = true
		x.seen = [true, true]
	e.pos = u.pos + right * 150.0 + u.facing() * 40.0
	e2.pos = u.pos + right * 110.0 - u.facing() * 40.0
	b.advance(0.2)
	_add(b, u, RIGHT, e.id)
	var i_r: int = 5 * 40 + 39
	var at_r: Vector2 = u.pos + Vector2(u.w * 0.5 - 0.5, -u.d * 0.5 + 5.5 * 1.5).rotated(u.angle + PI / 2.0)
	var to_e: float = wrapf((e.pos - at_r).angle() - u.angle, -PI, PI)
	_check(String(u.sels[0]["mode"]) == "focus" and absf(_face(b, u, i_r) - to_e) < 0.05, "Focus Selected Enemy: they face the one clicked, though another stands closer (%.2f, %.2f)" % [_face(b, u, i_r), to_e])
	b.command({"kind": "shell_mode", "unit": u.id, "sel": int(u.sels[0]["id"]), "mode": "closest"})
	_wait(b)
	_check(u.sels.size() == 1 and String(u.sels[0]["mode"]) == "closest" and int(u.sels[0]["cur"]) == e2.id, "switched on the same bar, by messenger: now the closest (%d)" % int(u.sels[0]["cur"]))
	# the other comes 2 m nearer than him: not enough to switch; 6 m nearer: it switches
	var d2: float = b._dist_to_block(Shell.centre(u, Shell.legs_now(u, u.sels[0]["legs"])), e2)
	var c0: Vector2 = Shell.centre(u, Shell.legs_now(u, u.sels[0]["legs"]))
	while b._dist_to_block(c0, e) > d2 - 2.0:
		e.pos -= (e.pos - c0).normalized() * 0.1
	b.advance(0.3)
	_check(int(u.sels[0]["cur"]) == e2.id, "another 2 m nearer: they stay on the one they face (no flipping back and forth)")
	while b._dist_to_block(c0, e) > d2 - 6.0:
		e.pos -= (e.pos - c0).normalized() * 0.1
	b.advance(0.3)
	_check(int(u.sels[0]["cur"]) == e.id, "6 m nearer: they turn to him")
	# OFF: they face the front, the mode kept; ON: they turn again
	_turn(b, u, 0, false)
	_check(absf(_face(b, u, i_r)) < 0.01 and String(u.sels[0]["mode"]) == "closest", "OFF: they face the front, the mode kept")
	_turn(b, u, 0, true)
	# he runs from the field: skipped; the other falling back: still faced
	e.state = "routing"
	e.fleeing = true
	e2.state = "routing"
	e2.fleeing = false
	b.advance(0.3)
	_check(int(u.sels[0]["cur"]) == e2.id and u.sels[0]["on"], "the near one runs from the field: skipped; the other falling back is still faced, ON")
	# none left: they hold their last facing
	var f0: float = _face(b, u, i_r)
	e2.state = "gone"
	b.advance(0.3)
	_check(u.sels[0]["on"] and absf(_face(b, u, i_r) - f0) < 0.01, "no enemy left: they hold their last facing, ON (%.2f)" % _face(b, u, i_r))
	_free(s)

	# 12. Focus: the one faced runs from the field: they hold their last facing until you choose again
	s = await _make()
	b = s[1]
	u = s[2]
	e = s[3]
	e.state = "idle"
	e.pos = u.pos + Vector2.from_angle(u.angle + PI / 2.0) * 150.0
	_add(b, u, RIGHT, e.id)
	_add(b, u, LEFT)
	f0 = _face(b, u, 5 * 40 + 39)
	e.state = "routing"
	e.fleeing = true
	e.pos += u.facing() * 200.0
	b.advance(0.3)
	_check(_ons(u) == [true, true] and absf(_face(b, u, 5 * 40 + 39) - f0) < 0.01, "the enemy it faced runs: it stays ON, holding its last facing; the other still ON")
	# a shield wall: no turning while it stands
	e.state = "idle"
	e.fleeing = false
	b.command({"kind": "shell_mode", "unit": u.id, "sel": int(u.sels[0]["id"]), "mode": "closest"})
	_wait(b)
	b.command({"kind": "shield", "unit": u.id, "on": true})
	_wait(b)
	var aim0: Array = u.sels[0]["aim"].duplicate()
	e.pos += u.facing() * -300.0
	b.advance(1.0)
	_check(u.sels[0]["aim"] == aim0, "in shield wall the selection does not track him")
	_free(s)
	quit()



static func _all_nodes(n: Node) -> Array:
	var out: Array = [n]
	for c in n.get_children():
		out.append_array(_all_nodes(c))
	return out

static func _said(b) -> float:
	return b.speak_secs(b.speech.back()["text"]) if not b.speech.is_empty() else 0.0
