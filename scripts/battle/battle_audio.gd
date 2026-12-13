extends Node2D
## The sounds of the battle (13 Dec 2026, your words: "Use all the soundpacks", "add all of them to
## the game"). It only listens: it reads the battle each frame and never changes it, and throws its
## own dice, so a battle with sound is the very same battle as one without (tests run without it).
##
## What you hear follows what you see: each sound comes from its place on the field, panned left or
## right across the screen, fading as it lies off the screen; zoomed in among the men you hear each
## blow and step, zoomed out the fighting and the hooves blend into one roar. Only groups you can
## see make sounds (your own, and the enemy's you have spotted).

const Lists = preload("res://scripts/battle/sound_list.gd")
const Rules = preload("res://scripts/rules/rules.gd")

const POOL := 48             # one-shot sounds at once
const MAX_PER_SEC := 16.0    # one-shot sounds started a second, at most, all kinds together

var b                        # the battle
var rng := RandomNumberGenerator.new()
var _pool: Array = []
var _next := 0
var _streams := {}           # path -> stream
var _beds := {}              # name -> {"p": player, "vol": smoothed 0..1}
var _was := {}               # group id -> {"men", "state", "cover", "pace", "volley"}
var _later: Array = []       # [at (s, real), kind, place, db]
var _clock := 0.0            # real seconds since the battle opened
var _budget := 0.0           # one-shots that may still start this moment
var _rates := {}             # kind -> one-shots owed (fractions carry over)
var _deaths := {}            # group id -> men fallen, not yet heard
var _started := false
var _ended := false
var _banner_in := 3.0
var _grind_in := 2.0
var played := {}            # kind -> sounds started (for the checks)


func setup(battle) -> void:
	b = battle
	rng.randomize()
	if AudioServer.get_bus_index("Battle") == -1:
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, "Battle")
		AudioServer.set_bus_send(i, "Master")
	var bi := AudioServer.get_bus_index("Battle")
	if AudioServer.get_bus_effect_count(bi) == 0:
		var lim := AudioEffectHardLimiter.new()   # many sounds at once never crackle past full loudness
		lim.ceiling_db = -1.0
		AudioServer.add_bus_effect(bi, lim)
	_ask_all()
	for i in POOL:
		var p := AudioStreamPlayer2D.new()
		p.bus = "Battle"
		p.attenuation = 1.0
		add_child(p)
		_pool.append(p)
	# the long recordings, looped under everything: the din of the fighting, the hooves
	for name in ["fight1", "fight2", "fight3", "gallop1", "gallop2", "gallop3", "gallop4"]:
		var e: Array = Lists.SOUNDS[name][0]
		var got: AudioStream = _stream(e[0])
		if got == null:
			continue   # (a sound missing from the game: the battle goes on without it)
		var s: AudioStream = got.duplicate()
		if "loop" in s:
			s.loop = true
		var p := AudioStreamPlayer2D.new()
		p.bus = "Battle"
		p.stream = s
		p.attenuation = 0.6
		p.volume_db = -80.0
		add_child(p)
		_beds[name] = {"p": p, "vol": 0.0, "gain": float(e[1])}


func _stream(path: String) -> AudioStream:
	if not _streams.has(path):
		# (asked for in the background when the battle opened: waits only if not loaded yet)
		_streams[path] = ResourceLoader.load_threaded_get(path) if _asked.has(path) else load(path)
	return _streams[path]


## Every battle sound asked for at once when the battle opens, loaded in the background: loaded on first
## use, each took 10 ms of the frame it was heard in, many times in a fight (13 Dec 2026, 3.6).
var _asked := {}
func _ask_all() -> void:
	for kind in Lists.SOUNDS:
		for e in Lists.SOUNDS[kind]:
			var path: String = e[0]
			if _asked.has(path) or _streams.has(path) or not ResourceLoader.exists(path):
				continue
			if ResourceLoader.load_threaded_request(path) == OK:
				_asked[path] = true


## How close the camera is: 0 far out over the whole field, 1 down among the men.
func _near() -> float:
	var z: float = get_viewport().get_canvas_transform().get_scale().x
	return clampf(inverse_lerp(log(0.3), log(3.2), log(maxf(z, 0.01))), 0.0, 1.0)


## How much a place on the field is on the screen: 1 on it, falling to 0 a screen-width off it.
func _seen(p: Vector2) -> float:
	var vs: Vector2 = get_viewport().get_visible_rect().size
	var s: Vector2 = get_viewport().get_canvas_transform() * p
	var dx: float = maxf(absf(s.x - vs.x * 0.5) - vs.x * 0.5, 0.0) / vs.x
	var dy: float = maxf(absf(s.y - vs.y * 0.5) - vs.y * 0.5, 0.0) / vs.y
	return clampf(1.0 - (dx + dy), 0.0, 1.0)


## One sound of a kind, from a place on the field. `db`: louder or softer than its kind's level.
func play(kind: String, at: Vector2, db := 0.0, force := false) -> void:
	if not force:
		if _budget < 1.0:
			return
		_budget -= 1.0
	var list: Array = Lists.SOUNDS.get(kind, [])
	if list.is_empty():
		return
	played[kind] = int(played.get(kind, 0)) + 1
	var e: Array = list[rng.randi() % list.size()]
	var p: AudioStreamPlayer2D = null
	for i in POOL:
		var q: AudioStreamPlayer2D = _pool[(_next + i) % POOL]
		if not q.playing:
			p = q
			_next = (_next + i + 1) % POOL
			break
	if p == null:
		p = _pool[_next]
		_next = (_next + 1) % POOL
	var vs: Vector2 = get_viewport().get_visible_rect().size
	p.stream = _stream(e[0])
	p.max_distance = vs.x * 1.6
	p.global_position = at
	p.pitch_scale = rng.randf_range(0.94, 1.06)
	p.volume_db = float(e[1]) + db
	p.play()


func later(secs: float, kind: String, at: Vector2, db := 0.0, force := true) -> void:
	_later.append([_clock + secs, kind, at, db, force])


## The men's answer to an order when it reaches them (battle.gd tells us).
func order_heard(u, kind: String) -> void:
	if u == null or u.side != b.me or u.state == "gone":
		return   # (your own groups only: you don't hear the enemy's orders reach his men)
	var n := 4 if u.men >= 300 else 2
	match kind:
		"attack":
			for i in n:
				later(rng.randf_range(0.0, 0.9), "draw", _in_block(u), 0.0, false)
			if u.is_cav():
				later(0.4, "horn", u.pos, -6.0)
		"halt", "cancel":
			for i in n:
				later(rng.randf_range(0.0, 0.9), "sheath", _in_block(u), 0.0, false)
		"shield":
			for i in n + 2:
				later(rng.randf_range(0.0, 1.2), "shield", _in_block(u), 0.0, false)
		_:
			for i in n:
				later(rng.randf_range(0.0, 0.9), "gear", _in_block(u), -2.0, false)


func _hears(u) -> bool:
	return u != null and u.state != "gone" and (u.side == b.me or u.spotted)


## A man somewhere in the group's block.
func _in_block(u) -> Vector2:
	var l := Vector2(rng.randf_range(-0.5, 0.5) * u.d, rng.randf_range(-0.5, 0.5) * u.w)
	return u.pos + l.rotated(u.angle)


func _process(delta: float) -> void:
	if b == null:
		return
	_clock += delta
	var running: bool = not b.paused and b.winner == -1
	var near := _near()
	var close_db: float = lerpf(-14.0, 0.0, near)   # single blows and steps: soft from far up
	_budget = minf(_budget + MAX_PER_SEC * delta, 6.0)
	for x in _later.duplicate():
		if x[0] <= _clock:
			_later.erase(x)
			play(x[1], x[2], x[3] + close_db, x[4])
	# the horn as the battle begins; the bell when it is over
	if not _started and b.time > 0.0:
		_started = true
		var mid := Vector2.ZERO
		var k := 0
		for u in b.units:
			if u.side == b.me:
				mid += u.pos
				k += 1
		if k > 0:
			play("horn", mid / k, 0.0, true)
	if not _ended and b.winner != -1:
		_ended = true
		var c: Vector2 = get_viewport().get_canvas_transform().affine_inverse() * (get_viewport().get_visible_rect().size * 0.5)
		for i in 3:
			later(0.5 + i * 2.6, "bell", c)
	var fight := 0.0
	var fight_at := Vector2.ZERO
	var fighters: Array = []      # [group, place, weight]
	var gallop := 0.0
	var gallop_at := Vector2.ZERO
	var walkers: Array = []       # [group, weight]
	var riders_walk: Array = []
	var gdt: float = delta * b.speed if running else 0.0   # battle seconds this frame
	for u in b.units:
		if not _hears(u):
			_was.erase(u.id)
			continue
		var was: Dictionary = _was.get(u.id, {"men": u.men, "state": u.state, "cover": u.cover, "shield": u.shield, "pace": u.pace, "volley": rng.randf_range(0.0, 10.0)})
		var seen := _seen(u.pos)
		# blows where it touches an enemy
		for t in u.touches:
			var at: Vector2 = (u.pos + t["foe"].pos) * 0.5
			var wgt: float = float(t["foe_men"]) * _seen(at)
			if wgt > 0.0:
				fight += wgt
				fight_at += at * wgt
				fighters.append([u, t["foe"], wgt])
		# men falling
		if u.men < float(was["men"]) and seen > 0.0:
			_deaths[u.id] = float(_deaths.get(u.id, 0.0)) + (float(was["men"]) - u.men) * seen
		# moving
		if seen > 0.0 and u.state != "fighting":
			if u.is_cav() and u.pace == "charge":   # galloping: the charge (at the trot, hoof beats: below)
				gallop += u.men * seen
				gallop_at += u.pos * u.men * seen
				if u.pace == "charge" and was["pace"] != "charge":
					play("charge", u.pos, 0.0, true)
			elif u.is_cav() and u.pace in ["walk", "quick"]:
				riders_walk.append([u, u.men * seen * (2.0 if u.pace == "quick" else 1.0)])
			elif not u.is_cav() and u.pace in ["walk", "quick"]:
				walkers.append([u, u.men * seen])
		if u.state == "routing" and was["state"] != "routing" and seen > 0.0:
			for i in 3:
				later(rng.randf_range(0.0, 1.5), "death", _in_block(u), -3.0)
		if ((u.cover and not was["cover"]) or (u.shield and not was["shield"])) and seen > 0.0:
			for i in 4:
				later(rng.randf_range(0.0, 1.0), "shield", _in_block(u), -2.0)
		# archers shooting: a volley each time they loose (Rules.SHOTS_PER_MIN a minute)
		var volley: float = float(was["volley"])
		if u.shooting and running:
			volley -= gdt
			if volley <= 0.0:
				volley += 60.0 / Rules.SHOTS_PER_MIN
				_volley(u, _in_box(u.fire_box), u.fire_box.get("pos", u.pos))
		_was[u.id] = {"men": u.men, "state": u.state, "cover": u.cover, "shield": u.shield, "pace": u.pace, "volley": volley}
	if not running:
		fight = 0.0
		gallop = 0.0
		walkers.clear()
		riders_walk.clear()
		_deaths.clear()
	# the din: three recordings that come in one after another as more men fight
	if fight > 0.0:
		fight_at /= fight
	_bed("fight1", fight_at, clampf(fight / 20.0, 0.0, 1.0), delta)
	_bed("fight2", fight_at, clampf((fight - 60.0) / 240.0, 0.0, 1.0), delta)
	_bed("fight3", fight_at, clampf((fight - 300.0) / 900.0, 0.0, 1.0), delta)
	# hooves: one horse, a few, a squadron, a host
	if gallop > 0.0:
		gallop_at /= gallop
	_bed("gallop1", gallop_at, clampf(gallop / 10.0, 0.0, 1.0) * clampf((120.0 - gallop) / 80.0, 0.0, 1.0), delta)
	_bed("gallop2", gallop_at, clampf((gallop - 30.0) / 100.0, 0.0, 1.0), delta)
	_bed("gallop3", gallop_at, clampf((gallop - 150.0) / 300.0, 0.0, 1.0), delta)
	_bed("gallop4", gallop_at, clampf((gallop - 400.0) / 600.0, 0.0, 1.0), delta)
	# single blows, each from a place where the fronts meet
	if fight > 0.0:
		_owe("blow", minf(sqrt(fight) * 0.9, 10.0) * delta)
		while _rates["blow"] >= 1.0:
			_rates["blow"] -= 1.0
			var f: Array = _pick(fighters)
			var at: Vector2 = (_in_block(f[0]) + _in_block(f[1])) * 0.5
			var r := rng.randf()
			play("clash" if r < 0.55 else ("swing" if r < 0.75 else "armour"), at, close_db)
	# men falling: a cry, a body, a helmet on the ground
	for id in _deaths.keys():
		var u = b.units[id]
		while _deaths[id] >= 1.0:
			_deaths[id] -= 1.0
			play("death", _in_block(u), close_db - 2.0)
	# marching feet and the rattle of their gear, and horses at the walk (heard only close)
	if near > 0.25:
		for w in walkers:
			_owe("step%d" % w[0].id, minf(w[1] / 60.0, 6.0) * delta)
			while _rates["step%d" % w[0].id] >= 1.0:
				_rates["step%d" % w[0].id] -= 1.0
				play("step" if rng.randf() < 0.65 else "gear", _in_block(w[0]), close_db - 4.0)
		for w in riders_walk:
			_owe("hoof%d" % w[0].id, minf(w[1] / 25.0, 6.0) * delta)
			while _rates["hoof%d" % w[0].id] >= 1.0:
				_rates["hoof%d" % w[0].id] -= 1.0
				play("hoof", _in_block(w[0]), close_db - 3.0)
	# messengers riding with your orders
	if running:
		for c in b.couriers:
			if c["side"] != b.me or float(c.get("wait", 0.0)) > 0.0 or _seen(c["pos"]) <= 0.0:
				continue
			_owe("courier", 3.0 * delta)
		while float(_rates.get("courier", 0.0)) >= 1.0:
			_rates["courier"] -= 1.0
			for c in b.couriers:
				if c["side"] == b.me and float(c.get("wait", 0.0)) <= 0.0 and _seen(c["pos"]) > 0.0:
					play("hoof", c["pos"], close_db - 4.0)
					break
	# the field: banners in the wind; before the battle, men sharpening their blades
	_banner_in -= delta
	if _banner_in <= 0.0:
		_banner_in = rng.randf_range(4.0, 9.0)
		var mine = _mine_on_screen()
		if mine != null:
			play("banner", _in_block(mine), -4.0, true)
	if not _started:
		_grind_in -= delta
		if _grind_in <= 0.0:
			_grind_in = rng.randf_range(3.0, 7.0)
			var mine = _mine_on_screen()
			if mine != null:
				play("grind" if rng.randf() < 0.6 else "gear", _in_block(mine), close_db - 4.0, true)


func _owe(key: String, n: float) -> void:
	_rates[key] = float(_rates.get(key, 0.0)) + n


func _pick(list: Array) -> Array:
	var total := 0.0
	for x in list:
		total += x[2]
	var r := rng.randf() * total
	for x in list:
		r -= x[2]
		if r <= 0.0:
			return x
	return list[list.size() - 1]


func _mine_on_screen():
	var seen: Array = []
	for u in b.units:
		if u.side == b.me and u.state != "gone" and _seen(u.pos) >= 0.5:
			seen.append(u)
	return null if seen.is_empty() else seen[rng.randi() % seen.size()]


## The group with the most men in a fire box, where the arrows are heard landing; null if empty.
func _in_box(box: Dictionary):
	var best = null
	var most := 0.0
	for g in b.units:
		if g.state == "gone":
			continue
		var k: float = b.men_in_box(g, box).x
		if k > most:
			most = k
			best = g
	return best


## One volley: the arrows drawn and nocked, loosed, in the air, and striking.
## (target: the group most in the fire box, or null for arrows into empty ground at `to`, 9.2)
func _volley(u, target, to: Vector2) -> void:
	var mid: Vector2 = (u.pos + to) * 0.5
	var flight: float = clampf(u.pos.distance_to(to) / 60.0, 0.6, 3.0) / maxf(b.speed / 4.0, 1.0)
	var big: bool = u.men >= 200
	later(0.0, "nock", _in_block(u), -2.0)
	later(0.5, "nock", _in_block(u), -4.0)
	later(1.0, "shoot", _in_block(u))
	later(1.08, "shoot", _in_block(u), -3.0)
	if big:
		later(1.15, "shoot", _in_block(u), -5.0)
	later(1.2, "volley" if big else "fly", mid)
	later(1.2 + flight * 0.5, "fly", (mid + to) * 0.5, -3.0)
	if target == null:
		return   # (into the ground: the flight is heard, not where each one lands)
	var on_shields: bool = target.shield or target.cover
	for i in (4 if big else 2):
		later(1.2 + flight + rng.randf_range(0.0, 0.4), "shield" if on_shields and rng.randf() < 0.7 else "hit", _in_block(target), -4.0)


func _bed(name: String, at: Vector2, want: float, delta: float) -> void:
	if not _beds.has(name):
		return   # (its sound is missing from the game)
	var bd: Dictionary = _beds[name]
	bd["vol"] = move_toward(float(bd["vol"]), want, delta * 0.8)
	var p: AudioStreamPlayer2D = bd["p"]
	if float(bd["vol"]) <= 0.001:
		if p.playing:
			p.stop()
		return
	if at != Vector2.ZERO:
		p.global_position = p.global_position.lerp(at, minf(delta * 3.0, 1.0)) if p.playing else at
	p.max_distance = get_viewport().get_visible_rect().size.x * 2.5
	p.volume_db = float(bd["gain"]) + linear_to_db(float(bd["vol"]))
	if not p.playing:
		p.play(rng.randf_range(0.0, maxf(p.stream.get_length() - 5.0, 0.0)))
