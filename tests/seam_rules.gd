extends SceneTree
## The stair-step seam and the forced break (Game Design 7.3; your specification of 13 Dec 2026, Part 3, built
## 15 Dec 2026), set straight into the situation: a narrow block pushing (PUSH) into the middle of a wide line.
## 1. A rank of the files it touches cleared: only those files step back a rank, as one block; the rest hold.
## 2. Three ranks: a clean stair step, the seam closed (each man at the seam within his ties' stretch of the next
##    man of the rest), no man of the pusher inside the line's untouched files.
## 3. The push stops and the enemy is gone: the files walk back up into line.
## 4. Pushed past the last row: the group breaks apart, each part its own group, the men all kept, each part
##    keeping its share of the men it had when the fight began (no fresh danger bar).
## 5. A pusher covering the whole front shoves the whole group back, no seam.

const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Rules = preload("res://scripts/rules/rules.gd")


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])


## Our wide line (b, 480 men, 60 files × 8) and a narrow enemy block (a, 20 files) before its middle, touching.
func _make(pusher_files: int) -> Array:
	var field = BattlefieldScript.new()
	root.add_child(field)
	var b = BattleScript.new()
	b.field = field
	b.messengers = false
	root.add_child(b)
	await process_frame
	b.set_process(false)
	b.start(4242)
	var line = b.units[0]
	var e = null
	for x in b.units:
		if x.side == 1 and x.type == "infantry":
			e = x
			break
	var keep = null
	for u in b.units:
		if u.side == 1 and u != e and keep == null:
			keep = u   # (an enemy group far off, so the battle goes on when e is gone)
			u.pos = line.pos + Vector2(0, 2000)
			continue
		if u != line and u != e:
			u.state = "gone"
			u.pos = Vector2(-90000 - u.id * 500, -90000)
	line.men = 480.0
	line.max_men = 480.0
	line.wide = 60
	line.ranks = 8
	e.men = float(pusher_files * 10)
	e.max_men = e.men
	e.wide = pusher_files
	e.ranks = 10
	line.w = line.width()
	line.d = line.depth()
	e.w = e.width()
	e.d = e.depth()
	e.angle = line.angle + PI
	e.pos = line.pos + line.facing() * (line.d * 0.5 + e.d * 0.5 + 0.3)
	b.advance(0.2)
	while not b.in_contact(line) and b.time < 20.0:
		b.advance(0.1)
	e.stance = "push"
	e.force = 1.0
	line.fight_n0 = line.men
	return [field, b, line, e]


func _free(s: Array) -> void:
	s[1].free()
	s[0].free()


## One rank of the line's files the pusher touches, cut down (put straight into the moment it is).
func _clear_rank(b, line, e) -> void:
	var span: Vector2 = b._front_span(line, e)
	var files: float = Rules.files_of(int(ceil(line.men)), line.shape()) * (span.y - span.x) / line.w
	b._clearing(line, e, files + 0.001)
	e.cleared[line.id] = 0.0


## Each man's place across the front (x) and front to back (y, + toward the back), in the line's own frame.
func _men_local(b, u) -> Array:
	var m: PackedFloat32Array = b.bodies.men_now(u)
	var out: Array = []
	var rot: float = u.angle + PI / 2.0
	for i in range(0, m.size(), 3):
		out.append((Vector2(m[i], m[i + 1]) - u.pos).rotated(-rot))
	return out


## The mean front-to-back of the line's front-most men in the pushed files and in the others.
func _fronts(b, line) -> Vector2:
	var pushed := INF
	var rest := INF
	for p in _men_local(b, line):
		if p.x > line.dent_x0 and p.x < line.dent_x1:
			pushed = minf(pushed, p.y)
		else:
			rest = minf(rest, p.y)
	return Vector2(pushed, rest)


func _run() -> void:
	var s: Array = await _make(20)
	var b = s[1]
	var line = s[2]
	var e = s[3]
	var rd: float = b.rank_step(line)
	var at0: Vector2 = line.pos
	var e_at: Vector2 = e.pos
	_clear_rank(b, line, e)
	b.advance(6.0)
	var f: Vector2 = _fronts(b, line)
	_check(absf(line.dent - rd) < 0.01 and line.dent_x1 - line.dent_x0 <= 21.0 and line.dent_x1 - line.dent_x0 >= 19.0, "a rank cleared: the %.0f m of files it touches step back %.2f m (a rank, %.1f m)" % [line.dent_x1 - line.dent_x0, line.dent, rd])
	_check(absf((f.x - f.y) - rd) < 0.5, "their front men stand %.2f m behind the rest's" % (f.x - f.y))
	_check(line.pos.distance_to(at0) < 0.05, "the rest of the line holds (%.2f m)" % line.pos.distance_to(at0))
	_clear_rank(b, line, e)
	_clear_rank(b, line, e)
	b.advance(12.0)
	f = _fronts(b, line)
	_check(absf(line.dent - 3.0 * rd) < 0.01 and absf((f.x - f.y) - 3.0 * rd) < 0.6, "three ranks: a stair step %.2f m deep (men %.2f m)" % [line.dent, f.x - f.y])
	# the seam closed: each man of the rest at the seam has a man of the pushed files within twice the spacing
	var ms: Array = _men_local(b, line)
	var worst := 0.0
	for p in ms:
		if absf(p.x - line.dent_x0) < 1.0 and p.x < line.dent_x0 and p.y > -line.d * 0.5 + 3.0 * rd + 0.5:
			var near := INF
			for q in ms:
				if q.x > line.dent_x0 and q.x < line.dent_x0 + 1.2:
					near = minf(near, p.distance_to(q))
			worst = maxf(worst, near)
	_check(worst < 2.0 * 1.6, "the seam closed: every man of the rest at it has a pushed man within %.2f m" % worst)
	var inside := 0
	for p in _men_local(b, e):
		pass
	var rot: float = line.angle + PI / 2.0
	var m: PackedFloat32Array = b.bodies.men_now(e)
	for i in range(0, m.size(), 3):
		var q: Vector2 = (Vector2(m[i], m[i + 1]) - line.pos).rotated(-rot)
		if (q.x < line.dent_x0 - 0.5 or q.x > line.dent_x1 + 0.5) and q.y > -line.d * 0.5 + 0.5 and absf(q.x) < line.w * 0.5:
			inside += 1
	_check(inside == 0, "no man of theirs inside our untouched files (%d)" % inside)
	_check(b.units.filter(func(x): return x.side == line.side and x.state != "gone").size() == 1, "still one group")
	# 3. the enemy gone (beaten off: he runs from the field): the files walk back up
	e.state = "routing"
	e.fleeing = true
	e.pos = Vector2(-80000, -80000)
	b.advance(15.0)
	_check(line.dent < 0.01, "the enemy gone: the files walk back up into line (%.2f m back)" % line.dent)
	_free(s)

	# 4. pushed past the last row
	s = await _make(20)
	b = s[1]
	line = s[2]
	e = s[3]
	var men0: float = line.men
	line.fight_n0 = men0 + 20.0   # (it had 500 when the fight began)
	line.bar = 0.3
	for k in 9:
		_clear_rank(b, line, e)
	b.advance(30.0)
	var ours: Array = b.units.filter(func(x): return x.side == line.side and x.state != "gone")
	var total := 0.0
	var n0 := 0.0
	var fair := true
	for x in ours:
		total += x.men
		n0 += x.fight_n0
		fair = fair and absf(x.fight_n0 / maxf(x.men, 1.0) - 500.0 / men0) < 0.02 and x.fight_n0 > x.men
	_check(ours.size() == 3, "pushed past its last row: the line breaks into %d groups (two ends and the middle pushed through)" % ours.size())
	_check(absf(total - men0) < 1.0, "every man kept (%.0f of %.0f)" % [total, men0])
	var names := {}
	for x in ours:
		names[x.name] = true
	_check(names.size() == ours.size(), "each its own name: %s" % ", ".join(names.keys()))
	_check(fair and absf(n0 - 500.0) < 1.0, "each keeps its share of the men it began with (%.0f in all) and of those lost since: no fresh danger bar" % n0)
	_free(s)

	# 5. the whole front covered
	s = await _make(70)
	b = s[1]
	line = s[2]
	e = s[3]
	at0 = line.pos
	_clear_rank(b, line, e)
	b.advance(6.0)
	var gone: float = (at0 - line.pos).dot(line.facing())
	_check(line.dent == 0.0 and absf(gone - b.rank_step(line)) < 0.15, "a pusher as wide as the line: the whole line goes back %.2f m, no seam" % gone)
	_free(s)
	quit()
