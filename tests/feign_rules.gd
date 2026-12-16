extends SceneTree
## The U manoeuvres (Game Design 6.4, 6.4a, 6.4b, 6.4c):
## 1. Foot can't make a feigned retreat (riders only); the backstep U is refused in front of the
##    group and in shield wall; riders can't make a backstep U or wings forward.
## 2. Riders' feigned retreat: they turn about, gallop back with their backs to the enemy, turn
##    to face him again; no U. Pull up stops them where they are. The speed slider holds.
## 3. A backstep U a wide line makes: the enemy fighting it presses into the open ground, loose (3.4b).
## 4. The ends close round him in a column of files: each man walks his own path, facing the way
##    he walks, and turns to face in only at his place; the files arrive one after another, not
##    all at once. Then his sides and rear are touched, he can't pause, and loses men at each
##    edge's rate.
## 5. Straighten the line: the ends step back level with the centre at 0.78 m/s.
## 6. Wings forward (Ilipa): the centre holds, the ends march forward to the place clicked.
## 7. The backstep U: walked backwards facing the enemy, never turned, at most 0.96 m/s
##    (0.6 of the 1.6 quick step); a move straight back walks at 0.78 (0.6 of the walk).
## 8. Turned about, the men are hit on their backs: an enemy at the front counts as the rear.
## 9. A U too short to close: the backstep U keeps its depth, so its ends take the flanks but
##    few get behind (the thinner the line, the larger the U).
## 10. Horsemen come up behind the short U: his losses rise, his rear holds no more men than
##     stand along it.
## 11. An enemy following a backstep U in as a block stands at Halt. 12. Nobody chases a broken enemy.
## (Changed 12 Dec 2026: a U never closes behind him, the arms line his flanks; men never go loose, the grid 3.4f.)

const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Rules = preload("res://scripts/rules/rules.gd")


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])


## Our first infantry and their first, only; theirs far off unless told.
func _make(ours: float, theirs: float) -> Array:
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
	b.ais.clear()
	a.men = ours
	e.men = theirs
	a.max_men = ours
	e.max_men = theirs
	e.angle = a.angle + PI
	e.pos = a.pos + a.facing() * 600.0
	b.advance(0.2)
	return [field, b, a, e]


## Our first riders in place of our infantry.
func _riders(b, a):
	var c = null
	for x in b.units:
		if x.side == 0 and Rules.KINDS[x.type]["cav"]:
			c = x
			break
	c.state = "idle"
	c.men = 400.0
	c.max_men = 400.0
	c.angle = a.angle
	c.pos = a.pos
	a.state = "gone"
	a.pos = Vector2(-90000, -92000)
	b.advance(0.2)
	return c


## Re-forms a to that many ranks and waits till it stands so.
func _arrange(b, a, ranks: int) -> void:
	b.command({"kind": "arrange", "unit": a.id, "ranks": ranks})
	var t0: float = b.time
	b.advance(1.0)
	while (a.ranks != ranks or a.reform_t < 1.0) and b.time - t0 < 300.0:
		b.advance(1.0)


## Puts e face to face against a's centre front.
func _meet(b, a, e) -> void:
	e.angle = a.angle + PI
	e.pos = a.pos + a.facing() * (a.depth() * 0.5 + e.depth() * 0.5 + 0.3)
	b.begin_fight(a, e)   # (met in a fight already under way: fights start on purpose, 3.4c)
	b.advance(0.3)


func _free(s: Array) -> void:
	s[1].free()
	s[0].free()


func _run() -> void:
	var part := _part()
	if part == "" or part == "a":
		await _run_a()
	if part == "" or part == "b":
		await _run_b()
	if part == "" or part == "c":
		await _run_c()
	quit()


## The suite in three parts, so they can run side by side (tests 1-4, 5-8, 9-12): "-- --part=a" (or b, c).
## Without it, all of them one after another.
static func _part() -> String:
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--part="):
			return x.substr(7)
	return ""


func _run_a() -> void:
	var s: Array = await _make(1200.0, 900.0)
	var b = s[1]
	var a = s[2]
	var e = s[3]
	var p0: Vector2 = a.pos
	var ang: float = a.angle

	# 1. what is refused
	b.command({"kind": "feign", "unit": a.id, "pos": a.pos - a.facing() * 40.0})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 0.5)
	_check(not a.feign and a.pos.distance_to(p0) < 0.01, "foot: a feigned retreat refused, riders only (log: %s)" % b.events[-1])
	b.command({"kind": "backstep", "unit": a.id, "pos": a.pos + a.facing() * 30.0})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 0.5)
	_check(not a.feign and a.pos.distance_to(p0) < 0.01, "a backstep U in front: refused (log: %s)" % b.events[-1])
	a.shield = true
	b.command({"kind": "backstep", "unit": a.id, "pos": a.pos - a.facing() * 40.0})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 0.5)
	_check(not a.feign, "in shield wall: refused (log: %s)" % b.events[-1])
	a.shield = false
	b.command({"kind": "wings", "unit": a.id, "pos": a.pos - a.facing() * 30.0})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 0.5)
	_check(not a.feign and a.bend == 0.0, "wings forward behind them: refused (log: %s)" % b.events[-1])
	var r = _riders(b, a)
	for k in ["backstep", "wings"]:
		b.command({"kind": k, "unit": r.id, "pos": r.pos + r.facing() * (30.0 if k == "wings" else -30.0)})
		b.advance((Rules.ORDER_DELAY + _said(b)) + 0.5)
		_check(not r.feign and r.bend == 0.0, "riders: %s refused, they have no ranks for a U (log: %s)" % [k, b.events[-1]])
	_free(s)

	# 2. riders' feigned retreat
	s = await _make(1200.0, 900.0)
	b = s[1]
	r = _riders(b, s[2])
	p0 = r.pos
	ang = r.angle
	var rk0: int = r.ranks
	b.command({"kind": "feign", "unit": r.id, "pos": r.pos - r.facing() * 150.0})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 0.1)
	b.advance(Rules.TURN_TIME * 0.5)
	_check(r.turn > 0.3 and r.turn < 0.7 and r.pos.distance_to(p0) < 0.01, "first they wheel about where they stand (%.0f%% round, not moving)" % (r.turn * 100.0))
	b.advance(Rules.TURN_TIME * 0.5 + 4.0)
	var p1: Vector2 = r.pos
	b.advance(3.0)
	var v: float = r.pos.distance_to(p1) / 3.0
	var gm_r: float = b.field.ground_mult(r.pos, -r.facing(), true)
	_check(r.turn == 1.0 and absf(v - Rules.RIDER_FEIGN_SPEED * gm_r) < 0.5, "they gallop back with their backs to the enemy at %.1f m/s (%.1f on this ground)" % [v, Rules.RIDER_FEIGN_SPEED * gm_r])
	b.advance(30.0)
	var back: float = -(r.pos - p0).dot(r.facing())
	_check(absf(back - 150.0) < 0.2 and not r.feign and r.turn == 0.0, "150 m back they wheel to face the enemy again (%.1f m)" % back)
	_check(r.bend == 0.0 and r.ranks == rk0 and r.angle == ang, "no U, the same depth, the same facing")
	p0 = r.pos
	b.command({"kind": "feign", "unit": r.id, "pos": r.pos - r.facing() * 200.0})
	b.advance((Rules.ORDER_DELAY + _said(b)) + Rules.TURN_TIME + 4.0)
	b.command({"kind": "feign_end", "unit": r.id})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 0.1)
	var pp: Vector2 = r.pos
	b.advance(Rules.TURN_TIME + 1.0)
	back = -(pp - p0).dot(r.facing())
	_check(not r.feign and r.turn == 0.0 and r.pos.distance_to(pp) < 3.0 and back < 150.0, "Pull up: they stop where they are, %.0f m back, and face him again" % back)
	b.command({"kind": "feign", "unit": r.id, "pos": r.pos - r.facing() * 60.0, "speed": 99.0})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 0.1)
	_check(is_equal_approx(r.feign_speed, Rules.RIDER_FEIGN_SPEED), "asked for 99 m/s: held to %.1f m/s, the gallop" % r.feign_speed)
	_free(s)

	# 3. a backstep U made by a wide line: the enemy fighting it follows it in
	s = await _make(1200.0, 900.0)
	b = s[1]
	a = s[2]
	e = s[3]
	rk0 = a.ranks
	_arrange(b, a, rk0 / 2)
	var need: float = Rules.u_width_to_close("infantry", e.width(), e.depth())
	_check(a.reform_t >= 1.0 and a.width() >= need, "re-formed %d deep, %.0f m wide (%.0f m closes round him)" % [a.ranks, a.width(), need])
	_meet(b, a, e)
	b.advance(3.0)
	_check(a.state == "fighting", "face to face, fighting")
	b.command({"kind": "backstep", "unit": a.id, "pos": a.pos - a.facing() * 40.0})
	var t3: float = b.time
	b.advance((Rules.ORDER_DELAY + _said(b)) + 5.0)   # (once the order has reached the ranks)
	_check(not e.loose and (e.chasing or e.attack_target == a) and a.turn == 0.0, "he follows them in as a whole block, in his ranks (your drawing, 12 Dec 2026); they step back facing him")
	while a.feign and b.time - t3 < 150.0:
		b.advance(1.0)
	while not (a in e.engaged) and b.time - t3 < 200.0:
		b.advance(0.5)   # (he follows a few metres behind the stepping line)
	# (the ends hold their ground and the centre goes to the place: 40 m, less what he pushed it back
	# while the order was on its way, outnumbering it where the fronts meet, 7.3)
	_check(a.bend > 38.0 and a in e.engaged, "he followed them into the U (touching; the ends %.1f m ahead)" % a.bend)

	# 4. the ends close round him in a column of files, at the walk
	b.running_rules = false
	var half: float = a.width() * 0.5
	var rd := float(Rules.KINDS["infantry"]["rank_depth"])
	var fr := float(Rules.KINDS["infantry"]["frontage"])
	var front_ly: float = -a.depth() * 0.5 + rd * 0.5
	var w_t0: float = b.time
	while a.wrap <= 0.0 and b.time - w_t0 < 30.0:
		b.advance(Rules.STEP)
	w_t0 = b.time - Rules.STEP
	var close_len: float = Rules.u_close_len(half, front_ly, a.depth(), fr, a.bend, a.hollow, a.wrap_on, rd)
	# every man of the ends, at a third, two thirds and all of the closing
	var moving := 0
	var along := 0
	var facing_way := 0
	var arrived := [0, 0, 0]
	var men_n := 0
	var cx := -half + fr * 0.5
	while cx < half:
		var ly := front_ly
		while ly < a.depth() * 0.5:
			if not Rules.u_close_path(cx, ly, half, front_ly, a.depth(), fr, a.bend, a.hollow, a.wrap_on).is_empty():
				men_n += 1
				var q: Vector3 = Rules.u_place(cx, ly, half, front_ly, a.depth(), fr, a.bend, a.hollow, 1.0, a.wrap_on, close_len)
				for i in 3:
					var w: float = [0.33, 0.66, 0.999][i]
					var at: Vector3 = Rules.u_place(cx, ly, half, front_ly, a.depth(), fr, a.bend, a.hollow, w, a.wrap_on, close_len)
					if at.is_equal_approx(q):
						arrived[i] += 1
					elif i == 0:
						moving += 1
						var nx: Vector3 = Rules.u_place(cx, ly, half, front_ly, a.depth(), fr, a.bend, a.hollow, w + 0.002, a.wrap_on, close_len)
						if not is_equal_approx(nx.z, at.z):
							# (the step ahead goes round the corner where he turns from across to along: look
							# at the step just before instead, found 12 Dec 2026)
							at = Rules.u_place(cx, ly, half, front_ly, a.depth(), fr, a.bend, a.hollow, w - 0.002, a.wrap_on, close_len)
							nx = Rules.u_place(cx, ly, half, front_ly, a.depth(), fr, a.bend, a.hollow, w, a.wrap_on, close_len)
						var d := Vector2(nx.x - at.x, nx.y - at.y)
						if absf(d.x) < 1e-4 or absf(d.y) < 1e-4:
							along += 1   # straight along a file's lane or across: not a slant
						if absf(angle_difference(at.z, atan2(d.y, d.x) + PI * 0.5)) < 0.01:
							facing_way += 1
			ly += rd
		cx += fr
	_check(moving > 0 and along == moving, "in a column of files: every man walks straight along his lane, no slants (%d of %d)" % [along, moving])
	_check(facing_way == moving, "walking, each faces the way he goes, not the enemy (%d of %d)" % [facing_way, moving])
	_check(arrived[0] > 0 and arrived[0] < arrived[1] and arrived[1] < men_n, "they arrive one after another: %d, %d, %d of %d at their places a third, two thirds and all the way through" % [arrived[0], arrived[1], arrived[2], men_n])
	# (he steps in as a whole block now, 12 Dec 2026, and the walks change while he moves: the clock is
	# checked from when he stands, for the share of the walk left)
	var ep4: Vector2 = e.pos
	b.advance(Rules.STEP)
	while e.pos.distance_to(ep4) > 0.01 and a.wrap < 1.0 and b.time - w_t0 < 400.0:
		ep4 = e.pos
		b.advance(Rules.STEP)
	var w5: float = b.time
	var wrap5: float = a.wrap
	while a.wrap < 1.0 and b.time - w_t0 < 400.0:
		b.advance(Rules.STEP)
	var len_end: float = Rules.u_close_len(half, front_ly, a.depth(), fr, a.bend, a.hollow, a.wrap_on, rd)
	_check(a.wrap == 1.0 and absf((b.time - w5) - (1.0 - wrap5) * len_end / Rules.walk_speed("infantry")) < 2.0, "the closing walks at the walk: the last %d%% took %.0f s, that share of the longest walk, %.0f m at 1.3 m/s, is %.0f s (the first %d%% took %.0f s, while he was still stepping in)" % [roundi(100.0 * (1.0 - wrap5)), b.time - w5, len_end, (1.0 - wrap5) * len_end / Rules.walk_speed("infantry"), roundi(100.0 * wrap5), w5 - w_t0])
	b.advance(5.0)
	var side_t = null
	var front_t = null
	var rear_t = null
	for t in e.touches:
		if t["foe"] == a and t["edge"] == "side":
			side_t = t
		if t["foe"] == a and t["edge"] == "front":
			front_t = t
		if t["foe"] == a and t["edge"] == "rear":
			rear_t = t
	_check(side_t != null and front_t != null, "the enemy is touched on its front and its sides")
	# (a U never closes behind him: your words, 12 Dec 2026; only riders coming in behind close it, test 10)
	var rear_hits: float = 0.0
	for t in e.touches:
		if t["foe"] == a and t["edge"] == "rear":
			rear_hits += t["foe_men"]
	# (no man of ours stands behind his back line, between his flanks: the U never closes behind him. Checked by where
	# the men stand, 15 Dec 2026: with the U a metre deeper now nothing pushes it back while the order is on its way
	# (7.3), its walls stand half a metre nearer his flanks, and a man at the corner of a wall strikes his back corner
	# on the slant, which counts as his rear; no man is behind him)
	var behind := 0
	var am: PackedFloat32Array = b.bodies.men_now(a)
	var ef: Vector2 = e.facing()
	var er := Vector2(-ef.y, ef.x)
	for i in range(0, am.size(), 3):
		var q: Vector2 = Vector2(am[i], am[i + 1]) - e.pos
		if q.dot(ef) < -e.depth() * 0.5 - 0.2 and absf(q.dot(er)) < e.width() * 0.5 - 0.5:
			behind += 1
	_check(behind == 0, "his back stays open: none of ours stand behind him (a U never closes behind him; %d strike his back corner on the slant)" % int(rear_hits))
	var bar0: float = e.bar
	var lost0: float = e.men
	b.advance(60.0)
	_check(e.trapped and lost0 - e.men > 1.0, "his back open; struck on his flanks (trapped), he keeps losing men on his front and flanks (%.1f in a minute; his bar %.0f%% to %.0f%%)" % [lost0 - e.men, 100.0 * bar0, 100.0 * e.bar])
	var news := false
	for ev in b.events:
		news = news or "flanks" in ev
	_check(news, "the news: the ends close on his flanks")
	if side_t != null:
		var m0: float = e.men
		b.advance(Rules.STEP)   # (one step: the touches below are the ones that step's blows came from)
		var lost: float = (m0 - e.men) * 60.0 / Rules.STEP
		var want := 0.0
		var edges := []
		for t in e.touches:
			if t["foe"] == a:
				want += float(t["foe_men"]) * b._kill(e, b._edge_for(e, t["edge"]), true, a)   # (by who strikes and which side: your table, 13 Dec 2026)
				edges.append("%s %d" % [t["edge"], int(t["foe_men"])])
		_check(absf(lost - want) < want * 0.05 + 0.01, "he loses %.2f men a minute: each edge at its rate together (%.2f; %s)" % [lost, want, ", ".join(edges)])
	var in_hollow := true
	for hx in [a.hollow.x, a.hollow.y]:
		in_hollow = in_hollow and absf(hx) < a.width() * 0.5
	_check(in_hollow and a.hollow.y - a.hollow.x > e.width(), "the middle of the U opens round him (%.1f to %.1f m)" % [a.hollow.x, a.hollow.y])
	_free(s)



func _run_b() -> void:
	var s: Array
	var b
	var a
	var e
	var p0: Vector2
	var back: float
	# 5. straighten
	s = await _make(1200.0, 900.0)
	b = s[1]
	a = s[2]
	b.command({"kind": "backstep", "unit": a.id, "pos": a.pos - a.facing() * 20.0})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 40.0)
	var bend0: float = a.bend
	b.command({"kind": "feign_end", "unit": a.id})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 0.05)
	var c0: float = a.bend
	b.advance(10.0)
	_check(absf((c0 - a.bend) - Rules.BACKWARDS * 10.0) < 0.1, "straightening: the ends step back %.2f m in 10 s (0.78 m/s)" % (c0 - a.bend))
	b.advance(30.0)
	_check(bend0 > 14.0 and a.bend == 0.0, "a straight line again (%.1f m to 0)" % bend0)
	_free(s)

	# 6. wings forward (Ilipa): the centre holds, the ends march forward
	s = await _make(1200.0, 900.0)
	b = s[1]
	a = s[2]
	p0 = a.pos
	var wl: Vector3 = Rules.manoeuvre_speeds("infantry", "wings")
	b.command({"kind": "wings", "unit": a.id, "pos": a.pos + a.facing() * 30.0})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 0.1)
	var bw0: float = a.bend
	b.advance(10.0)
	_check(a.feign and absf((a.bend - bw0) - wl.z * 10.0) < 0.2 and a.pos.distance_to(p0) < 0.01, "the ends march forward at the walk, %.1f m in 10 s; the centre stands" % (a.bend - bw0))
	b.advance(30.0)
	_check(not a.feign and absf(a.bend - 30.0) < 0.01 and a.pos.distance_to(p0) < 0.01, "the ends stand 30 m forward of the centre: a U open to the enemy (%.1f m)" % a.bend)
	var tip: float = Rules.arm_ahead(a.width() * 0.5, a.width() * 0.5, a.bend, a.hollow)
	_check(absf(tip - 30.0) < 0.01, "the end files 30 m ahead of the centre (%.1f)" % tip)
	b.command({"kind": "wings", "unit": a.id, "pos": a.pos + a.facing() * 30.0, "speed": 9.0})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 0.1)
	_check(is_equal_approx(a.feign_speed, wl.y), "asked for 9 m/s: held to %.1f m/s, the quick step" % a.feign_speed)
	_free(s)

	# 7. the backstep U, and a move straight back
	s = await _make(1200.0, 900.0)
	b = s[1]
	a = s[2]
	var gm: float = b.field.ground_mult(a.pos, -a.facing(), false)
	p0 = a.pos
	b.command({"kind": "backstep", "unit": a.id, "pos": a.pos - a.facing() * 20.0, "speed": 5.0})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 0.1)
	var top: float = Rules.back_speed("infantry", "quick")
	_check(absf(a.feign_speed - top) < 0.001 and absf(top - 0.96) < 0.001, "asked for 5 m/s: held to %.2f m/s, 0.6 of the 1.6 quick step" % a.feign_speed)
	b.advance(3.0)
	var q0: Vector2 = a.pos
	b.advance(5.0)
	var v2: float = a.pos.distance_to(q0) / 5.0
	_check(absf(v2 - top * gm) < 0.05 and a.turn == 0.0, "they walk backwards at %.2f m/s, still facing the enemy (%.2f on this ground)" % [v2, top * gm])
	b.advance(30.0)
	back = -(a.pos - p0).dot(a.facing())
	_check(absf(back - 20.0) < 0.1 and absf(a.bend - 20.0) < 0.1 and not a.feign, "a backstep U: centre 20 m back, the ends held their ground, 20 m ahead of it (%.1f, %.1f)" % [back, a.bend])
	_free(s)
	s = await _make(1200.0, 900.0)
	b = s[1]
	a = s[2]
	gm = b.field.ground_mult(a.pos, -a.facing(), false)
	b.command({"kind": "move", "unit": a.id, "pos": a.pos - a.facing() * 50.0, "angle": a.angle, "fast": false})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 3.0)
	q0 = a.pos
	b.advance(5.0)
	var v3: float = a.pos.distance_to(q0) / 5.0
	_check(absf(v3 - 0.78 * gm) < 0.05 and absf(Rules.back_speed("infantry", "walk") - 0.6 * Rules.pace_speed("infantry", "walk")) < 0.001, "a move straight back: %.2f m/s, 0.6 of the 1.3 walk (%.2f on this ground)" % [v3, 0.78 * gm])
	_free(s)

	# 8. turned about, hit on their backs
	s = await _make(1200.0, 900.0)
	b = s[1]
	a = s[2]
	a.turn = 1.0
	_check(b._edge_for(a, "front") == "rear" and not b._faces(a, "front"), "turned about: an enemy at their front strikes their backs, and they don't fight back")
	_free(s)



func _run_c() -> void:
	var s: Array
	var b
	var a
	var e
	var rk0: int
	# 9. the same enemy, but a U too short to close: the backstep U keeps its depth, so its
	#    ends are short and only take his flanks (the thinner the line, the larger the U)
	s = await _make(1200.0, 900.0)
	b = s[1]
	a = s[2]
	e = s[3]
	rk0 = a.ranks   # (the depth it was made with)
	b.running_rules = false   # (the U's shape, not his running: 16 Dec 2026, our front no longer left holes while a man
	                          # walked up from the far end of the back rank, so he falls back before the U is read)
	_meet(b, a, e)
	b.advance(2.0)
	b.command({"kind": "backstep", "unit": a.id, "pos": a.pos - a.facing() * 20.0, "speed": 0.96})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 60.0)
	b.advance(120.0)
	var sides := 0.0
	var rear := 0.0
	for t in e.touches:
		if t["foe"] == a and t["edge"] == "side":
			sides += t["foe_men"]
		if t["foe"] == a and t["edge"] == "rear":
			rear += t["foe_men"]
	var fr9 := float(Rules.KINDS["infantry"]["frontage"])
	var r9: float = Rules.u_reach("infantry", a.width(), a.depth(), e.width(), e.depth())
	var r4: float = Rules.u_reach("infantry", a.width() * 2.0, a.depth() * 0.5, e.width(), e.depth())
	_check(r9 > 0.0 and r9 < 0.25 and r4 >= 1.0, "the sums agree: %.0f m wide reaches %d%% of the way behind him, 300 m wide closes it (%.1f); %.0f m is enough" % [a.width(), roundi(r9 * 100.0), r4, Rules.u_width_to_close("infantry", e.width(), e.depth())])
	_check(a.ranks == rk0 and a.wrap == 1.0 and sides >= 1.0 and rear < 0.3 * e.width() / fr9, "a backstep U %d deep, %.0f m wide, round an enemy %.0f m wide: its short ends take his flanks (%d men) but only %d get behind him, against 110 for the thin U" % [a.ranks, a.width(), e.width(), int(sides), int(rear)])

	# 10. now our horsemen come up behind him too: his losses rise, his rear holds no more men
	#     than stand along it, and the sides kill less than the rear
	var m0: float = e.men
	b.advance(1.0)
	var lost_u: float = (m0 - e.men) * 60.0
	var c = null
	for x in b.units:
		if x.side == 0 and Rules.KINDS[x.type]["cav"]:
			c = x
			break
	c.state = "idle"
	c.men = 400.0
	c.max_men = 400.0
	c.angle = e.angle
	# (they ride in from 30 m behind him and charge his back, as a commander would send them)
	b.running_rules = false   # (the rates, not his running)
	c.pos = e.pos - e.facing() * (e.depth() * 0.5 + c.depth() * 0.5 + 30.0)
	b.command({"kind": "attack", "unit": c.id, "target": e.id, "fast": true})
	var t10: float = b.time
	while b.time - t10 < 40.0:
		b.advance(0.5)
		var on_rear := 0.0
		for t in e.touches:
			if t["edge"] == "rear":
				on_rear += t["foe_men"]
		if on_rear * float(Rules.KINDS[c.type]["frontage"]) > e.width() * 0.8:
			break
	b.advance(3.0)
	m0 = e.men
	b.advance(1.0)
	var lost_c: float = (m0 - e.men) * 60.0
	var rear_men := 0.0
	var rear_room := 0.0
	for t in e.touches:
		if t["edge"] == "rear":
			rear_men += t["foe_men"]
			rear_room += float(t["foe_men"]) * float(Rules.KINDS[t["foe"].type]["frontage"])
	_check(lost_c > lost_u * 2.0 and rear_room <= e.width() + 0.5, "the horsemen come up behind the U: he loses %.1f men a minute, was %.1f; %d men on his rear, filling %.0f m of his %.0f m" % [lost_c, lost_u, int(rear_men), rear_room, e.width()])
	_check(Rules.KILL["front"] < Rules.KILL["side"] and Rules.KILL["side"] < Rules.KILL["rear"], "each enemy man kills more from the side than the front, more from behind than the side (%.2f, %.2f, %.2f a minute)" % [Rules.KILL["front"], Rules.KILL["side"], Rules.KILL["rear"]])
	_free(s)

	# 11. Halt: the enemy pressing after a U forms his ranks again, and stands
	s = await _make(1200.0, 900.0)
	b = s[1]
	a = s[2]
	e = s[3]
	_meet(b, a, e)
	b.advance(2.0)
	b.command({"kind": "backstep", "unit": a.id, "pos": a.pos - a.facing() * 40.0})
	var t11: float = b.time
	b.advance((Rules.ORDER_DELAY + _said(b)) + 6.0)
	_check(not e.loose and (e.chasing or e.attack_target == a), "the enemy follows the U in as a block, in his ranks, never loose")
	b.command({"kind": "halt", "unit": e.id})
	var said: String = b.speech.back()["text"] if not b.speech.is_empty() else ""
	b.advance((Rules.ORDER_DELAY + _said(b)) + 0.5)
	var ep: Vector2 = e.pos
	b.advance(10.0)
	_check(not e.loose and not e.chasing and e.pos.distance_to(ep) < 0.5, "Halt: he stands where he is (moved %.2f m in 10 s; said: %s)" % [e.pos.distance_to(ep), said])
	_free(s)

	# 12. a group that breaks and runs is let go: nobody chases it (your words, 12 Dec 2026: "Never chase")
	s = await _make(1200.0, 900.0)
	b = s[1]
	a = s[2]
	e = s[3]
	_meet(b, a, e)
	b.advance(2.0)
	var a0: Vector2 = a.pos
	b._start_rout(e, "test")
	_check(not a.chasing, "the enemy breaks: our men don't go after him")
	b.advance(20.0)
	var ap: Vector2 = a.pos
	_check(not a.chasing and a.attack_target != e and ap.distance_to(a0) < 3.0, "they let him go and stand: %.1f m in 20 s" % ap.distance_to(a0))
	_free(s)


## The time the last order took to be shouted (it reaches the ranks only once it is said).
static func _said(b) -> float:
	return b.speak_secs(b.speech.back()["text"]) if not b.speech.is_empty() else 0.0
