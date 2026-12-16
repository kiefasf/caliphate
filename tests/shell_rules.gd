extends SceneTree
## Shield selections (Game Design 7.4; your specification of 13 Dec 2026, Parts 4 and 6, built 15 Dec 2026; so named 16
## Dec 2026), each
## situation set up straight away:
## 1. Who may: under 100 men, or too thin for a core, refused; the order goes by messenger.
## 2. A U selection (left, front, right), outward: the men on the sides face out, the front men forward; out of the
##    Effective Rows go the turned men and the two side files.
## 3. Struck on its left side by an enemy: the turned men take him on their front, at HOLD (0.5), not the side rate.
##    Struck from behind (none turned there): the full rear rate.
## 4. Archers on its right: the right file's men hold their shields to them (fewer hit).
## 5. Facing one enemy: the men turn to his centre, and turn again as he moves; he runs: that selection goes OFF, kept.
## 6. It marches with the group, every man in the block; opening Split and falling back put it OFF, kept.

const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Rules = preload("res://scripts/rules/rules.gd")
const Shell = preload("res://scripts/battle/shell.gd")


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])


## Our infantry (400 men, 40 files x 10) alone; the enemy infantry and archers far off.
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
	b.ais = []   # (the enemy's commander off: each situation is set by hand)
	var u = b.units[0]
	var e = null
	var ar = null
	for x in b.units:
		if x.side == 1 and x.type == "infantry" and e == null:
			e = x
		elif x.side == 1 and x.type == "archers" and ar == null:
			ar = x
	var far := 0
	for x in b.units:
		if x != u and x != e and x != ar:
			x.state = "gone"
			x.pos = Vector2(-90000 - x.id * 500, -90000)
	u.men = 400.0
	u.max_men = 400.0
	u.wide = 40
	u.ranks = 10
	u.w = u.width()
	u.d = u.depth()
	for x in [e, ar]:
		x.pos = u.pos + Vector2(far * 300.0 - 150.0, 1500.0)
		far += 1
	b.advance(0.5)
	return [field, b, u, e, ar]


func _free(s: Array) -> void:
	s[1].free()
	s[0].free()


func _order(b, u, legs: Array, target := -1) -> void:
	b.command({"kind": "shell", "unit": u.id, "legs": Shell.to_edges(legs, Shell.grid(u)), "target": target})
	b.advance(Rules.ORDER_DELAY + _said(b) + 0.3)


const U_LEGS := [{"line": "file", "at": 0, "a": 9, "b": 0}, {"line": "row", "at": 0, "a": 0, "b": 39}, {"line": "file", "at": 39, "a": 0, "b": 9}]


## The way man i of u faces, against the group (from his place).
func _face(b, u, i: int) -> float:
	var pl: PackedFloat32Array = b.bodies.local_places(u, u.count(), false)
	return pl[i * 3 + 2]


func _run() -> void:
	var s: Array = await _make()
	var b = s[1]
	var u = s[2]
	var e = s[3]
	var ar = s[4]
	# 1. who may
	var small_men: float = u.men
	u.men = 90.0
	_check(Shell.why_not(u) != "", "90 men: none (%s)" % Shell.why_not(u))
	u.men = small_men
	_check(Shell.why_not(u) == "", "400 men, 40 x 10: one may be drawn")
	_check(not Shell.core_left(u, [{"line": "row", "at": 0, "a": 0, "b": 39}, {"line": "file", "at": 39, "a": 0, "b": 9}, {"line": "row", "at": 9, "a": 39, "b": 0}, {"line": "file", "at": 0, "a": 9, "b": 0}]) == false, "a closed ring leaves a core (%d of 400 in it)" % Shell.men(u, [{"line": "row", "at": 0, "a": 0, "b": 39}, {"line": "file", "at": 39, "a": 0, "b": 9}, {"line": "row", "at": 9, "a": 39, "b": 0}, {"line": "file", "at": 0, "a": 9, "b": 0}]).size())
	# 1b. any men, the middle too, turning anywhere (your words, 15 Dec 2026): a stroke along row 6 from file 10 to file
	# 25, turned at that man and on up file 25 to rank 2. Outward: row 6 of 10 (the back half) faces the back, file 25
	# of 40 (the right half) right; the man where they turn out between them
	var mid_legs := [{"line": "row", "at": 6, "a": 10, "b": 25}, {"line": "file", "at": 25, "a": 6, "b": 2}]
	var mid_m: Dictionary = Shell.men(u, mid_legs)
	var g0: Vector3i = Shell.grid(u)
	var ok_mid: bool = mid_m.size() == 16 + 5 - 1
	ok_mid = ok_mid and is_equal_approx(absf(float(mid_m[6 * g0.x + 12])), PI) and is_equal_approx(float(mid_m[4 * g0.x + 25]), PI / 2.0)
	ok_mid = ok_mid and absf(wrapf(float(mid_m[6 * g0.x + 25]) - PI * 0.75, -PI, PI)) < 0.01
	_check(ok_mid, "the middle: a row and a file turned within it, %d men; row 6 faces the back, file 25 right, the man where they turn %d°" % [mid_m.size(), roundi(rad_to_deg(float(mid_m.get(6 * g0.x + 25, 0.0))))])
	var pk: Array = Shell.legs_now(u, Shell.to_edges(mid_legs, Shell.grid(u)))
	_check(pk == mid_legs, "kept from the nearer edges, it comes back whole (%s)" % str(Shell.to_edges(mid_legs, Shell.grid(u))))
	# 2. a U selection, outward
	var rows0: float = b.eff_rows(u)
	b.command({"kind": "shell", "unit": u.id, "legs": Shell.to_edges(U_LEGS, Shell.grid(u)), "target": -1})
	b.advance(0.2)
	_check(u.sels.is_empty() and b.order_on_way(u, "shell") != null, "the order is on its way first")
	b.advance(Rules.ORDER_DELAY + _said(b) + 0.3)
	var m: Dictionary = b.shield_men(u)
	_check(u.sels.size() == 1 and u.sels[0]["legs"].size() == 3 and m.size() == 40 + 2 * 9, "it arrives: the selection holds %d men (40 + 9 + 9)" % m.size())
	_check(absf(_face(b, u, 40 * 5) + PI / 2.0) < 0.01 and absf(_face(b, u, 40 * 5 + 39) - PI / 2.0) < 0.01 and absf(_face(b, u, 20)) < 0.01, "the left file faces left, the right file right, the front forward (%.2f, %.2f, %.2f)" % [_face(b, u, 200), _face(b, u, 239), _face(b, u, 20)])
	var want: float = (400.0 - 18.0) / 38.0
	_check(absf(b.eff_rows(u) - want) < 0.01, "Effective Rows %.2f: without the 18 turned men and the 2 side files ((400 - 18) / 38 = %.2f; %.2f before)" % [b.eff_rows(u), want, rows0])
	# 3. struck on its left side
	e.state = "idle"
	e.men = 300.0
	e.wide = 10
	e.ranks = 30
	e.w = e.width()
	e.d = e.depth()
	var left_dir: Vector2 = Vector2.from_angle(u.angle - PI / 2.0)
	e.angle = (-left_dir).angle()
	e.pos = u.pos + left_dir * (u.w * 0.5 + e.d * 0.5 + 0.3)
	b.begin_fight(u, e)
	var t0: float = b.time
	while b.time - t0 < 20.0 and not b.in_contact(u):
		b.advance(0.1)
	b.advance(5.0)
	var shell_front := 0.0
	var plain_side := 0.0
	var ff := -1.0
	for t in u.touches:
		if t["foe"] == e and t["edge"] == "front":
			shell_front += float(t["foe_men"])
			ff = b.front_factor(u, e, t)
		if t["foe"] == e and t["edge"] == "side":
			plain_side += float(t["foe_men"])
	_check(shell_front > 0.0 and plain_side <= shell_front * 0.1, "struck on the left: %.0f of his men strike our shell men on their front, %.0f on a side" % [shell_front, plain_side])
	_check(absf(ff - 0.5) < 0.001, "and they fight at HOLD: his blows on them x%.2f (0.5)" % ff)
	var lost0: float = u.men
	b.advance(60.0)
	var with_shell: float = lost0 - u.men
	_check(with_shell < shell_front * 0.01 * 2.0 + 1.0, "a minute of it: %.2f of ours down (at the side rate it would be about %.0f)" % [with_shell, shell_front * Rules.KILL["side"]])
	_free(s)

	# 3b. the same group, no shell on its back: struck from behind, the full rear rate
	s = await _make()
	b = s[1]
	u = s[2]
	e = s[3]
	await _order(b, u, U_LEGS)
	# (already fighting one at its front, so it faces him: your words, "If `Attacker B` arrives from another direction, do not
	# turn toward `Attacker B`")
	var ef = null
	for x in b.units:
		if x.side == 1 and x != e and x.type == "infantry" and ef == null:
			ef = x
	ef.state = "idle"
	ef.men = 300.0
	ef.wide = 30
	ef.ranks = 10
	ef.w = ef.width()
	ef.d = ef.depth()
	ef.angle = u.angle + PI
	ef.pos = u.pos + u.facing() * (u.d * 0.5 + ef.d * 0.5 + 0.3)
	b.bodies.place_all()
	b.begin_fight(u, ef)
	t0 = b.time
	while b.time - t0 < 20.0 and u.face_lock != ef.id:
		b.advance(0.1)
	e.state = "idle"
	e.men = 300.0
	e.wide = 30
	e.ranks = 10
	e.w = e.width()
	e.d = e.depth()
	e.angle = u.angle
	e.pos = u.pos - u.facing() * (u.d * 0.5 + e.d * 0.5 + 0.3)
	b.begin_fight(u, e)
	t0 = b.time
	while b.time - t0 < 20.0 and not b.in_contact(u):
		b.advance(0.1)
	b.advance(5.0)
	var rear := 0.0
	for t in u.touches:
		if t["foe"] == e and t["edge"] == "rear":
			rear += float(t["foe_men"])
	_check(rear > 0.0, "struck from behind, where it has no shell: %.0f of his men on our rear, at the rear rate" % rear)
	_free(s)

	# 4. archers on its right
	s = await _make()
	b = s[1]
	u = s[2]
	ar = s[4]
	var right_dir: Vector2 = Vector2.from_angle(u.angle + PI / 2.0)
	ar.state = "idle"
	ar.pos = u.pos + right_dir * 200.0
	var c0: float = b.arrow_chance(ar, u, 200.0)
	await _order(b, u, U_LEGS)
	var c1: float = b.arrow_chance(ar, u, 200.0)
	var share: float = 10.0 / 400.0
	_check(c1 < c0 and absf(c1 - (c0 * (1.0 - share) + c0 * Rules.SHIELD_FAR * share)) < c0 * 0.02, "arrows from its right: the 10 men of the right shell hold their shields to them (chance %.5f, was %.5f)" % [c1, c0])
	_free(s)

	# 5. facing one enemy
	s = await _make()
	b = s[1]
	u = s[2]
	e = s[3]
	e.state = "idle"
	e.pos = u.pos + Vector2.from_angle(u.angle + PI / 2.0) * 150.0
	await _order(b, u, [{"line": "file", "at": 39, "a": 0, "b": 9}], e.id)
	var i_r: int = 5 * 40 + 39
	var want_a: float = wrapf((e.pos - (u.pos + Vector2(u.w * 0.5 - 0.5, -u.d * 0.5 + 5.5 * 1.5).rotated(u.angle + PI / 2.0))).angle() - u.angle, -PI, PI)
	_check(int(u.sels[0]["target"]) == e.id and absf(_face(b, u, i_r) - want_a) < 0.02, "facing him: the right file turns to his centre (%.2f, %.2f)" % [_face(b, u, i_r), want_a])
	var f0: float = _face(b, u, i_r)
	e.pos += u.facing() * 120.0
	b.advance(0.5)
	_check(absf(_face(b, u, i_r) - f0) > 0.3, "he moves: they turn after him (%.2f to %.2f)" % [f0, _face(b, u, i_r)])
	var f1: float = _face(b, u, i_r)
	e.state = "routing"
	e.fleeing = true
	b.advance(0.3)
	_check(u.sels.size() == 1 and u.sels[0]["on"] and absf(_face(b, u, i_r) - f1) < 0.01, "he runs from the field: they hold their last facing (your words, 16 Dec 2026: \"hold last facing until the player picks a new target\")")
	_free(s)

	# 6. on the march; falling back; Split
	s = await _make()
	b = s[1]
	u = s[2]
	await _order(b, u, U_LEGS)
	b.command({"kind": "move", "unit": u.id, "pos": u.pos + u.facing() * 60.0, "fast": false})
	b.advance(Rules.ORDER_DELAY + _said(b) + 30.0)
	var worst := 0.0
	var pl: PackedFloat32Array = b.bodies.local_places(u, u.count(), false)
	var mm: PackedFloat32Array = b.bodies.men_now(u)
	for i in u.count():
		var at: Vector2 = u.pos + Vector2(pl[i * 3], pl[i * 3 + 1]).rotated(u.angle + PI / 2.0)
		worst = maxf(worst, at.distance_to(Vector2(mm[i * 3], mm[i * 3 + 1])))
	_check(b.has_shields(u) and worst < 1.5, "it marches with the group, the selection up, every man within %.2f m of his place" % worst)
	b.begin_split(u, 2)
	b.cancel_split()
	b.advance(Rules.ORDER_DELAY + _said(b) + 0.3)
	_check(not b.has_shields(u) and u.sels.size() == 1, "opening Split puts it OFF, kept")
	b.command({"kind": "shell_on", "unit": u.id, "sel": int(u.sels[0]["id"]), "on": true})
	b.advance(Rules.ORDER_DELAY + _said(b) + 0.3)
	_check(b.has_shields(u), "ON again")
	u.stance = "hold"
	u.state = "routing"
	b.advance(0.3)
	_check(not b.has_shields(u) and u.sels.size() == 1 and not u.sels[0]["on"], "falling back puts it OFF, kept")
	_free(s)
	quit()


static func _said(b) -> float:
	return b.speak_secs(b.speech.back()["text"]) if not b.speech.is_empty() else 0.0
