extends SceneTree
## HOLD, PUSH and Force (Game Design 7.3; your specification of 13 Dec 2026, Part 2, built 15 Dec 2026), two
## groups face to face, put straight into each situation:
## 1. No enemy touching: nothing to order (the buttons grey; an order is dropped).
## 2. Touching: neither chosen; nobody moves. HOLD: front blows 0.5 out, 0.5 in, and it never steps forward.
## 3. PUSH at 100% and at 50%: 1 + 0.25 F out, 1 + 0.15 F in. A rank of the enemy files it touches cut down,
##    it steps a rank (1.1 m) forward and shoves them a rank back; blocked behind, they are not shoved.
## 4. Real blows feed it: the men it puts out at the front count toward the next rank.
## 5. A second enemy on its rear: it can still hold or push (no one-enemy rule any more).
## 6. In shield wall it can't push. When no enemy touches it any more, both go dark and Force is 100% again.
const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Rules = preload("res://scripts/rules/rules.gd")


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])


## A fresh battle with only our first infantry and their first, face to face, touching.
func _make(ours: float, theirs: float, ranks_ours := 0, ranks_theirs := 0) -> Array:
	var field = BattlefieldScript.new()
	root.add_child(field)
	var b = BattleScript.new()
	b.field = field
	b.messengers = false
	root.add_child(b)
	await process_frame
	b.set_process(false)
	b.start(4242)
	var a = b.units[0]
	var e = null
	for x in b.units:
		if x.side == 1 and x.type == "infantry":
			e = x
			break
	for u in b.units:
		if u != a and u != e:
			u.state = "gone"
			u.pos = Vector2(-90000 - u.id * 500, -90000)
	a.men = ours
	e.men = theirs
	a.wide = 0
	e.wide = 0
	if ranks_ours > 0:
		a.ranks = ranks_ours
	if ranks_theirs > 0:
		e.ranks = ranks_theirs
	a.w = a.width()
	e.w = e.width()
	e.angle = a.angle + PI
	e.pos = a.pos + a.facing() * (a.depth() * 0.5 + e.depth() * 0.5 + 0.3)
	b.advance(0.2)
	var t_meet: float = b.time
	while not (e in a.engaged) and b.time - t_meet < 10.0:
		b.advance(0.1)   # (a fight starts where men touch: the front men step up to each other first, 3.4c)
	return [field, b, a, e]



func _order(b, a, stance: String, force := 1.0) -> void:
	b.order_stance(a, stance, force)
	b.advance((Rules.ORDER_DELAY + _said(b)) + 0.2)


func _gain(b, a, t: float) -> float:
	var p0: Vector2 = a.pos
	b.advance(t)
	return (a.pos - p0).dot(a.facing())


func _free(s: Array) -> void:
	s[1].free()
	s[0].free()


func _touch(b, u, foe) -> Dictionary:
	for t in u.touches:
		if t["foe"] == foe:
			return t
	return {}


func _run() -> void:
	# 1. nobody touching
	var s: Array = await _make(1000.0, 1000.0)
	var b = s[1]
	var a = s[2]
	var e = s[3]
	_check(b.in_contact(a) and a.stance == "", "touching: lit, neither chosen (%s)" % a.stance)
	var g := _gain(b, a, 30.0)
	_check(absf(g) < 0.05 and a.state == "fighting", "neither: it stands on its line, fighting (%.2f m in 30 s)" % g)
	# 2. HOLD
	_order(b, a, "hold")
	var ta := _touch(b, e, a)
	_check(a.stance == "hold" and is_equal_approx(b.stance_out(a), 0.5) and is_equal_approx(b.stance_in(a), 0.5), "HOLD: 0.5 out, 0.5 in (%s, %.2f, %.2f)" % [a.stance, b.stance_out(a), b.stance_in(a)])
	_check(not ta.is_empty() and absf(b.front_factor(e, a, ta) - 0.5 * b.eff_rows(a) / b.eff_rows(e)) < 0.001, "his front losses to us: rows × 0.5 (%.3f)" % (b.front_factor(e, a, ta) if not ta.is_empty() else -1.0))
	b._clearing(e, a, 1000.0)
	_check(a.push_owed == 0.0 and e.pushed_owed == 0.0, "HOLD never steps into ranks it clears")
	g = _gain(b, a, 20.0)
	_check(absf(g) < 0.05, "HOLD: locked on its line (%.2f m in 20 s)" % g)
	# 3. PUSH
	_order(b, a, "push", 1.0)
	_check(a.stance == "push" and is_equal_approx(b.stance_out(a), 1.25) and is_equal_approx(b.stance_in(a), 1.15), "PUSH 100%%: 1.25 out, 1.15 in (%.3f, %.3f)" % [b.stance_out(a), b.stance_in(a)])
	_order(b, a, "push", 0.5)
	_check(is_equal_approx(a.force, 0.5) and is_equal_approx(b.stance_out(a), 1.125) and is_equal_approx(b.stance_in(a), 1.075), "PUSH 50%%: 1.125 out, 1.075 in (%.3f, %.3f)" % [b.stance_out(a), b.stance_in(a)])
	var files: float = Rules.files_of(int(ceil(e.men)), e.shape())
	var pa: Vector2 = a.pos
	var pe: Vector2 = e.pos
	b._clearing(e, a, files * 2.0 + 1.0)
	b.advance(8.0)
	var ga: float = (a.pos - pa).dot(a.facing())
	var ge: float = (e.pos - pe).dot(a.facing())
	_check(absf(ga - 2.0 * b.rank_step(e)) < 0.15 and absf(ge - 2.0 * b.rank_step(e)) < 0.15, "two ranks of his files cut down: we step %.2f m in, he is shoved %.2f m back (2 × 1.5)" % [ga, ge])
	_check(b._depth(a, e) < 0.3, "they still touch, nobody walks through (%.2f)" % b._depth(a, e))
	_free(s)

	# 3b. blocked behind: he can't be shoved, so he is pressed (3.4d)
	s = await _make(1000.0, 1000.0)
	b = s[1]
	a = s[2]
	e = s[3]
	var r2 = _second(b, e)
	r2.angle = e.angle
	r2.w = r2.width()
	r2.pos = e.pos - e.facing() * (e.depth() * 0.5 + r2.depth() * 0.5 + 0.2)
	b.advance(1.0)
	_order(b, a, "push")
	pe = e.pos
	b._clearing(e, a, Rules.files_of(int(ceil(e.men)), e.shape()) + 1.0)
	_check(a.push_owed > 1.0 and e.pushed_owed == 0.0, "his own men close behind him: he is not shoved back (%.2f owed)" % e.pushed_owed)
	b.advance(8.0)
	_check((e.pos - pe).length() < 0.25, "he stays (%.2f m)" % (e.pos - pe).length())
	_free(s)

	# 4. real blows
	s = await _make(1500.0, 1000.0, 6, 4)
	b = s[1]
	a = s[2]
	e = s[3]
	_order(b, a, "push")
	var lost0: float = e.men
	var pa0: Vector2 = a.pos
	b.advance(120.0)
	var c: float = float(a.cleared.get(e.id, 0.0))
	_check(c > 0.0 or a.push_owed > 0.0 or (a.pos - pa0).dot(a.facing()) > 0.5, "his men put out at the front count toward the next rank (%.2f of %.0f; %.1f of his men down)" % [c, Rules.files_of(int(ceil(e.men)), e.shape()), lost0 - e.men])
	_free(s)

	# 5. an enemy on our rear too
	s = await _make(1000.0, 1000.0)
	b = s[1]
	a = s[2]
	e = s[3]
	r2 = _second(b, e)
	r2.angle = a.angle
	r2.w = r2.width()
	r2.pos = a.pos - a.facing() * (a.depth() * 0.5 + r2.depth() * 0.5 + 0.3)
	b.advance(3.0)
	_order(b, a, "push")
	_check(a.engaged.size() >= 2 and a.stance == "push", "two enemies on us, front and rear: PUSH still taken (%d touching, %s)" % [a.engaged.size(), a.stance])
	_order(b, a, "hold")
	_check(a.stance == "hold", "and HOLD (%s)" % a.stance)
	_free(s)

	# 6. shield wall; the enemy gone
	s = await _make(1000.0, 1000.0)
	b = s[1]
	a = s[2]
	e = s[3]
	a.shield = true
	_order(b, a, "push")
	_check(a.stance != "push", "in shield wall: PUSH refused (%s)" % a.stance)
	a.shield = false
	_order(b, a, "push", 0.4)
	_check(a.stance == "push" and is_equal_approx(a.force, 0.4), "shields down: PUSH at 40% taken")
	e.state = "routing"
	e.fleeing = true
	b.advance(0.5)
	_check(a.stance == "" and a.force == 1.0 and not b.in_contact(a), "the enemy runs: both dark, Force back to 100%% (%s, %.2f)" % [a.stance, a.force])
	_order(b, a, "hold")
	_check(a.stance == "", "no one touching: the order is dropped (%s)" % a.stance)
	_free(s)

	# 7. it falls back itself
	s = await _make(1000.0, 1000.0)
	b = s[1]
	a = s[2]
	_order(b, a, "push", 0.7)
	a.state = "routing"
	b.advance(0.3)
	_check(a.stance == "" and a.force == 1.0, "it falls back: both dark, Force 100%% (%s, %.2f)" % [a.stance, a.force])
	_free(s)
	quit()


func _second(b, e):
	for x in b.units:
		if x.side == e.side and x != e and x.type == "infantry":
			x.state = "idle"
			x.men = 400.0
			return x
	return null


## The time the last order took to be shouted (it reaches the ranks only once it is said).
static func _said(b) -> float:
	return b.speak_secs(b.speech.back()["text"]) if not b.speech.is_empty() else 0.0
