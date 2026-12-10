extends SceneTree
## The engagement slider (Game Design 7.3), with two groups face to face:
## 1. Even numbers: it can hold, not push (the order is refused); nobody moves.
## 2. We outnumber them 1.5 to 1: the slider goes to Push by itself, and we push them back at
##    0.1 × (r − 1) m/s; Hold stops us; Give ground steps us back at 0.1 m/s.
## 3. They outnumber us: only Give ground, and we go back only as they push us. Push refused.
##    When we form deeper, so more of our men stand where the fronts meet (the ratio rises above
##    1), the slider goes to Push again.
## Only the men where the two fronts meet count (7.3, decided 8 Dec 2026, built 9 Dec): the
## bigger group is made deeper, not wider, so the fronts are the same width.
## 4. A second enemy group touches ours from behind: our slider greys; the enemy before us still
##    pushes, and we can't go back through his men behind us (9 and 10 Dec 2026).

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


func _order(b, a, setting: String) -> void:
	b.order_engage(a, setting)
	b.advance((Rules.ORDER_DELAY + _said(b)) + 0.2)


## How far a moved towards the enemy (+) or back (−) in t seconds.
func _gain(b, a, t: float) -> float:
	var p0: Vector2 = a.pos
	b.advance(t)
	return (a.pos - p0).dot(a.facing())


func _free(s: Array) -> void:
	s[1].free()
	s[0].free()


func _run() -> void:
	# 1. even numbers
	var s: Array = await _make(1000.0, 1000.0)
	var b = s[1]
	var a = s[2]
	_check(is_equal_approx(a.ratio, 1.0) and a.engage == "hold", "even numbers: 1 to 1, the slider stands at Hold (%s, %.2f)" % [a.engage, a.ratio])
	_order(b, a, "push")
	_check(a.engage == "hold", "Push refused at 1 to 1 (log: %s)" % b.events[-1])
	var g := _gain(b, a, 30.0)
	_check(absf(g) < 0.01 and a.state == "fighting", "nobody moves (%.2f m in 30 s)" % g)
	_free(s)

	# 2. we outnumber them
	s = await _make(1500.0, 1000.0, 6, 4)
	b = s[1]
	a = s[2]
	var e = s[3]
	_check(a.engage == "push" and e.engage == "give", "1.5 to 1: ours at Push by itself, theirs at Give ground (%s, %s)" % [a.engage, e.engage])
	b.advance(5.0)
	g = _gain(b, a, 60.0)
	var v: float = Rules.PUSH_K * (a.ratio - 1.0) * 60.0
	_check(absf(g - v) < 0.3, "we push them back %.2f m in a minute (0.1 × (r − 1) m/s: %.2f m)" % [g, v])
	_order(b, a, "hold")
	g = _gain(b, a, 30.0)
	_check(a.engage == "hold" and absf(g) < 0.01, "Hold: we stop (%.2f m in 30 s)" % g)
	_order(b, a, "give")
	g = _gain(b, a, 30.0)
	_check(absf(g + Rules.GIVE_GROUND * 30.0) < 0.2, "Give ground: we step back %.2f m in 30 s (0.1 m/s)" % -g)
	_free(s)

	# 3. they outnumber us
	s = await _make(1000.0, 1500.0, 4, 6)
	b = s[1]
	a = s[2]
	e = s[3]
	_check(a.engage == "give", "1 to 1.5: only Give ground (%s)" % a.engage)
	_order(b, a, "push")
	_check(a.engage == "give", "Push refused (log: %s)" % b.events[-1])
	_order(b, a, "hold")
	_check(a.engage == "give", "Hold refused (log: %s)" % b.events[-1])
	e.engage = "hold"
	b.advance(5.0)
	g = _gain(b, a, 30.0)
	_check(absf(g) < 0.01, "they hold: we don't go back of our own (%.2f m)" % g)
	e.engage = "push"
	g = _gain(b, a, 30.0)
	var vp: float = Rules.PUSH_K * (1.5 - 1.0) * 30.0
	_check(absf(-g - vp) < 0.2, "they push: we go back %.2f m in 30 s, at their pace (%.2f m)" % [-g, vp])
	if a.wide > 0:   # we form twice as deep: half as wide, all our men where the fronts meet
		a.wide = a.wide / 2
	else:
		a.ranks *= 2
	a.w = a.width()
	b.advance(0.5)
	_check(a.engage == "push" and a.ratio > 1.0, "we form deeper (%.2f to 1 where the fronts meet): the slider goes to Push by itself" % a.ratio)
	_free(s)

	# 4. a second enemy group touches ours from behind: our slider greys, but the enemy before us,
	#    fighting only us and outnumbering us where the fronts meet, still pushes; with his men
	#    behind us we can't go back, and we never pass through them (10 Dec 2026)
	s = await _make(1000.0, 1500.0, 4, 6)
	b = s[1]
	a = s[2]
	e = s[3]
	var r2 = null
	for x in b.units:
		if x.side == 1 and x != e and x.type == "infantry":
			r2 = x
			break
	r2.state = "idle"
	r2.men = 400.0
	r2.angle = a.angle
	r2.w = r2.width()
	r2.pos = a.pos - a.facing() * (a.depth() * 0.5 + r2.depth() * 0.5 + 0.3)
	b.advance(1.0)
	var p0: Vector2 = a.pos
	b.advance(30.0)
	_check(a.ratio < 0.0 and e.ratio > 1.0 and e.push > 0.0, "an enemy on our rear: our slider greys (%.1f); the enemy before us keeps his (%.2f to 1) and pushes (%.3f m/s)" % [a.ratio, e.ratio, e.push])
	_check(b._depth(a, r2) <= 0.01 and a.pos.distance_to(p0) < 0.35, "pushed against his men behind us, we go back only the 0.3 m gap and never into them (%.2f m)" % a.pos.distance_to(p0))
	_free(s)
	quit()


## The time the last order took to be shouted (it reaches the ranks only once it is said).
static func _said(b) -> float:
	return b.speak_secs(b.speech.back()["text"]) if not b.speech.is_empty() else 0.0
