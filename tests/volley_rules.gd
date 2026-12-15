extends SceneTree

const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Rules = preload("res://scripts/rules/rules.gd")
## The arrows you see (7.5, Part 5): Live Archers x 0.10 a second, from the archers to the ground of their fire box;
## within 133 m the front three rows straight and low, the rest lobbed; past it all lobbed; stuck 3 to 5 s; from a
## group you can't see, only where they land. A picture only: the battle is the same with them or without.
## Run: --headless --path . --script res://tests/volley_rules.gd


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])


## Our archers (300) alone, enemy infantry 100 m before them; the enemy archers far off.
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
	var a = null
	var e = null
	var ar = null
	for x in b.units:
		if x.side == 0 and x.type == "archers" and a == null:
			a = x
		elif x.side == 1 and x.type == "infantry" and e == null:
			e = x
		elif x.side == 1 and x.type == "archers" and ar == null:
			ar = x
	for x in b.units:
		if x != a and x != e and x != ar:
			x.state = "gone"
			x.pos = Vector2(-90000 - x.id * 500, -90000)
	a.men = 300.0
	a.max_men = 300.0
	b.advance(30.0)   # (formed up at 300 first)
	e.angle = a.angle + PI
	e.pos = a.pos + a.facing() * 100.0
	ar.pos = a.pos + Vector2(1200.0, 0.0)
	b.advance(0.5)
	return [field, b, a, e, ar]


func _box(on) -> Dictionary:
	return {"pos": on.pos, "angle": on.angle, "w": on.width(), "d": on.depth()}


func _in_box(p: Vector2, box: Dictionary) -> bool:
	var q: Vector2 = (p - box["pos"]).rotated(-float(box["angle"]))
	return absf(q.x) <= float(box["d"]) * 0.5 + 0.01 and absf(q.y) <= float(box["w"]) * 0.5 + 0.01


func _run() -> void:
	var s: Array = await _make()
	var b = s[1]
	var a = s[2]
	var e = s[3]
	var ar = s[4]
	# 1. 100 m: how many, where to, how high
	a.fire_box = _box(e)
	b.flights = []
	var t0: float = b.time
	for k in 40:
		b.advance(0.1)   # (4 s: none has faded yet, the first straight ones going at 1.6 + 3 s)
	var men: float = a.men
	var n: int = b.flights.filter(func(f): return float(f[2]) >= t0 - 0.11).size()
	var want: float = 300.0 * 0.10 * 4.0
	_check(a.shooting and absf(n - want) <= 2.0, "300 archers shooting 4 s: %d arrows drawn (300 x 0.10 x 4 = %d)" % [n, int(want)])
	var inside := 0
	var flat := 0
	var lob_ok := true
	var stick_ok := true
	for f in b.flights:
		if _in_box(f[1], a.fire_box):
			inside += 1
		var d: float = (f[0] as Vector2).distance_to(f[1])
		if absf(float(f[4]) - d * 0.25) > 0.01:
			flat += 1   # (not a lob's height, a quarter of the way: shot straight)
			if float(f[4]) > d * 0.1:
				lob_ok = false   # (a straight one rises little: 3.5 m at 100 m)
		var stuck: float = float(f[5]) - float(f[2]) - float(f[3])
		if stuck < 2.999 or stuck > 5.001:
			stick_ok = false
	var files: int = Rules.files_of(a.count(), a.shape())
	var share: float = minf(3.0 * files, a.count()) / float(a.count())
	var got: float = float(flat) / maxf(b.flights.size(), 1)
	_check(inside == b.flights.size(), "every arrow comes down inside the fire box (%d of %d)" % [inside, b.flights.size()])
	_check(absf(got - share) < 0.12 and lob_ok, "within 133 m: %d%% straight and low (the front three rows: %d%% of the men), the rest lobbed high" % [roundi(got * 100.0), roundi(share * 100.0)])
	_check(stick_ok, "each stays stuck 3 to 5 s once down")
	# 2. 250 m: all lobbed
	e.pos = a.pos + a.facing() * 250.0
	b.advance(0.2)
	a.fire_box = _box(e)
	b.flights = []
	for k in 30:
		b.advance(0.1)
	var flat2: int = b.flights.filter(func(f): return absf(float(f[4]) - (f[0] as Vector2).distance_to(f[1]) * 0.25) > 0.01).size()
	_check(b.flights.size() > 0 and flat2 == 0, "at 250 m: all %d lobbed, none straight" % b.flights.size())
	var tt_ok := true
	for f in b.flights:
		var d: float = (f[0] as Vector2).distance_to(f[1])
		if absf(float(f[3]) - sqrt(2.0 * d / 9.8)) > 0.01:
			tt_ok = false
	_check(tt_ok, "each in the air as long as an arrow lobbed at 45° takes that far (about 7 s at 250 m)")
	# 3. stopped: no new ones; the old fade
	a.fire_box = {}
	b.advance(0.2)
	var left: int = b.flights.size()
	for k in 140:
		b.advance(0.1)
	var none_new: bool = b.flights.filter(func(f): return float(f[2]) > b.time - 13.0).size() <= left
	b._spawn_volleys(0.1)   # (the gone swept out)
	_check(none_new and b.flights.is_empty(), "they stop: no new arrows, and the last are gone 7 + 5 s later (%d were in the air or stuck)" % left)
	# 4. the fog: arrows of enemy archers you can't see
	ar.shooting = true
	ar.fire_box = _box(a)
	ar.spotted = false
	b.flights = []
	b._spawn_volleys(1.0)
	var hidden_ok: bool = b.flights.size() > 0 and b.flights.all(func(f): return not bool(f[6]))
	_check(hidden_ok, "unseen archers shooting at us: %d arrows drawn only as they fall (none from where they stand)" % b.flights.size())
	ar.fire_box = {"pos": a.pos + Vector2(0.0, -2.0e6), "angle": 0.0, "w": 20.0, "d": 20.0}
	b.flights = []
	b._spawn_volleys(1.0)
	_check(b.flights.is_empty() or b.field.can_see(a.pos, 1.7, ar.fire_box["pos"], 0.5), "unseen archers shooting where none of ours can see: no arrows drawn (%d)" % b.flights.size())
	ar.shooting = false
	ar.fire_box = {}
	# 5. only a picture: the same battle without the arrows drawn
	var s2: Array = await _make()
	var b2 = s2[1]
	s2[2].fire_box = _box(s2[3])
	b2.set_meta("x", 1)
	var s3: Array = await _make()
	var b3 = s3[1]
	s3[2].fire_box = _box(s3[3])
	for k in 200:
		b2.advance(0.1)
		b3.advance(0.1)
		b3.flights = []
		b3._volley_rng.seed = k * 7919 + 1   # (other dice for the picture)
	_check(is_equal_approx(s2[3].men, s3[3].men) and s2[3].men < s3[3].max_men, "the same battle with other arrows drawn: the target %.3f men both times" % s2[3].men)
	quit()
