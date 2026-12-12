extends SceneTree
## Step 5: the mobile unit's route, split and join, and the generals (Game Design 5, 6.5, 6.6).
## 1. A route: they form a column 9 m wide, ride the path at the trot, and form line at its
##    end facing the way they rode, every man still there.
## 2. A route begun while fighting is refused.
## 3. A column riding into an enemy's flank forms line and fights his side.
## 4. A route ending before an enemy: they charge him.
## 5. Riders going sideways are not slowed (each faces the way he rides: 4.5).
## 6. Split: two parts with the right men, names, generals; too small a part refused.
## 7. Join: the part rides up beside the other and they are one again.
## 8. The general's distance: set at once, and the order delay follows it.
## 9. Cancel a route: they form line where they are.
## 10. The friend's copy makes the part split off in the host's battle.
## Run: --headless --path . --script res://tests/route_rules.gd

const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Rules = preload("res://scripts/rules/rules.gd")


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])


## Our mobile unit and their first infantry, only; theirs far off.
func _make() -> Array:
	var field = BattlefieldScript.new()
	root.add_child(field)
	var b = BattleScript.new()
	b.field = field
	b.messengers = false
	b.victory_rules = false
	root.add_child(b)
	await process_frame
	b.set_process(false)
	b.start(4242)
	var m = null
	var e = null
	for x in b.units:
		if x.side == 0 and x.type == "mobile":
			m = x
		if x.side == 1 and x.type == "infantry" and e == null:
			e = x
	for u in b.units:
		if u != m and u != e:
			u.state = "gone"
			u.pos = Vector2(-90000 - u.id * 500, -90000)
	b.ais.clear()
	e.angle = PI / 2.0
	e.pos = m.pos + Vector2(0, -3000)
	b.advance(0.2)
	return [field, b, m, e]


func _free(s: Array) -> void:
	s[1].free()
	s[0].free()


func _run() -> void:
	# 1. a route
	var s: Array = await _make()
	var b = s[1]
	var m = s[2]
	var e = s[3]
	var right := Vector2.from_angle(m.angle + PI / 2.0)
	var fwd: Vector2 = m.facing()
	var men0: int = m.count()
	var p0: Vector2 = m.pos + fwd * (m.depth() * 0.5 + 20.0)
	var p1: Vector2 = p0 + right * 300.0
	var p2: Vector2 = p1 + fwd * 200.0
	b.command({"kind": "route", "unit": m.id, "path": [p0, p0.lerp(p1, 0.5), p1, p1.lerp(p2, 0.5), p2]})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 1.0)
	_check(m.col and absf(m.width() - 9.0) < 0.01, "they form a column %.1f m wide" % m.width())
	b.advance(40.0)
	_check(m.col and m.speed_now > Rules.pace_speed("mobile", "quick") * 0.9, "riding the route at the trot (slowed a little by the ground): %.1f m/s" % m.speed_now)
	for i in 20:
		b.advance(10.0)
	var front: Vector2 = m.pos + m.facing() * m.depth() * 0.5
	_check(not m.col and m.ranks == ceili(float(m.count()) / mini(10, m.count())) and absf(angle_difference(m.angle, fwd.angle())) < 0.05, "at the end they keep their column, %d abreast, facing the way they rode (12 Dec 2026: no forming line; %.1f degrees off)" % [mini(10, m.count()), rad_to_deg(absf(angle_difference(m.angle, fwd.angle())))])
	_check(front.distance_to(p2) < 1.5 and m.count() == men0, "their front where the route ends (%.1f m off), all %d riders" % [front.distance_to(p2), m.count()])
	_check("keep their column" in str(b.events), "the news: they keep their column")
	_free(s)

	# 2. refused while fighting
	s = await _make()
	b = s[1]
	m = s[2]
	e = s[3]
	e.angle = m.angle + PI
	e.pos = m.pos + m.facing() * (m.depth() * 0.5 + e.depth() * 0.5 + 0.3)
	b.begin_fight(m, e)   # (a fight under way: fights start on purpose, 3.4c)
	b.advance(0.3)
	var q: Vector2 = m.pos + right * 300.0
	b.command({"kind": "route", "unit": m.id, "path": [m.pos + right * 10.0, q]})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 0.5)
	_check(not m.col and "get clear" in str(b.events), "a route while fighting is refused")
	_free(s)

	# 3. into an enemy's flank
	s = await _make()
	b = s[1]
	m = s[2]
	e = s[3]
	e.angle = PI / 2.0   # facing south, towards us
	e.pos = m.pos + Vector2(-600.0, -300.0)
	b.advance(0.2)
	var east_end: Vector2 = e.pos + Vector2(e.width() * 0.5, 0.0)
	var start: Vector2 = m.pos + m.facing() * (m.depth() * 0.5 + 10.0)
	var bend: Vector2 = Vector2(east_end.x + 250.0, e.pos.y)
	b.command({"kind": "route", "unit": m.id, "path": [start, Vector2(start.x, bend.y), bend, e.pos]})
	var hit := false
	for i in 300:
		b.advance(1.0)
		for t in e.touches:
			if t["foe"] == m and t["edge"] == "side":
				hit = true
		if hit:
			break
	_check(hit and not m.col, "the column rode into his flank and fights his side, still a column")
	_free(s)

	# 4. charging what stands at the end
	s = await _make()
	b = s[1]
	m = s[2]
	e = s[3]
	e.angle = PI / 2.0
	e.pos = m.pos + m.facing() * 600.0
	b.advance(0.2)
	var a0: Vector2 = m.pos + m.facing() * (m.depth() * 0.5 + 10.0)
	b.command({"kind": "route", "unit": m.id, "path": [a0, a0 + m.facing() * 360.0]})
	var charged := false
	for i in 200:
		b.advance(1.0)
		if not m.col and m.attack_target == e:
			charged = true
			break
	_check(charged, "the route ends before an enemy: they charge him")
	_free(s)

	# 5. sideways, not slowed
	s = await _make()
	b = s[1]
	m = s[2]
	b.command({"kind": "move", "unit": m.id, "pos": m.pos + right * 200.0, "angle": m.angle, "fast": false})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 8.0)
	_check(m.speed_now > Rules.pace_speed("mobile", "walk") * 0.9, "riders going sideways walk at %.2f m/s, the walk (was a fifth of it)" % m.speed_now)
	_free(s)

	# 6. split
	s = await _make()
	b = s[1]
	m = s[2]
	var n0: int = b.units.size()
	b.command({"kind": "split", "unit": m.id, "men": 30})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 0.5)
	_check(b.units.size() == n0, "a part of 30 is refused (at least 50)")
	b.command({"kind": "split", "unit": m.id, "men": 300})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 0.5)
	var p = b.units[-1]
	_check(b.units.size() == n0 + 1 and p.count() == 300 and m.count() == men0 - 300, "split: %s %d riders, %s %d" % [p.name, p.count(), m.name, m.count()])
	_check(p.name != m.name and p.tint != m.tint and p.msg_free == Rules.MESSENGERS, "each part its own name, shade and general with his messengers")
	_check(p.pos.distance_to(m.pos) > 100.0 and absf(p.max_men - 300.0) < 1.0, "the new part stands where its men stood, on the left")
	# 7. join
	b.command({"kind": "join", "unit": p.id, "with": m.id})
	var joined := false
	for i in 200:
		b.advance(1.0)
		if p.state == "gone":
			joined = true
			break
	_check(joined and m.count() == men0 and m.is_active(), "joined again: %s %d riders" % [m.name, m.count()])
	_check(absf(m.max_men - float(men0)) < 1.0, "the joined group counts all its men (%d)" % roundi(m.max_men))
	# 8. the general's distance
	b.command({"kind": "general", "unit": m.id, "back": 200.0})
	_check(m.gen_back == 200.0, "the general set to ride 200 m back, at once")
	var tell: float = 11.0 / b.WORDS_PER_SEC + b.SAY_HOLD + b.SAY_FADE * 0.8
	var shout: float = 7.0 / b.WORDS_PER_SEC + Rules.ORDER_DELAY
	_check(absf(b.order_delay_at(200.0) - (tell + 170.0 / 6.0 + shout)) < 0.01 and absf(b.order_delay_at(100.0) - (tell + 70.0 / 6.0 + shout)) < 0.01, "orders take %.0f s at 200 m, %.0f s at 100 m" % [b.order_delay_at(200.0), b.order_delay_at(100.0)])
	b.command({"kind": "general", "unit": m.id, "back": 5000.0})
	_check(m.gen_back == b.GEN_BACK_MAX, "never further than %d m" % int(b.GEN_BACK_MAX))
	_free(s)

	# 9. cancel a route
	s = await _make()
	b = s[1]
	m = s[2]
	var c0: Vector2 = m.pos + m.facing() * (m.depth() * 0.5 + 10.0)
	b.command({"kind": "route", "unit": m.id, "path": [c0, c0 + right * 800.0]})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 30.0)
	_check(b.cancellable(m) == "route", "riding: Cancel offers the route")
	b.command({"kind": "cancel", "unit": m.id})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 0.5)
	# (your words, 12 Dec 2026: "Just stop them moving, since you cancelled. Whatever position they are
	# in, let them stay in that position. Unless you use the arrangement tab or the move tab")
	var men_at := func() -> PackedFloat32Array: return b.bodies.crowd.bodies(m.id)
	var bm0: PackedFloat32Array = men_at.call()
	var cp: Vector2 = m.pos
	b.advance(10.0)
	var bm1: PackedFloat32Array = men_at.call()
	var most := 0.0
	for i in range(0, mini(bm0.size(), bm1.size()), 3):
		most = maxf(most, Vector2(bm0[i], bm0[i + 1]).distance_to(Vector2(bm1[i], bm1[i + 1])))
	_check(m.col and m.pos.distance_to(cp) < 0.5 and most < 3.0, "cancelled: they stop where they are, still a column (the man who moved most: %.2f m in 10 s, a horse pulling up from the trot)" % most)
	# Move: the column rides there head first, and stays a column
	var to: Vector2 = m.pos + m.facing() * (m.d * 0.5 + 150.0)
	b.command({"kind": "move", "unit": m.id, "pos": to, "fast": false})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 60.0)
	var head: Vector2 = m.pos + m.facing() * m.depth() * 0.5
	_check(not m.col_stopped and head.distance_to(to) < 3.0 and m.ranks == ceili(float(m.count()) / mini(10, m.count())), "moved: they ride there as a column, its head at the place (%.1f m off), %d abreast" % [head.distance_to(to), mini(10, m.count())])
	_free(s)

	# 9b. Halt stops a riding column as it stands, as Cancel does
	s = await _make()
	b = s[1]
	m = s[2]
	b.command({"kind": "route", "unit": m.id, "path": [c0, c0 + right * 800.0]})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 30.0)
	b.command({"kind": "halt", "unit": m.id})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 0.5)
	var hp: Vector2 = m.pos
	b.advance(10.0)
	_check(m.col and m.col_stopped and m.pos.distance_to(hp) < 0.5, "halted: they stop where they are, still a column")
	_free(s)

	# 10. the friend's copy
	s = await _make()
	b = s[1]
	m = s[2]
	b.command({"kind": "split", "unit": m.id, "men": 400})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 0.5)
	var s2: Array = await _make()
	var b2 = s2[1]
	b2.apply_state(b.pack_state(1))
	_check(b2.units.size() == b.units.size() and b2.units[-1].name == b.units[-1].name and b2.units[-1].count() == 400, "the friend's copy has the new part: %s, %d riders" % [b2.units[-1].name, b2.units[-1].count()])
	_free(s2)
	_free(s)
	quit()


## The time the last order took to be shouted (it reaches the ranks only once it is said).
static func _said(b) -> float:
	return b.speak_secs(b.speech.back()["text"]) if not b.speech.is_empty() else 0.0
