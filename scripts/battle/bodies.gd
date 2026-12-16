extends RefCounted
## Every man on the field a body of his own (Game Design 3.4a), kept by the native Crowd
## module (native/crowd/crowd.c): no body passes through another, and men fight only where
## their bodies touch. Each step the battle tells it where each group stands and how; each man
## walks to his own place in it (ranks for foot), leans into the enemy in a fight, runs like
## water when the group breaks, and the touches come back: for each group and each enemy group,
## how many of his men strike its front, side and rear, and how many of its men touch him.

const Rules = preload("res://scripts/rules/rules.gd")
const Ride = preload("res://scripts/battle/ride.gd")
const Shell = preload("res://scripts/battle/shell.gd")
const Shapes = preload("res://scripts/battle/shapes.gd")

const M_SLOTS := 0
const M_WORLD := 1
const M_SURGE := 2
const M_FLEE := 3
const M_HOLD := 4
const ANCHOR_N := 14

## Each body, as the pieces are drawn (men_view.gd): radius and half the length of the line
## between the two round ends, in metres.
const FOOT_BODY := Vector2(0.25, 0.075)     # 0.5 x 0.65 m
const ARCHER_BODY := Vector2(0.21, 0.06)    # 0.42 x 0.54 m
const RIDER_BODY := Vector2(0.3, 0.7)       # 0.6 x 2.0 m, the horse
const RIDER_MASS := 4.0                     # a horse shoulders a man aside, not the other way
## In a fight each man leans this far past his place toward the enemy, give or take a quarter
## (each to his own rhythm), so the two front ranks stand body to body (8.1): enough to close
## the half rank-gap of both sides.
const PRESS := 0.9
const STEP_UP_NEAR := 8.0   # (m: an enemy group this near, beyond the few paces a man steps up, with room to spare)

var battle
var crowd: RefCounted
var _sizes := {}       # unit id -> [men, kind] last sent
var _goals := {}   # groups running with a place to gather at, told to the crowd (8.6)
var _layout := {}      # unit id -> the key its places were last laid out for
var _filled := {}      # unit id -> true: its shape's links (behind, beside) sent to the crowd (a listed shape, 0.6)
var _hits := {}        # unit id -> {foe id: [front, side, rear, my men touching]}
var _was := {}         # unit id -> where the group stood last step
var _shift := {}       # unit id -> the shift_start its men were last paired for
## A group's spot jumping further than this in one step was put there (the deployment, a test):
## its men are put there with it.
const JUMP := 30.0
var _ranks_seen := {}   # each group's ranks last step (a re-form begun: Ride.reform_order)


func _init(p_battle) -> void:
	battle = p_battle
	crowd = ClassDB.instantiate("Crowd")


static func kind_of(u) -> int:
	if u.type == "archers":
		return 1
	return 2 if u.is_cav() else 0


## Foot pressing into open ground before them this step (3.4b): infantry fighting (or already
## loose), not in shield wall, under arrows, in a lull, re-forming, in a manoeuvre, or giving ground
## while an enemy still presses its front (once nobody is before it, the slider no longer holds it);
## nor after Halt in the fight, till that fight is over.
func flows(u) -> bool:
	if u.type != "infantry" or u.state == "routing" or u.state == "gone":
		return false
	if u.halted:
		if u.engaged.is_empty():
			u.halted = false   # (nobody touching them: that fight is over, the next one draws them in again)
		return false
	if u.state == "fighting":
		u.fought_at = battle.time
	elif not u.loose and battle.time - u.fought_at > Rules.PRESS_AFTER:
		return false
	if u.shield or u.cover or u.withdrawing or u.col or u.push < 0.0:   # (giving ground: being pushed back, or stepping back of its own will)
		return false
	if u.feign or (u.bend > 0.0 and u.wrap < 1.0) or u.regroup or (u.reform_t < 1.0 and u.reform_from > 0):   # (a closed U: its men press in on him too, the ring tightening)
		return false
	if u.formation != "line" and u.formation != "column":
		return false   # (a shape holds its shape, as a U does: its men walking on into the open ground before them would flatten it, 0.6)
	return true


## The touches of the last step: {foe id: [his men striking our front, side, rear, our men touching him]}.
func hits_of(u) -> Dictionary:
	return _hits.get(u.id, {})


## Before the first step: every man straight at his place.
func place_all() -> void:
	step(0.0)


## One step: the groups' places to the bodies, the bodies walk, the touches come back.
func step(dt: float) -> void:
	begin(dt, false)
	finish()


## The first half of a step: the groups' places to the bodies, and the bodies set walking.
## later: they walk in the background (the crowd module's own thread) while the frame is drawn;
## finish() then waits for them. (Nothing but drawing may touch the crowd in between: every
## other call to it waits for the step to end first.)
func begin(dt: float, later: bool) -> void:
	var an := PackedFloat32Array()
	for u in battle.units:
		if u.state == "gone":
			if _sizes.has(u.id):
				crowd.remove(u.id)
				_sizes.erase(u.id)
				_goals.erase(u.id)
				_layout.erase(u.id)
				_ranks_seen.erase(u.id)
			continue
		var n: int = u.count()
		var k := kind_of(u)
		_take_fallen(u)
		if _was.has(u.id) and (_was[u.id] as Vector2).distance_to(u.pos) > JUMP:
			crowd.reset(u.id)
		_was[u.id] = u.pos
		var mode := M_SLOTS
		var speed: float = u.speed_now
		var dir := Vector2.ZERO
		var press := 0.0
		# a re-form begun (or turned back): each man is paired with the new place that starts where
		# he stands, the men keeping their order left to right (Ride.reform_starts), so nobody
		# crosses the block (found 11 Dec 2026, 3.4e: without it a man's place began up to 34 m off,
		# across the block, and the men walking across met head-on)
		var seen = _ranks_seen.get(u.id)
		if seen != null and seen != u.ranks and u.reform_t < 1.0 and u.reform_from > 0 and u.form_start.is_empty() and u.state != "routing" and not (u.col or _shifting(u) or u.trail_ride):
			permute(u.id, Ride.reform_order(u.type, n, seen, u.ranks))
		_ranks_seen[u.id] = u.ranks
		if u.state == "routing" or not (u.col or _shifting(u) or u.trail_ride):
			_send_layout(u, n)   # (where a new man stands, and where they re-form)
		if _goals.has(u.id) and not (u.state == "routing" and not u.run_stop and u.run_to != Vector2.INF):
			crowd.flee_to(u.id, NAN, NAN)
			_goals.erase(u.id)
		if u.state == "routing" and not u.run_stop:
			mode = M_FLEE
			dir = _run_dir(u)
			speed = Rules.RUN_SPEED * (4.0 if u.is_cav() else 1.0)   # riders gallop away (D)
			if u.run_to != Vector2.INF:
				# each man by the way-out map: the nearest gap for him, then to where they gather (8.6)
				if u.pos.distance_to(u.run_to) > 1.0:
					dir = (u.run_to - u.pos).normalized()
				crowd.flee_to(u.id, u.run_to.x, u.run_to.y)
				_goals[u.id] = true
		elif u.state != "routing" and (u.col or _shifting(u) or u.trail_ride):
			mode = M_WORLD
			if _shift.get(u.id, -1.0) != u.shift_start:
				# a new shape: each man rides to the place the rule pairs him with, the short
				# way, none crossing (the same pairing that times their arrivals: battle._arrivals).
				# Into a column too: the men nearest the way it goes lead, from the middle out (6.5;
				# play, 9 Dec: without it each rider took the column place of his number in the
				# line, and riders from both ends rode across each other, circling)
				_shift[u.id] = u.shift_start
				var pl := Ride.men_of(u, battle.time)
				if pl.size() == n and u.shift_from.size() >= n:
					var map := Ride.match_men(u.shift_from, pl, u.shift_mode, u.shift_axis, u.shift_centre)
					var order := PackedFloat32Array()
					order.resize(n)
					for i in n:
						order[i] = map[i]
					permute(u.id, order)
					if u.col:
						# and each waits where he stands till his place in the column reaches him
						var wait := PackedFloat32Array()
						wait.resize(n * 3)
						for i in n:
							var p: Vector3 = u.shift_from[map[i]]
							wait[i * 3] = p.x
							wait[i * 3 + 1] = p.y
							wait[i * 3 + 2] = p.z
						_col_wait[u.id] = [wait, 0]
			if u.col and u.col_stopped:
				# a column stopped (Cancel, Halt): each man's place is where he stood when the order came,
				# none rides on to his column place (your words, 12 Dec 2026: "Whatever position they are
				# in, let them stay in that position")
				var at = _stop_at.get(u.id)
				if at == null or (at as PackedFloat32Array).size() != n * 3:
					at = crowd.bodies(u.id)
					_stop_at[u.id] = at
				crowd.world(u.id, at)
			else:
				_stop_at.erase(u.id)
				_world_places(u)   # (after the pairing: a man waiting for his place in a column waits from the first step)
			if not u.col:
				speed = battle.form_speed(u)   # riders at a canter to their new places (6.5), foot at their pace
				if u.trail_ride:
					speed = float(Rules.KINDS[u.type]["charge"])   # (the tail still coming on at the charge it came in at, 6.5)
		else:
			if ((u.state == "fighting" and not u.withdrawing and u.push >= 0.0 and not battle.seam_moving(u)) or (k == 2 and u.chasing)):   # (its pushed files being shoved back, 7.3 Part 3: nobody presses forward meanwhile, as giving ground; riders chasing ride in on the runners they reach, 10. Giving ground, pushed or of its own will, the men step back with their places: 3.4e rule 10, "the slider decides who gives ground; the men's wants follow it")
				press = PRESS
		if (u.wrap > 0.0 and u.wrap < 1.0) or (u.reform_t < 1.0 and u.reform_from > 0):
			speed = maxf(speed, Rules.walk_speed(u.type))   # walking to their new places: the ends closing round, or re-forming
		if u.feign and u.feign_kind == "wings":
			speed = maxf(speed, u.feign_speed)   # the ends marching forward (6.4c)
		if u.loose and u.state != "routing" and mode == M_SLOTS:
			dir = battle.fight_facing(u) * u.push   # a loose group pushed gives ground man by man (7.3, 3.4b)
		var flow := flows(u)
		if flow or u.loose or u.regroup:
			speed = maxf(speed, Rules.walk_speed(u.type))   # walking into open ground, or back into their ranks (3.4b)
		# riders in a fight: the enemy they ride round to (3.4a), the one sent at or else the first met
		var foe_id := -1
		if k == 2 and (u.state == "fighting" or u.chasing):
			foe_id = u.attack_target.id if u.attack_target != null and u.attack_target.state != "gone" else (u.engaged[0].id if not u.engaged.is_empty() else -1)
		var catchup := 0.8 if k != 2 else 2.5
		if battle.time < u.spread_end:
			catchup = float(Rules.KINDS[u.type]["charge"])   # (a column spreading along an enemy's line: each rides on to his new place at the charge he came in at, 6.5; at a canter the riders 100 m back took 15 s to reach his line, found 13 Dec 2026)
		if u.state == "routing":
			catchup = 0.6   # re-forming: they walk back into their ranks
			if u.run_stop:
				catchup = float(Rules.KINDS[u.type]["walk"])   # (stopped to re-form: each walks to his place at a walk, 8.6; at 0.6 m/s a man 40 m out took over a minute, found 13 Dec 2026)
		an.append_array([u.id, u.pos.x, u.pos.y, u.angle, speed, mode, foe_id, dir.x, dir.y, press, catchup, (-1 if Shapes.listed(u.formation) and not (u.loose or u.state == "routing") else Rules.files_of(n, u.shape())), 1.0 if flow else 0.0, 1.0 if u.loose and u.state != "routing" else 0.0, 1.0 if press == 0.0 and (mode == M_SLOTS or (mode == M_WORLD and u.trail_ride and not u.col)) and _steps_up(u) else 0.0])
		var ok := _step_up_foes(u)
		for j in 6:
			an.append(ok[j].id if j < ok.size() else -1)
		an.append(1.0 if u.fleeing and u.state == "routing" else 0.0)   # fleeing the field for good, not falling back (3.4a C): only then do its stuck men let go of their ties
		an.append(float(u.face_q) if u.state != "routing" else 0.0)   # (its men turned on their spots: the end file they face steps up as a front rank, 16 Dec 2026)
	crowd.anchors(an)
	if later:
		battle.keep_men_shown()   # (where they stand as they set off: what the frame draws meanwhile, 3.6)
		crowd.step_later(dt)
	else:
		crowd.step(dt)



## Wish 4 (3.4c): a man with an enemy a few paces before him steps up to him, if his group was sent
## at that enemy or already fights him (narrowed 10 Dec 2026: fights start on purpose; was any enemy),
## as fighting men do (built 10 Dec 2026). Not archers (they never close with the
## enemy, 9.1), a shield wall or men under arrows (they stand), men stepping back (a pause, giving ground, a U,
## a feigned retreat, pulling out of a fight), a U (its ends walk their own paths), a column, nor
## while every fight it is in pauses.
## Only near an enemy group, so the search for enemy men costs nothing on the march.
func _steps_up(u) -> bool:
	if u.state == "routing" or u.state == "gone" or u.col or u.type == "archers" or u.shield or u.cover:
		return false
	if u.feign or u.withdrawing or u.push < 0.0 or battle.seam_moving(u):   # (its files being shoved back, 7.3 Part 3; giving ground: 3.4e step b, found 11 Dec 2026: its front rank stayed stepped up to the enemy while the rest of the block went back)
		return false
	if u.bend > 0.0 or u.straighten:
		return false   # (a U: its ends walk their own paths round him in files, 6.4; found 10 Dec 2026, men stepping up off those paths slowed the closing)
	for e in _step_up_foes(u):
		if e.state != "routing" and battle._dist_to_block(u.pos, e) - 0.5 * Vector2(u.w, u.d).length() < STEP_UP_NEAR:
			return true
	return false

## The enemy groups u's men may step up to: the one it was sent at, and those it already fights.
## Fights start on purpose (your words, 10 Dec 2026: "only when one of the sides, purposely
## positioning them close to the enemy in the way that they touch so they start fighting"): a man
## doesn't step up to an enemy his group was not sent at and is not fighting, however near; an
## enemy who walks into him he fights back (3.4c rule 2), for then they are fighting.
func _step_up_foes(u) -> Array:
	var out: Array = []
	# (nobody goes after men running in a rout: never chase, your words 12 Dec 2026; one who runs
	# past within reach is still struck)
	if u.attack_target != null and u.attack_target.state != "gone" and u.attack_target.state != "routing":
		out.append(u.attack_target)
	for e in u.engaged:
		if not (e in out) and e.state != "gone" and e.state != "routing":
			out.append(e)
	return out.slice(0, 6)

## The second half: the touches come back, and the groups that follow their men move with them.
func finish() -> void:
	_read_hits()
	for u in battle.units:   # the pressure on its men (3.4d, 11 Dec 2026)
		if _sizes.has(u.id) and u.state != "gone":
			var q: PackedFloat32Array = crowd.pressed(u.id)
			u.vuln[0] = q[0]; u.vuln[1] = q[1]; u.vuln[2] = q[2]
			u.crushed += q[3]; u.pressure = q[4]; u.crushing = int(q[5])
		else:
			u.pressure = 0.0; u.crushing = 0
	# a running crowd is where its men are: the group follows them; so is a loose group (3.4b)
	for u in battle.units:
		if not _sizes.has(u.id) or u.state == "gone":
			continue
		if u.state == "routing" and not u.run_stop:
			var r: PackedFloat32Array = crowd.report(u.id)
			u.pos = Vector2(r[0], r[1])
			_was[u.id] = u.pos
			continue
		if u.state == "routing":
			u.loose = false
			u.regroup = false
			continue
		if u.loose or flows(u):
			var r: PackedFloat32Array = crowd.report(u.id)
			# (a group never goes loose: your words, 12 Dec 2026, "loose men are impossible"; its men are tied
			# in the grid, 3.4f, and press forward only as far as their ties let them)
			if u.loose:
				u.pos = Vector2(r[0], r[1])
				_was[u.id] = u.pos
		elif u.regroup:
			var r: PackedFloat32Array = crowd.report(u.id)
			if r[3] <= maxf(2.0, u.count() * 0.02):
				u.regroup = false   # back in their ranks


func _read_hits() -> void:
	_hits.clear()
	var con: PackedFloat32Array = crowd.contacts()
	for q in con.size() / 6:
		var g := int(con[q * 6])
		var foe := int(con[q * 6 + 1])
		if not _hits.has(g):
			_hits[g] = {}
		_hits[g][foe] = [con[q * 6 + 2], con[q * 6 + 3], con[q * 6 + 4], con[q * 6 + 5]]


## The way a running man goes: the group's way out (battle.gd), home once clear.
func _run_dir(u) -> Vector2:
	var way: Vector2 = u.run_dir if u.run_dir != Vector2.ZERO else battle._rout_dir(u)
	if u.fleeing:
		way = (battle.camp_back[u.side] * 2.0 + way).normalized()
	return way.normalized()


## The men put out since the last step fall (the struck ones), and the group has as many bodies
## as men.
func _take_fallen(u) -> void:
	var n: int = u.count()
	var k := kind_of(u)
	var sz = _sizes.get(u.id)
	if sz != null and sz[1] == k and n < sz[0] and u.fallen > 0:
		# men put out: the men struck fall, each as likely as the blows on him; the man behind
		# steps into a fallen man's place (8.1, 4.2)
		var files: int = 0 if (u.col or u.loose or u.state == "routing" or _shifting(u) or u.trail_ride) else (-1 if Shapes.listed(u.formation) else Rules.files_of(sz[0], u.shape()))
		# (a column that ended at the enemy, its riders still coming on along the way to their places in its line: the
		# man behind a fallen one takes his place, as in any line (8.1). Found 17 Dec 2026: closed up by number instead,
		# each fall moved every rider after him one place on, the last of each rank across the whole line to the far
		# end of the next, and gaps opened along the enemy's back)
		if u.trail_ride and not u.col and not u.loose and u.state != "routing" and not Shapes.listed(u.formation):
			files = Rules.files_of(sz[0], u.shape())
		var tb_was: PackedFloat32Array = _trail_back.get(u.id, PackedFloat32Array())
		var at_was: PackedFloat32Array = crowd.bodies(u.id) if tb_was.size() == sz[0] else PackedFloat32Array()
		crowd.kill(u.id, mini(u.fallen, sz[0] - n), files, battle._kill(u, "front", false), battle._kill(u, "side", false), battle._kill(u, "rear", false))   # (plain rates: the crowd weighs each man by the pressure on him)
		if files < 0:
			# the places of the shape emptied by these falls (the end of each fallen man's file)
			for d in crowd.dropped(u.id):
				if int(d) < u.shape_left.size():
					u.shape_left.remove_at(int(d))
				if int(d) < u.fpush.size():
					u.fpush.remove_at(int(d))
					u.fpush_owed.remove_at(int(d))
			u.shape_ver += 1
		if at_was.size() == tb_was.size() * 3:
			# (how far along the way each rider is, kept for the riders still up: each found by where he stands, for nobody
			# moves as men fall. Found 17 Dec 2026: lost at every fall, the riders already off the way at their places
			# were taken to be where the way begins, and rode back round it from the enemy's back)
			var by_spot := {}
			for i in tb_was.size():
				by_spot[Vector2(at_was[i * 3], at_was[i * 3 + 1])] = tb_was[i]
			var at_now: PackedFloat32Array = crowd.bodies(u.id)
			var tb_now := PackedFloat32Array()
			tb_now.resize(at_now.size() / 3)
			for j in tb_now.size():
				tb_now[j] = by_spot.get(Vector2(at_now[j * 3], at_now[j * 3 + 1]), -1.0)
			_trail_back[u.id] = tb_now
	u.fallen = 0
	if sz != null and n < sz[0] and battle.shape_walking(u):
		_walk_on(u, n)
	if sz == null or sz[0] != n or sz[1] != k:
		var b: Vector2 = RIDER_BODY if k == 2 else (ARCHER_BODY if k == 1 else FOOT_BODY)
		crowd.group(u.id, u.side, k, n, b.x, b.y, RIDER_MASS if k == 2 else 1.0)
		_sizes[u.id] = [n, k]


## Foot split by hand (6.6b), before: the men's bodies as they stand, in the group's order (the
## fallen taken away first, so man i is the man in place i of its grid).
func men_now(u) -> PackedFloat32Array:
	_take_fallen(u)
	return crowd.bodies(u.id)


## ... and after: every man of each part goes to that part's own group exactly where he stands,
## facing as he faces; nobody walks anywhere. `parts`: [group, the numbers in the old group of its
## men, in the part's order]; the old group keeps the men in `own`, in that order.
func split_men(old, at: PackedFloat32Array, own: PackedInt32Array, parts: Array) -> void:
	var k := kind_of(old)
	var b: Vector2 = RIDER_BODY if k == 2 else (ARCHER_BODY if k == 1 else FOOT_BODY)
	for e in parts:
		var p = e[0]
		var idx: PackedInt32Array = e[1]
		crowd.group(p.id, p.side, k, idx.size(), b.x, b.y, 1.0)
		var pl := PackedFloat32Array()
		pl.resize(idx.size() * 3)
		for j in idx.size():
			pl[j * 3] = at[idx[j] * 3]
			pl[j * 3 + 1] = at[idx[j] * 3 + 1]
			pl[j * 3 + 2] = at[idx[j] * 3 + 2]
		crowd.place(p.id, pl)
		_sizes[p.id] = [idx.size(), k]
		_was[p.id] = p.pos
		_ranks_seen[p.id] = p.ranks
	# the old group: its own men first, in their new order (each keeps his body, his pace and his
	# ties), the rest (now in the other groups) dropped from the end
	var n: int = at.size() / 3
	var order := PackedFloat32Array()
	order.resize(n)
	var used := {}
	for j in own.size():
		order[j] = own[j]
		used[own[j]] = true
	var t: int = own.size()
	for i in n:
		if not used.has(i):
			order[t] = i
			t += 1
	permute(old.id, order)
	crowd.group(old.id, old.side, k, own.size(), b.x, b.y, 1.0)
	_sizes[old.id] = [own.size(), k]
	_was[old.id] = old.pos
	_ranks_seen[old.id] = old.ranks
	_layout.erase(old.id)


## Foot join (6.6c): the men of all the groups, `at` ([x, y, face] flat, in the joined group's
## order: man i takes place i of its grid), become `t`'s men, each where he stands; from there
## each walks to his place.
func join_men(t, at: PackedFloat32Array) -> void:
	var k := kind_of(t)
	var b: Vector2 = RIDER_BODY if k == 2 else (ARCHER_BODY if k == 1 else FOOT_BODY)
	var n: int = at.size() / 3
	crowd.group(t.id, t.side, k, n, b.x, b.y, 1.0)
	crowd.place(t.id, at)
	_sizes[t.id] = [n, k]
	_was[t.id] = t.pos
	_ranks_seen[t.id] = t.ranks
	_layout.erase(t.id)
	# (the other groups, gone, are taken off the field at the next step: begin)


## The group was moved on purpose (a column spreading along an enemy's line): its men keep
## where they stand and go to their new places, nothing put right as a jump.
func keep_place(u) -> void:
	_was[u.id] = u.pos
	_layout.erase(u.id)


## Still riding to their places in a new shape (a column formed or broken, a split, a join)?
func _shifting(u) -> bool:
	if u.shift_from.is_empty():
		return false
	if not u.form_at.is_empty():
		return battle.time < u.form_end + 1.0   # till the last of them is due at his place (battle._arrivals)
	var k: Dictionary = Rules.KINDS[u.type]
	var far: float = maxf(Rules.size_of(u.type, u.count(), u.shape()).x, ceilf(float(u.count()) / Ride.COL_FILES) * float(k["rank_depth"])) * 1.6 + 60.0
	return battle.time - u.shift_start < far / (battle.form_speed(u) * 0.8)


## Riders on a route or riding to their places in a new shape: each man's place on the ground.
func _world_places(u) -> void:
	if u.col:
		var a := Ride.column_flat(u.type, u.count(), u.trail, battle.time, u.id * 1.618)
		if not a.is_empty():
			u.col_len = a[a.size() - 1]
		_col_waiting(u, a)
		crowd.world(u.id, a)
	else:
		var sl := Rules.slots_of(u.type, u.count(), u.shape())
		if u.trail_ride:
			if _trail_places(u, sl):
				return
			u.trail_ride = false   # (all of them up at the front: each to his place)
		crowd.world_line(u.id, sl.to_byte_array().to_float32_array(), u.pos.x, u.pos.y, u.angle)


## A column that ended at the enemy (6.5): a rider still back along its way rides on along it, a few
## metres ahead of where he is, till he is up at the front; from there to his place. False when every
## rider is up. Only the riders outside the block are looked at on the way.
## How far back along the way each rider of a column that ended at the enemy is, kept from step to step:
## a rider goes on along the way, never ahead of where he is on it (found 16 Dec 2026: measured as the
## nearest point of the way, a rider passing behind our own line, across the enemy from the head, was
## taken to be up at the front and rode straight for his place, into our line; 6.5, "the rest follow
## behind it"). Renumbered with the riders (permute).
var _trail_back := {}   # group id -> PackedFloat32Array, each rider's way back from the head (-1: not known yet)
const TRAIL_AHEAD := 25.0   # m: the farthest on along the way a rider can be found from one step to the next
const TRAIL_BEHIND := 10.0  # m: the farthest back
const TRAIL_ON := 15.0     # m: a rider farther than this from the way when the column strikes is not on it yet


func trail_reset(u) -> void:
	_trail_back.erase(u.id)


## How far back along the way each rider of a column that ended at the enemy is (empty if not known for all of them).
func trail_back(u) -> PackedFloat32Array:
	var tb: PackedFloat32Array = _trail_back.get(u.id, PackedFloat32Array())
	if tb.size() != u.count():
		return PackedFloat32Array()
	for v in tb:
		if v < 0.0:
			return PackedFloat32Array()
	return tb


## Every renumbering of a group's men (crowd.permute: man i becomes the man who was order[i]), with what is
## kept about each man.
func permute(id: int, order) -> void:
	crowd.permute(id, order)
	if _trail_back.has(id):
		var old: PackedFloat32Array = _trail_back[id]
		if old.size() != order.size():
			_trail_back.erase(id)
			return
		var nw := PackedFloat32Array()
		nw.resize(old.size())
		for i in old.size():
			var k: int = int(order[i])
			nw[i] = old[k] if k >= 0 and k < old.size() else -1.0
		_trail_back[id] = nw


const TRAIL_LEAD := 8.0
const TRAIL_STRAIGHT := deg_to_rad(20.0)   # (the way bending less than this is still the head's last straight run in)
func _trail_places(u, sl: PackedVector2Array) -> bool:
	var n: int = u.count()
	var tl: PackedVector2Array = u.trail
	var at: PackedFloat32Array = crowd.bodies(u.id)
	if tl.size() < 2 or sl.size() != n or at.size() != n * 3:
		return false
	# (up at the front: from within this of its head, each to his place. Found 16 Dec 2026: it was the column's
	# own length, 300 m for 1,500 riders, so riders still round the route's last bend rode straight across to
	# their places and into our own line; the block check below already lets in every rider on its straight part)
	var near: float = 15.0
	var cum := PackedFloat32Array()   # each trail point's way back from the head
	cum.resize(tl.size())
	cum[tl.size() - 1] = 0.0
	for j in range(tl.size() - 2, -1, -1):
		cum[j] = cum[j + 1] + tl[j].distance_to(tl[j + 1])
	# (every rider on the way's last straight run in, the head's own, is up at the front: from there each rides to his
	# place. Found 17 Dec 2026: with only the last 15 m let off, all 1,500 riders came through the one point where the
	# head struck, piled behind the middle of his back, and only a thin front rank spread along it. Your words: "they
	# should attack as a column, touch as a column and then spread out". Riders still round a bend keep to the way.)
	var last: Vector2 = Vector2.ZERO
	for j in range(tl.size() - 1, 0, -1):
		var sv: Vector2 = tl[j] - tl[j - 1]
		if sv.length_squared() < 0.01:
			continue
		if last == Vector2.ZERO:
			last = sv.normalized()
		elif absf(last.angle_to(sv)) > TRAIL_STRAIGHT:
			break
		near = maxf(near, cum[j - 1])
	var rot: float = u.angle + PI * 0.5
	# (the bend nearest each rider found by the engine, by the same sums: the same bend. 13 Dec 2026, 3.6:
	# looking through every bend in script took 10 ms the step the column struck)
	var near_bend: PackedFloat32Array = crowd.nearest_bend(tl.to_byte_array().to_float32_array() + at, tl.size())
	var a := PackedFloat32Array()
	a.resize(n * 3)
	var any := false
	var prog: PackedFloat32Array = _trail_back.get(u.id, PackedFloat32Array())
	if prog.size() != n:
		prog = PackedFloat32Array()
		prog.resize(n)
		prog.fill(-1.0)   # (riders fallen since, or the first step: each where he is found)
	for i in n:
		var s: Vector2 = sl[i].rotated(rot) + u.pos
		a[i * 3] = s.x
		a[i * 3 + 1] = s.y
		a[i * 3 + 2] = u.angle
		var p := Vector2(at[i * 3], at[i * 3 + 1])
		# (no rider is taken to be up because he stands inside the block's outline: found 16 Dec 2026, a column of
		# 1,500 riders is a box 300 m long that ran back across the route's own bend, so riders still out on the route
		# went straight for their places, round the enemy's end and against our own line. Your words: "when drawing
		# the route they must follow that damn route, follow their comrades unless some enemy interrupts them")
		# where along the way he is: the nearest point of it
		var best := INF
		var back := 0.0
		var side := 0.0   # (how far to the side of it: he keeps it, so the column keeps its width)
		for j in ([int(near_bend[i])] if near_bend.size() == n else range(tl.size() - 1)):
			var s0: Vector2 = tl[j]
			var sv: Vector2 = tl[j + 1] - s0
			var l2: float = sv.length_squared()
			var f: float = clampf((p - s0).dot(sv) / l2, 0.0, 1.0) if l2 > 0.0 else 0.0
			var q: Vector2 = s0 + sv * f
			var dd: float = p.distance_squared_to(q)
			if dd < best:
				best = dd
				back = lerpf(cum[j], cum[j + 1], f)
				var sn: Vector2 = sv.normalized().orthogonal() if l2 > 0.0 else Vector2.ZERO
				side = clampf((p - q).dot(sn), -6.0, 6.0)
		var was: float = prog[i]
		if was < 0.0 and best > TRAIL_ON * TRAIL_ON:
			# (not on the way yet, still where he stood when the head struck: he joins it where it begins and rides it
			# like the rest. Found 16 Dec 2026: the nearest point of the way for riders still in the line behind our own
			# foot was the head, straight across our line and the enemy, so they rode at it and stuck on our line)
			back = cum[0]
			side = 0.0
		if was >= 0.0 and (back < was - TRAIL_AHEAD or back > was + TRAIL_BEHIND):
			# (the nearest point of the way is not where he can be: the nearest within reach of where he was)
			best = INF
			for j in tl.size() - 1:
				if cum[j + 1] > was + TRAIL_BEHIND or cum[j] < was - TRAIL_AHEAD:
					continue
				var s0: Vector2 = tl[j]
				var sv: Vector2 = tl[j + 1] - s0
				var l2: float = sv.length_squared()
				var f: float = clampf((p - s0).dot(sv) / l2, 0.0, 1.0) if l2 > 0.0 else 0.0
				var q: Vector2 = s0 + sv * f
				var dd: float = p.distance_squared_to(q)
				if dd < best:
					best = dd
					back = lerpf(cum[j], cum[j + 1], f)
					var sn: Vector2 = sv.normalized().orthogonal() if l2 > 0.0 else Vector2.ZERO
					side = clampf((p - q).dot(sn), -6.0, 6.0)
			if best == INF:
				back = was
		prog[i] = minf(back, was) if was >= 0.0 else back
		back = prog[i]
		if back <= near:
			continue   # (up at the front: to his place)
		any = true
		var want: float = back - TRAIL_LEAD
		var k := tl.size() - 2
		while k > 0 and cum[k] < want:
			k -= 1
		var seg: float = cum[k] - cum[k + 1]
		var g: Vector2 = tl[k].lerp(tl[k + 1], clampf((cum[k] - want) / seg, 0.0, 1.0) if seg > 0.0 else 0.0)
		var gs: Vector2 = tl[k + 1] - tl[k]
		if gs.length_squared() > 0.0:
			g += gs.normalized().orthogonal() * side
		a[i * 3] = g.x
		a[i * 3 + 1] = g.y
		a[i * 3 + 2] = (tl[k + 1] - tl[k]).angle()
	_trail_back[u.id] = prog
	if any:
		crowd.world(u.id, a)
	return any


## A column filing off (6.5): the rows whose places are not yet on the trail the head has ridden
## (beyond its start the places run straight on, out past the line) wait where they stood in the
## line, and ride to their places as the head draws the column out; row by row, never back.
## (Play, 9 Dec: "they circles around each other for a while before going down that path":
## every rider rode out to a place far beyond the line and turned back.)
var _col_wait := {}   # group id -> [where each man stood, [x, y, face] flat; rows let go]
var _stop_at := {}    # group id -> where each man of a stopped column stood when it stopped, [x, y, face] flat
func _col_waiting(u, a: PackedFloat32Array) -> void:
	if not _col_wait.has(u.id):
		return
	var w: Array = _col_wait[u.id]
	var wait: PackedFloat32Array = w[0]
	var n: int = u.count()
	if wait.size() != n * 3 or a.size() < n * 3 or u.trail.size() < 2:
		_col_wait.erase(u.id)
		return
	var ln := 0.0
	for i in range(1, u.trail.size()):
		ln += u.trail[i].distance_to(u.trail[i - 1])
	var rd := float(Rules.KINDS[u.type]["rank_depth"])
	var files := mini(Ride.COL_FILES, n)
	var rows := ceili(float(n) / files)
	var go: int = maxi(int(w[1]), mini(rows, int(floorf(ln / rd + 0.5))))
	w[1] = go
	if go >= rows:
		_col_wait.erase(u.id)
		return
	for i in range(go * files, n):
		a[i * 3] = wait[i * 3]
		a[i * 3 + 1] = wait[i * 3 + 1]
		a[i * 3 + 2] = wait[i * 3 + 2]


## Each man's place in the group's own frame (x across the front, -y toward it) and how he
## faces, against the group's facing. Laid out again only when the shape changes.
func _send_layout(u, n: int) -> void:
	var reforming: bool = u.reform_t < 1.0 and u.reform_from > 0 and u.state != "routing"
	var key := [u.type, n, u.shape(), u.formation, u.shape_n, u.shape_ver, u.bend, u.hollow, u.wrap, u.wrap_on, u.held, u.turn, u.both, u.face_q, u.reform_from, u.reform_t if reforming else 1.0, u.sb.duplicate(), u.ss.duplicate(), u.seam_hold.duplicate(), u.fpush.duplicate(), _shell_key(u)]   # (copies: kept as they are now, to tell when they change)
	if _layout.get(u.id) == key:
		return
	_layout[u.id] = key
	crowd.slots(u.id, local_places(u, n, reforming))
	if Shapes.listed(u.formation):
		# who steps into a fallen man's place, and who steps up to an enemy, by the shape's own links (0.6)
		var sh: Dictionary = u.shape_now()
		var links := PackedFloat32Array()
		links.resize(n * 4)
		for i in n:
			links[i * 4] = sh["bh"][i]
			links[i * 4 + 1] = sh["bs"][i]
			links[i * 4 + 2] = sh["rk"][i]
			links[i * 4 + 3] = sh["fm"][i]
		crowd.fill(u.id, links)
		_filled[u.id] = true
	elif _filled.has(u.id):
		crowd.fill(u.id, PackedFloat32Array())
		_filled.erase(u.id)


func local_places(u, n: int, reforming: bool) -> PackedFloat32Array:
	if Shapes.listed(u.formation):
		var sh: Dictionary = u.shape_now()
		var lo := PackedFloat32Array()
		lo.resize(n * 3)
		var walk: bool = reforming and u.form_start.size() == n   # (on their way into it by an order: each place slides from where its man stood, 0.6)
		var pushed: bool = u.fpush.size() == n
		var e := smoothstep(0.0, 1.0, u.reform_t)
		for i in n:
			var p: Vector2 = sh["pos"][i]
			if walk:
				p = u.form_start[i].lerp(p, e)
			if pushed:
				p -= Vector2(sin(sh["face"][i]), -cos(sh["face"][i])) * u.fpush[i]   # (its file shoved back by a pusher, along the way its men face: the seam on a shape, 0.6 step 4)
			lo[i * 3] = p.x
			lo[i * 3 + 1] = p.y
			lo[i * 3 + 2] = sh["face"][i]
		return lo
	var k: Dictionary = Rules.KINDS[u.type]
	var fr := float(k["frontage"])
	var rd := float(k["rank_depth"])
	var files: int = Rules.files_of(n, u.shape())
	var s: Vector2 = Rules.size_of(u.type, n, u.shape())
	var rows: int = ceili(float(n) / files)
	var banded: bool = Rules.banded(u.type)
	var sl := Rules.slots_of(u.type, n, u.shape()) if banded else PackedVector2Array()
	var start: PackedVector2Array = (u.form_start if u.form_start.size() == n else Ride.reform_starts(u.type, n, u.reform_from, u.ranks)) if reforming else PackedVector2Array()
	var ease := smoothstep(0.0, 1.0, u.reform_t)
	var bend: float = u.bend
	var half_w: float = s.x * 0.5
	var front_ly: float = -s.y * 0.5 + rd * 0.5
	var back_from: int = rows - rows / 2 if u.both else 1 << 30
	var close_len: float = Rules.u_close_len(half_w, front_ly, s.y, fr, bend, u.hollow, u.wrap_on, rd, u.held) if u.wrap > 0.0 and bend > 0.0 else 0.0
	var shell: Dictionary = battle.shield_men(u) if n == u.count() else {}
	var out := PackedFloat32Array()
	out.resize(n * 3)
	for i in n:
		var r: int = i / files
		var lx: float = -s.x * 0.5 + (i % files + 0.5) * fr
		var ly: float = -s.y * 0.5 + (r + 0.5) * rd
		if banded:
			lx = sl[i].x
			ly = sl[i].y
		# a feigned retreat: each man turns about where he stands (the line never turns: 4.5);
		# only those who run back: the ends hold their ground, facing the enemy
		# turned on their spots to the first enemy to attack them (the lock, 16 Dec 2026)
		var face: float = PI * u.turn + u.face_q * PI * 0.5
		if u.turn > 0.0 and not u.is_cav():
			face = PI * u.turn * clampf(Rules.u_goes_back(lx, half_w, Vector2.ZERO) * 3.0, 0.0, 1.0)
		if reforming:
			lx = lerpf(start[i].x, lx, ease)
			ly = lerpf(start[i].y, ly, ease)
		if bend > 0.0:
			# the U, and its ends closing round an enemy in it, turned inward (6.4b)
			var q := Rules.u_place(lx, ly, half_w, front_ly, s.y, fr, bend, u.hollow, u.wrap, u.wrap_on, close_len, u.held)
			lx = q.x
			ly = q.y
			face += q.z
		if shell.has(i):
			face = float(shell[i])   # a man of a shield selection: out from his line, or toward the enemy it faces (7.4)
		if not u.sb.is_empty() and u.sb.size() == files and r < u.ss.size():
			# the files an enemy pushes back and the rows one pushes aside, each as one block, on one grid: the stair-step
			# seam (7.3, Part 3; front and side, 16 Dec 2026), a man held short where his spot is taken (the corner guard)
			var h: Vector2 = u.seam_hold.get(i % files + r * files, Vector2.ZERO)
			lx += u.ss[r] - h.x
			ly += u.sb[i % files] - h.y
		if r >= back_from:
			face = PI   # facing both ways: the back half turned round (4.4)
		out[i * 3] = lx
		out[i * 3 + 1] = ly
		out[i * 3 + 2] = face
	return out


## What turns u's men by its shield selections (7.4): those up, their legs, and where each enemy they face stands, against
## the group, to half a metre and a degree: its men turn again as either moves. Laid out again only when it changes.
func _shell_key(u) -> Array:
	var out: Array = []
	for s in battle.sels_up(u):
		out.append(s["id"])
		out.append(s["legs"])
		out.append(s.get("mode", "out"))
		out.append(s.get("aim", []))   # (the point faced, in the group's frame, to a quarter metre)
	return out


## Men fell on the way into a new shape (0.6 step 3; arrows don't stop it): the places are numbered again, so each starts
## again from where its man is now, on the same clock, and they all still get there together.
func _walk_on(u, n: int) -> void:
	var at: PackedFloat32Array = crowd.bodies(u.id)
	if at.size() != n * 3:
		return
	var e := smoothstep(0.0, 1.0, u.reform_t)
	u.form_start = PackedVector2Array()
	var to := local_places(u, n, false)
	var frame: float = -(u.angle + PI * 0.5)
	var start := PackedVector2Array()
	start.resize(n)
	for i in n:
		var p: Vector2 = (Vector2(at[i * 3], at[i * 3 + 1]) - u.pos).rotated(frame)
		var t := Vector2(to[i * 3], to[i * 3 + 1])
		start[i] = t if e > 0.95 else (p - t * e) / (1.0 - e)
	u.form_start = start
