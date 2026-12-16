extends SceneTree
## The first attacker's facing lock (Game Design 7.4a; your words of 16 Dec 2026), set straight into the situation:
## our line, 40 files by 10 ranks, standing; an enemy group sent at its left end.
## 1. Struck first on its left end, every man turns on his own spot to face him: nobody walks, the grid stays 40 by 10
##    on the same ground (your words: "every man turns left on his existing `place[i]` coordinate without reshaping").
## 2. The fight counts that end as its front: his blows land on its front, its rows behind count 40 deep.
## 3. A second enemy strikes its old front: it does not turn; he strikes its side.
## 4. The first runs from the field: the lock goes to the second, still touching, and the men turn to him.
## 5. Your order (a move) ends the lock: the men face its front again.
## 6. A shield wall never turns.

const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Rules = preload("res://scripts/rules/rules.gd")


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
	var u = b.units[0]
	var foes: Array = []
	for x in b.units:
		if x.side == 1 and x.type == "infantry" and foes.size() < 2:
			foes.append(x)
	var keep = null
	for x in b.units:
		if x.side == 1 and not x in foes and keep == null:
			keep = x
			x.pos = u.pos + Vector2(0, 3000)
			continue
		if x != u and not x in foes:
			x.state = "gone"
			x.pos = Vector2(-90000 - x.id * 500, -90000)
	u.men = 400.0
	u.max_men = 400.0
	u.wide = 40
	u.ranks = 10
	u.w = u.width()
	u.d = u.depth()
	for e in foes:
		e.men = 100.0
		e.max_men = 100.0
		e.wide = 10
		e.ranks = 10
		e.w = e.width()
		e.d = e.depth()
		e.has_move = false
		e.attack_target = null
	var left: Vector2 = Vector2.from_angle(u.angle - PI / 2.0)
	foes[0].angle = (-left).angle()
	foes[0].pos = u.pos + left * (u.w * 0.5 + foes[0].d * 0.5 + 6.0)
	foes[1].pos = u.pos + Vector2(0, 6000)
	b.bodies.place_all()
	b.advance(0.5)
	return [field, b, u, foes[0], foes[1]]


func _free(s: Array) -> void:
	s[1].free()
	s[0].free()


func _men(b, u) -> PackedFloat32Array:
	return b.bodies.men_now(u)


func _run() -> void:
	var s: Array = await _make()
	var b = s[1]
	var u = s[2]
	var a = s[3]
	var c = s[4]
	var at0: Vector2 = u.pos
	b.command({"kind": "attack", "unit": a.id, "target": u.id, "fast": false})
	var t0: float = b.time
	while b.time - t0 < 60.0 and u.face_lock < 0:
		b.advance(0.1)
	var p0: Vector2 = u.pos
	var before: PackedFloat32Array = _men(b, u)
	b.advance(2.0)
	var moved: Vector2 = u.pos - p0
	var after: PackedFloat32Array = _men(b, u)
	var walked := 0.0
	var facing := 0
	var fa: float = b.fight_angle(u)
	var n: int = mini(before.size(), after.size()) / 3
	for i in n:
		if i % 40 != 0:   # (the end file facing him steps up to him)
			walked = maxf(walked, (Vector2(before[i * 3], before[i * 3 + 1]) + moved).distance_to(Vector2(after[i * 3], after[i * 3 + 1])))
		if absf(angle_difference(after[i * 3 + 2], fa)) < 0.35:
			facing += 1
	_check(u.face_lock == a.id and u.face_q == -1, "struck first on its left end, it locks on him and its men turn left (lock %d, quarter %d)" % [u.face_lock, u.face_q])
	_check(facing >= n - 2, "every man faces him within 2 s (%d of %d)" % [facing, n])
	_check(u.wide == 40 and u.ranks == 10 and absf(u.angle - b.units[0].angle) < 0.001, "the grid stays 40 by 10, the block unturned")
	_check(walked < 1.0, "nobody walks to a new place: the most a man behind the end facing him moved in 2 s, beyond the block closing up to him, %.2f m (leaning in)" % walked)
	_check(u.pos.distance_to(at0) < 3.0, "the block stays on its ground (%.2f m: closing the last gap to him)" % u.pos.distance_to(at0))
	var fr: String = ""
	for t in u.touches:
		if t["foe"] == a and t["foe_men"] > 0.0:
			fr = t["edge"]
	_check(fr == "front", "his blows land on its front now (%s)" % fr)
	_check(absf(b.eff_rows(u) - u.men / 10.0) < 0.5, "its rows count back from that end: %.1f deep" % b.eff_rows(u))
	# 3. a second enemy at its old front
	var fwd: Vector2 = u.facing()
	c.angle = (-fwd).angle()
	c.pos = u.pos + fwd * (u.d * 0.5 + c.d * 0.5 + 6.0)
	b.bodies.place_all()
	b.command({"kind": "attack", "unit": c.id, "target": u.id, "fast": false})
	t0 = b.time
	while b.time - t0 < 60.0 and not (c in u.engaged):
		b.advance(0.1)
	b.advance(5.0)
	var on := {"front": 0.0, "side": 0.0, "rear": 0.0}
	for t in u.touches:
		if t["foe"] == c:
			on[t["edge"]] = float(on.get(t["edge"], 0.0)) + float(t["foe_men"])
	_check(u.face_lock == a.id and u.face_q == -1, "a second enemy at its old front: it does not turn (lock %d, quarter %d)" % [u.face_lock, u.face_q])
	_check(on["side"] > on["front"] * 2.0, "he strikes its side, the way its men stand (his men on its side %.0f, on its front %.0f: those slanting in on its corner men)" % [on["side"], on["front"]])
	# 4. the first runs from the field: the lock goes to the second, the men turn to him
	a.state = "routing"
	a.fleeing = true
	a.pos = Vector2(-80000, -80000)
	b.advance(1.0)
	_check(u.face_lock == c.id and u.face_q == 0, "the first gone, it locks on the second still at it and its men face him (lock %d, quarter %d)" % [u.face_lock, u.face_q])
	_free(s)

	# 5. your order ends the lock
	s = await _make()
	b = s[1]
	u = s[2]
	a = s[3]
	b.command({"kind": "attack", "unit": a.id, "target": u.id, "fast": false})
	t0 = b.time
	while b.time - t0 < 60.0 and u.face_lock < 0:
		b.advance(0.1)
	b.command({"kind": "move", "unit": u.id, "pos": u.pos + u.facing() * -40.0, "angle": u.angle, "fast": false})
	t0 = b.time
	while b.time - t0 < 30.0 and not u.pending.is_empty():
		b.advance(0.5)
	b.advance(1.0)
	_check(u.face_lock < 0 and u.face_q == 0, "a move order delivered: the lock ends and its men face its front (lock %d, quarter %d)" % [u.face_lock, u.face_q])
	_free(s)

	# 6. a shield wall never turns
	s = await _make()
	b = s[1]
	u = s[2]
	a = s[3]
	u.shield = true
	b.command({"kind": "attack", "unit": a.id, "target": u.id, "fast": false})
	t0 = b.time
	while b.time - t0 < 60.0 and u.engaged.is_empty():
		b.advance(0.1)
	b.advance(2.0)
	_check(not u.engaged.is_empty() and u.face_q == 0, "a shield wall struck on its end does not turn (quarter %d)" % u.face_q)
	_free(s)
	quit()
