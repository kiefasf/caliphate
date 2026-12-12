extends RefCounted
## The enemy general (Game Design 14). He gives orders exactly as you do: plain orders to each
## group's general, carried by messengers, with the same delays. He sees only what his men see.
##
## He plays the game's own arithmetic (8.2, 8.5): a group falls back when its danger bar reaches
## Rules.BAR_BACK and flees at Rules.BAR_FLEE, and blows on a side or the rear fill it far faster
## than blows on the front; and only men facing their foe fight, so a blow on a side or the rear
## costs the striker nothing. He works out the bar a blow would bring (bar_if_struck) before he
## strikes. So he breaks your army one group at a time:
## - the pin: his foot march straight at your line, each group in its own lane, and hold each of
##   your groups by its front;
## - the hammer: his riders ride round the end of your line along a route and charge into the
##   rear of a pinned group (enough to send its danger bar past the mark), then the next;
## - rolling up: a foot group whose enemy has run turns on the open side of the next one
##   (when that would send his danger bar past the mark), and so on down the line;
## - his archers stay behind his foot and shoot the nearest group not fighting his own men
##   (archers never close with the enemy: 6.2, 9.1);
## - he splits his riders when two groups can each be broken by a part, and joins them again;
## - the lure: a group held face to face with nobody coming to help steps back into a U, so your
##   men follow into it and are struck on both sides;
## - he guards: faces both ways when riders could reach a group's rear, keeps his archers behind
##   the foot when riders come near, forms its ranks again when its men are drawn into a U, stops following riders feigning
##   flight, and stops chasing a beaten
##   group to strike the next instead.

const Rules = preload("res://scripts/rules/rules.gd")

const THINK := 2.0           # seconds between looks at the field
const ROUND := 90.0          # m: how far round the end of everything the riders swing
const BEHIND := 220.0        # m behind the enemy's rear the riders turn in to charge
const LURE_AFTER := 40.0     # s face to face, with no help coming, before stepping back into a U
const LURE_BACK := 45.0      # m the centre steps back
const GUARD_HORSE := 600.0   # m: riders this near a group's rear make it face both ways
const GUARD_FOOT := 200.0

var battle
var side := 1
var lure := false            # the backstep U: off, its ends strike only his sides (8.1), too few men to matter
var _timer := 0.0
var _last := {}              # unit id -> {kind: last order of that kind sent}
var _plan := {}              # unit id -> {"target": id, "path": [Vector2], "leg": int, "since": float}
var _face_since := {}        # unit id -> battle time it began fighting face to face
var debug := false          # print each order (tests)
var _seen_at := Vector2.ZERO # the middle of his army when last seen
var _lured := {}             # unit id -> when it last stepped back into a U
var _threat_at := {}         # unit id -> when riders last threatened its rear
var _broke := {}             # unit id -> when its riders last broke off a fight

const BREAK_AFTER := 60.0    # s riders stay face to face before breaking off for a better blow
const BREAK_AGAIN := 180.0   # s before the same riders break off again
const BREAK_BACK := 300.0    # m they gallop back
const WINGS_SPARE := 8.0     # m each end must reach past his corner for the U to close on him
var _winged := {}            # unit id -> when it last sent its ends forward
const SLOW_FIGHT := 0.1     # men a minute: a fight slower than this both ways is no fight
const BETTER := 3.0          # riders break off when a rear blow elsewhere kills this many times faster
const PURSUE_FAR := 500.0    # m: riders this near a group falling back ride it down


func update(dt: float) -> void:
	_timer -= dt
	if _timer > 0.0:
		return
	_timer = THINK
	var mine: Array = battle.units_of(side, true)
	var theirs: Array = []
	for e in battle.units_of(1 - side, true):
		if e.seen[side]:
			theirs.append(e)
	if mine.is_empty():
		return
	if theirs.is_empty():
		_search(mine)
		return
	_seen_at = Vector2.ZERO
	for e in theirs:
		_seen_at += e.pos / theirs.size()
	for k in _plan.keys():
		var u = battle.unit_by_id(k)
		if u == null or not u.is_active():
			_plan.erase(k)
	var horse: Array = []
	var foot: Array = []
	var bows: Array = []
	for u in mine:
		if u.is_cav():
			horse.append(u)
		elif u.type == "archers":
			bows.append(u)
		else:
			foot.append(u)
	_guard(mine, theirs)
	_riders(horse, theirs)
	for u in foot:
		_foot(u, theirs)
	for u in bows:
		_bows(u, foot, theirs)


# ---------------------------------------------------------------- the arithmetic

## The danger bar t would have if u (or `men` of its men) struck it on that edge: the game's
## own sums (battle.bar_if_struck). At Rules.BAR_BACK it falls back, at Rules.BAR_FLEE it flees.
func _bar_if(t, u, edge: String, men := -1.0) -> float:
	return battle.bar_if_struck(t, u.type, u.men if men < 0.0 else men, u.ranks, edge)


## How fast u's fights go, from the men's own bodies and the game's rates (8.2): x the enemy men
## it puts out a minute, y its own men it loses a minute.
func _rates(u) -> Vector2:
	var r := Vector2.ZERO
	for x in u.touches:
		var foe = x["foe"]
		r.x += float(x["my_men"]) * battle._kill(foe, battle._edge_for(foe, x["foe_edge"]))
		if foe.state != "routing" and battle._faces(foe, x["foe_edge"]):
			r.y += float(x["foe_men"]) * battle._kill(u, battle._edge_for(u, x["edge"]))
	return r


## The men a minute u would put out with a blow on t's rear, its whole front striking (8.1).
func _rear_rate(u, t) -> float:
	var w: float = u.width()
	var striking: float = float(Rules.files_of(int(u.men), u.ranks)) * minf(w, t.width()) / maxf(w, 0.01)
	return striking * battle._kill(t, battle._edge_for(t, "rear"))


## Is u really in a fight? Engaged groups whose men barely touch (a straggler, a corner) aren't:
## they are free to strike where it counts.
func _in_fight(u) -> bool:
	var r := _rates(u)
	return r.x >= SLOW_FIGHT or r.y >= SLOW_FIGHT


func _held(t) -> bool:
	for e in t.engaged:
		if e.side == side:
			return true
	return false


# ---------------------------------------------------------------- the hammer: riders

func _riders(horse: Array, theirs: Array) -> void:
	var free: Array = []
	for h in horse:
		if h.feign:
			continue   # galloping off, or wheeling about: let them finish
		if not h.engaged.is_empty() and (not h.chasing or not _in_fight(h)):
			_break_off(h, theirs)
			continue   # in a fight: they stay in it, unless they break off (in contact, no route can start)
		_face_since.erase(h.id)
		free.append(h)
	# the pursuit: men running are cut down at the chasing rate (8.2), twice a blow in the rear;
	# riders near a group falling back ride it down (10: move them up to him)
	for h in free.duplicate():
		if h.col or h.chasing:
			continue
		var run = null
		var rd: float = PURSUE_FAR
		for e in battle.units_of(1 - side, false):
			if e.state != "routing" or not e.seen[side] or e.col:
				continue
			var d: float = battle._dist_to_block(h.pos, e)
			if d < rd:
				rd = d
				run = e
		if run != null:
			free.erase(h)
			_plan.erase(h.id)
			_send(h, {"kind": "attack", "target": run, "fast": true})
	if free.is_empty():
		return
	var whole = free[0]
	var total := 0.0
	for h in free:
		total += h.men
		if h.men > whole.men:
			whole = h
	# what a blow in the rear by all the free riders would do to each of his groups
	var wants := []   # [score, target, bar with all of them, bar with half]
	for t in theirs:
		if t.col:
			continue
		var all_b: float = _bar_if(t, whole, "rear", total)
		var half_b: float = _bar_if(t, whole, "rear", total * 0.5)
		var s: float = 0.0
		if all_b < Rules.BAR_BACK:
			s += 600.0   # it would not even fall back: not worth the ride
		elif all_b >= Rules.BAR_FLEE:
			s -= 100.0   # it would flee the field
		if not _held(t):
			s += 200.0   # loose: it can turn, or slip away; held, it can't
		if t.is_cav() and not _held(t):
			s += 600.0
		wants.append([s, t, all_b, half_b])
	wants.sort_custom(func(a, b): return a[0] < b[0])
	# two parts for two groups, when half the riders break each; one body otherwise
	if free.size() == 1 and wants.size() >= 2 and not whole.col and whole.engaged.is_empty():
		if wants[0][3] >= Rules.BAR_BACK and wants[1][3] >= Rules.BAR_BACK and wants[1][0] < 300.0:
			_send(whole, {"kind": "split", "men": int(whole.men * 0.5)})
			return
	if free.size() >= 2 and not wants.is_empty() and free[0].type == free[1].type:
		# parts that are no use apart ride to join
		var alone := false
		for h in free:
			if _bar_if(wants[0][1], h, "rear") >= Rules.BAR_BACK:
				alone = true
		if not alone and wants[0][2] >= Rules.BAR_BACK:
			_send(free[1], {"kind": "join", "with": free[0]})
			free.remove_at(1)
	var taken := {}
	for h in free:
		var best = null
		var best_s := INF
		var best_path: Array = []
		for w in wants:
			var t = w[1]
			if taken.has(t.id):
				continue
			var path := _rear_path(h, t)
			if path.is_empty():
				continue   # no clear way into his back
			var s: float = w[0] + _path_len(h.pos, path) / Rules.pace_speed(h.type, "quick")
			if _bar_if(t, h, "rear") < Rules.BAR_BACK:
				s += 400.0   # this part alone isn't enough
			if _plan.has(h.id) and _plan[h.id]["target"] == t.id:
				s -= 120.0   # keep to the plan: changing it costs a messenger and a ride
			if s < best_s:
				best_s = s
				best = t
				best_path = path
		if best == null:
			continue
		taken[best.id] = true
		_hammer(h, best, best_path)


## Riders held face to face, where men fall slowest (8.2: the front kills a fifteenth as fast as
## the rear), while somewhere a blow in a rear would break a group: they wheel about and gallop
## back as if beaten (6.4), then ride for that rear. Whoever fought them follows, out of his own
## line, or is left with nobody before him.
func _break_off(h, theirs: Array) -> void:
	if h.col:
		return
	var r := _rates(h)
	var loose: bool = r.x < SLOW_FIGHT and r.y < SLOW_FIGHT   # a straggler or a corner: no fight
	if battle.time - float(_broke.get(h.id, -INF)) < (30.0 if loose else BREAK_AGAIN):
		return
	if not loose:
		for x in h.touches:
			if x["edge"] == "rear" and float(x["foe_men"]) >= 3.0:
				return   # struck in the back: turning about won't get it away
		for e in h.engaged:
			if e.bar >= Rules.BAR_BACK * 0.75:
				return   # he is near breaking: finish him
		var since: float = _face_since.get_or_add(h.id, battle.time)
		if battle.time - since < BREAK_AFTER:
			return
	# the best blow elsewhere: a rear that would break, and how fast it kills
	var best := 0.0
	for t in theirs:
		if t in h.engaged or t.col or t.state == "routing":
			continue
		if _bar_if(t, h, "rear") >= Rules.BAR_BACK:
			best = maxf(best, _rear_rate(h, t))
	if best <= 0.0 or (not loose and r.x * BETTER >= best):
		return   # nothing better to ride for
	var back: Vector2 = h.pos - h.facing() * BREAK_BACK
	back = Vector2(clampf(back.x, 80.0, battle.field.SIZE.x - 80.0), clampf(back.y, 80.0, battle.field.SIZE.y - 80.0))
	var spd: float = Rules.manoeuvre_speeds(h.type, "feign").y
	if battle.feign_cut_off_by(h, back, spd) != null:
		return   # no open ground behind them: the same rule as for the player (11 Dec 2026)
	_broke[h.id] = battle.time
	_face_since.erase(h.id)
	_plan.erase(h.id)
	_send(h, {"kind": "feign", "pos": back, "speed": spd})


## Ride round to t's rear and charge it.
func _hammer(h, t, path: Array) -> void:
	var p = _plan.get(h.id)
	var rear: Vector2 = t.pos - t.facing() * t.depth() * 0.5
	var behind: bool = (h.pos - t.pos).dot(t.facing()) < -t.depth() * 0.5
	if behind and h.pos.distance_to(rear) < 450.0 and not h.col:
		_plan[h.id] = {"target": t.id, "since": battle.time}
		_send(h, {"kind": "attack", "target": t, "fast": true})
		return
	if h.col and p != null and p["target"] == t.id:
		return   # on the way
	if p != null and p["target"] == t.id and battle.time - float(p["since"]) < 40.0:
		return   # the order is on its way
	_plan[h.id] = {"target": t.id, "since": battle.time}
	_send(h, {"kind": "route", "path": path, "for": t.id})


## A route round the end of everything to the ground behind t, then straight in at its rear.
## Worked out in t's own frame: x along its line, y towards its front. Every leg keeps clear of
## every other group, his or ours (a column meeting one would stop and fight it there). Empty if
## there is no clear way in (another group stands right behind him).
func _rear_path(h, t) -> Array:
	var f: Vector2 = t.facing()
	var a := Vector2(-f.y, f.x)
	var world := func(l: Vector2) -> Vector2:
		var w: Vector2 = t.pos + a * l.x + f * l.y
		return Vector2(clampf(w.x, 60.0, battle.field.SIZE.x - 60.0), clampf(w.y, 60.0, battle.field.SIZE.y - 60.0))
	var d0: Vector2 = h.pos - t.pos
	var hl := Vector2(d0.dot(a), d0.dot(f))
	var end_y: float = -t.depth() * 0.5 - 30.0
	var in_from: Vector2 = world.call(Vector2(0.0, end_y - BEHIND))
	var end: Vector2 = world.call(Vector2(0.0, end_y))
	if not _clear_leg(in_from, end, h, t):
		return []   # someone stands behind him: no charge into his back from here
	if hl.y < end_y - 50.0 and _clear_leg(h.pos, in_from, h, t):
		return [in_from, end]   # already behind him
	var best: Array = []
	var best_l := INF
	for s in [-1.0, 1.0]:
		# out to the side, beyond the end of everything in the way, then behind, then in
		var fx: float = s * (t.width() * 0.5 + ROUND)
		for i in 14:
			var lane: float = end_y - BEHIND - 80.0 * float(i % 4)
			var p1: Vector2 = world.call(Vector2(fx, hl.y))
			var p2: Vector2 = world.call(Vector2(fx, lane))
			var p3: Vector2 = world.call(Vector2(0.0, lane))
			if _clear_leg(h.pos, p1, h, t) and _clear_leg(p1, p2, h, t) and _clear_leg(p2, p3, h, t) and _clear_leg(p3, in_from, h, t):
				var path: Array = [p1, p2, p3, in_from, end]
				var l := _path_len(h.pos, path)
				if l < best_l:
					best_l = l
					best = path
				break
			if i % 4 == 3:
				fx += s * 200.0
	return best


## Does the straight ride from p to q keep clear of every group but h and t?
func _clear_leg(p: Vector2, q: Vector2, h, t) -> bool:
	var lim: float = 30.0 + h.w * 0.1   # (h.w: its width this step)
	for e in battle.units:
		if e == h or e == t or e.state == "gone":
			continue
		var c: Vector2 = Geometry2D.get_closest_point_to_segment(e.pos, p, q)
		if c.distance_to(e.pos) - 0.5 * (e.w + e.d) >= lim:
			continue   # (further than its corners: clear of it)
		if battle._dist_to_block(c, e) < lim:
			return false
	return true


func _path_len(from: Vector2, path: Array) -> float:
	var l := 0.0
	var p := from
	for q in path:
		l += p.distance_to(q)
		p = q
	return l


# ---------------------------------------------------------------- the foot: pin, roll, lure

func _foot(u, theirs: Array) -> void:
	if u.chasing:
		var ct = u.attack_target
		if ct != null and ct.feign:
			_send(u, {"kind": "halt"})   # a feigned retreat: don't follow him into his U
			return
	if u.loose:
		# out of its ranks (3.4b): drawn into a U, or with nobody left before it, it forms again
		var drawn: bool = u.engaged.is_empty()
		for e in u.engaged:
			if e.bend > 0.0 or e.feign:
				drawn = true
		if drawn:
			_send(u, {"kind": "halt"})
			return
	if u.feign or u.bend > 0.0 or u.withdrawing:
		return   # in the middle of a U, or pulling out: let it finish
	var fighting := false
	for e in u.engaged:
		if e.state != "routing":
			fighting = true
	if fighting and not u.withdrawing and not _in_fight(u) and not u.loose:
		# touching only by a corner or a straggler: nobody falls here. Step back out of it
		# (moves on towards him are no use while in contact), and strike where it counts.
		if battle.time - float(_broke.get(u.id, -INF)) >= BREAK_AGAIN:
			_broke[u.id] = battle.time
			_send(u, {"kind": "move", "pos": u.pos - u.facing() * 25.0, "angle": u.angle, "fast": true})
		return
	if fighting and not u.withdrawing:
		_face_since.get_or_add(u.id, battle.time)
		_wings(u)
		_lure(u)
		return
	_face_since.erase(u.id)
	# a held enemy group whose rear it can reach, and whose bar a blow there sends past the mark:
	# walk round and strike it in the back (a side is only as long as he is deep: too few men
	# there to matter, 8.1)
	var best = null
	var best_l := 1200.0
	var best_path: Array = []
	for t in theirs:
		if not _held(t) or t.is_cav() or (t in u.engaged) or _taken(t, u):
			continue
		if _bar_if(t, u, "rear") < Rules.BAR_BACK:
			continue
		var path := _rear_path(u, t)
		if path.is_empty():
			continue
		var l := _path_len(u.pos, path)
		if _plan.has(u.id) and _plan[u.id]["target"] == t.id:
			l -= 200.0
		if l < best_l:
			best_l = l
			best = t
			best_path = path
	if best != null:
		_walk(u, best, best_path)
		return
	_plan.erase(u.id)
	_advance(u, theirs)


## Is another of our groups already on its way to strike t?
func _taken(t, u) -> bool:
	for k in _plan:
		if k != u.id and _plan[k]["target"] == t.id:
			return true
	return false


## Is another of our groups already on its way to the ground at p?
func _spoken_for(p: Vector2, u) -> bool:
	for k in _plan:
		if k != u.id and _plan[k].has("at") and (_plan[k]["at"] as Vector2).distance_to(p) < 40.0:
			return true
	return false


## Is the ground at p taken by another group (other than u and its target)?
func _blocked(p: Vector2, u, t) -> bool:
	for e in battle.units:
		if e == u or e == t or e.state == "gone":
			continue
		if battle._dist_to_block(p, e) < u.depth() * 0.5 + 5.0:
			return true
	return not battle.field.in_bounds(p)


## The line advances as one: each group straight ahead in its own lane, into whatever stands in
## it; with nobody there it goes on level with his foot.
func _advance(u, theirs: Array) -> void:
	var in_lane := INF
	var line := INF
	var target = null
	for e in theirs:
		var l: Vector2 = (e.pos - u.pos).rotated(-u.angle)
		if l.x <= 0.0:
			continue
		var gap: float = l.x - (u.depth() + e.depth()) * 0.5
		if not e.is_cav() and e.type != "archers":
			line = minf(line, gap)
		if absf(l.y) < (u.width() + e.width()) * 0.5 - battle.MIN_CONTACT and gap < in_lane:
			in_lane = gap
			target = e
	if in_lane == INF:
		# nobody in its lane: strike the group it can hurt fastest
		if _strike_best(u, theirs):
			return
	if in_lane == INF and line == INF:
		# nobody ahead: turn on the nearest of them
		var n = _nearest(u, theirs)
		if n != null:
			_send(u, {"kind": "attack", "target": n, "fast": true})
		return
	var go: float = in_lane if in_lane < INF else line
	var dist := minf(go + 10.0, 800.0)
	if dist < 2.0:
		return
	_send(u, {"kind": "move", "pos": u.pos + u.facing() * dist, "angle": u.angle, "fast": true})


## The infantry U (6.4c): fighting one group front to front with a front wider than his, the
## ends march forward past his corners and close on his sides and rear (6.4b), where men fall
## five and fifteen times as fast as on the front (8.2). Once per fight.
func _wings(u) -> void:
	if u.feign or u.bend > 0.0 or u.type == "archers" or u.both or u.shield:
		return
	if battle.time - float(_winged.get(u.id, -INF)) < 300.0:
		return
	var foe = null
	for x in u.touches:
		if x["foe"].state == "routing":
			continue
		if x["edge"] != "front" or x["foe_edge"] != "front":
			return   # struck elsewhere, or already on his side: no time for it
		if foe != null and x["foe"] != foe:
			return   # two groups before it: the ends would only meet the next one
		foe = x["foe"]
	if foe == null or foe.is_cav():
		return
	var spare: float = (u.width() - foe.width()) * 0.5
	if spare < WINGS_SPARE:
		return   # its ends would not reach past his corners
	_winged[u.id] = battle.time
	_send(u, {"kind": "wings", "pos": u.pos + u.facing() * (foe.depth() + 10.0)})


## A group with nobody before it goes for the enemy group it would put men out of fastest: the
## edge it would come at from where it stands (8.2: side five times, rear fifteen times the
## front), how many of its men would reach that edge (8.1), and how far it has to go. A group
## held by our men can't turn to meet it, so it goes first. False when nothing is worth it.
func _strike_best(u, theirs: Array) -> bool:
	var best = null
	var best_s := 0.0
	for t in theirs:
		if t.is_cav() and not _held(t):
			continue   # loose riders: foot can't catch them
		if t.state == "routing" or t.col or _taken(t, u):
			continue
		var d: Vector2 = (u.pos - t.pos)
		var fwd: float = d.dot(t.facing())
		var lat: float = absf(d.dot(t.facing().orthogonal()))
		var edge := "side"
		if lat < t.width() * 0.5:
			edge = "front" if fwd > 0.0 else "rear"
		if edge == "front" and not _held(t):
			continue   # face to face with a free group: the line's own business
		var len_e: float = t.depth() if edge == "side" else t.width()
		var w: float = u.width()
		var striking: float = float(Rules.files_of(int(u.men), u.ranks)) * minf(w, len_e) / maxf(w, 0.01)
		var rate: float = striking * battle._kill(t, battle._edge_for(t, edge))
		if not _held(t):
			rate *= 0.5   # free, he may turn to face it
		var dist: float = battle._dist_to_block(u.pos, t)
		var s: float = rate / (1.0 + dist / 300.0)
		if s > best_s:
			best_s = s
			best = t
	if best == null:
		return false
	_plan[u.id] = {"target": best.id, "since": battle.time}
	_send(u, {"kind": "attack", "target": best, "fast": true})
	return true


## Held face to face for a while with no blow coming on his side or rear: step back into a U,
## so he follows into it and is struck on both sides with no pause (6.4b).
func _lure(u) -> void:
	if not lure or u.feign or u.bend > 0.0 or u.type == "archers":
		return
	if battle.time - float(_face_since.get(u.id, battle.time)) < LURE_AFTER:
		return
	if battle.time - float(_lured.get(u.id, -INF)) < 300.0 or u.chasing:
		return   # once is enough for a while
	for k in _lured:
		if battle.time - float(_lured[k]) < 120.0:
			return   # one group at a time: the line must still hold
	for x in u.touches:
		if x["edge"] != "front" or x["foe_edge"] != "front":
			return   # struck elsewhere, or striking his side: stand
	for e in u.engaged:
		if e.both or e.is_cav() or e.state == "routing":
			return
		for k in _plan:
			if _plan[k]["target"] == e.id:
				return   # help is on its way to him: keep him held where he stands
	_send(u, {"kind": "backstep", "pos": u.pos - u.facing() * LURE_BACK, "speed": Rules.manoeuvre_speeds(u.type, "backstep").z})
	_lured[u.id] = battle.time


# ---------------------------------------------------------------- archers

func _bows(u, foot: Array, theirs: Array) -> void:
	if not u.engaged.is_empty():
		return
	_aim(u, theirs)
	# riders near: back behind the nearest foot
	var guard = _nearest(u, foot)
	for e in theirs:
		if e.is_cav() and not _held(e) and e.pos.distance_to(u.pos) < 450.0:
			if guard != null:
				var back: Vector2 = guard.pos - guard.facing() * (guard.depth() * 0.5 + 120.0)
				_plan.erase(u.id)
				_send(u, {"kind": "move", "pos": back, "angle": guard.angle, "fast": true})
			return
	_plan.erase(u.id)
	if guard == null:
		return
	# else just behind the foot, shooting what comes within reach
	var fwd: Vector2 = guard.facing()
	var want: Vector2 = guard.pos - fwd * (guard.depth() * 0.5 + 40.0 + u.depth() * 0.5)
	if u.pos.distance_to(want) > 80.0 and not (u.has_move and u.move_target.distance_to(want) < 80.0):
		_send(u, {"kind": "move", "pos": want, "angle": guard.angle, "fast": true})


## His archers rain arrows on a box (9.2; they shoot by area only, 13 Dec 2026): over the nearest
## enemy group within reach that isn't in a fight with his own men, the box dragged across its
## block and kept to the rules (battle.fit_box), and never where his own men stand. Moved again
## when that group leaves it or a nearer one comes.
func _aim(u, theirs: Array) -> void:
	if u.ammo_lock:
		return   # (emptied: no fire orders till they can shoot, 9.2)
	var best = null
	var best_box := {}
	var bd: float = Rules.ARROW_FAR
	for e in theirs:
		if not e.is_active() or battle._in_melee_with(e, u.side):
			continue
		var d: float = battle._dist_to_block(u.pos, e)
		if d > bd:
			continue
		var box := _box_over(u, e)
		if box.is_empty() or _own_inside(u, box):
			continue
		bd = d
		best = e
		best_box = box
	if best == null:
		return
	if not u.fire_box.is_empty() and battle.men_in_box(best, u.fire_box).x >= 0.5 * best.count():
		return   # (it stands in their box already)
	_send(u, {"kind": "fire_box", "for": best.id, "pos": best_box["pos"], "angle": best_box["angle"], "w": best_box["w"], "d": best_box["d"]})


## A box over e's block, as a player would drag it from corner to corner.
func _box_over(u, e) -> Dictionary:
	var f: Vector2 = u.facing()
	var s := Vector2(-f.y, f.x)
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for c in battle.box_corners({"pos": e.pos, "angle": e.angle, "w": e.width(), "d": e.depth()}):
		var l := Vector2((c - u.pos).dot(s), (c - u.pos).dot(f))
		lo = Vector2(minf(lo.x, l.x), minf(lo.y, l.y))
		hi = Vector2(maxf(hi.x, l.x), maxf(hi.y, l.y))
	return battle.fit_box(u, u.pos + s * lo.x + f * lo.y, u.pos + s * hi.x + f * hi.y)


## Would any of u's own side stand in the box?
func _own_inside(u, box: Dictionary) -> bool:
	for g in battle.units:
		if g.side == u.side and g.state != "gone" and battle.men_in_box(g, box).x > 0.0:
			return true
	return false


## Foot can't ride a route: they walk it point by point, then attack.
func _walk(u, t, path: Array) -> void:
	var p = _plan.get(u.id)
	if p == null or p["target"] != t.id or not p.has("path"):
		p = {"target": t.id, "path": path, "leg": 0, "since": battle.time}
		_plan[u.id] = p
	var pts: Array = p["path"]
	var leg: int = p["leg"]
	while leg < pts.size() - 1 and u.pos.distance_to(pts[leg]) < 25.0:
		leg += 1
	p["leg"] = leg
	if leg >= pts.size() - 1:
		_send(u, {"kind": "attack", "target": t, "fast": true})
		return
	var to: Vector2 = pts[leg]
	var face: float = (pts[leg + 1] - to).angle() if leg + 1 < pts.size() else u.angle
	_send(u, {"kind": "move", "pos": to, "angle": face, "fast": true})


# ---------------------------------------------------------------- guarding

func _guard(mine: Array, theirs: Array) -> void:
	for u in mine:
		if u.is_cav() or u.col:
			continue
		# riders loose within reach, unless well out before the front (then they'd have to ride
		# round, and there is time); foot only once behind the rear
		var threat := false
		for e in theirs:
			if _held(e) and not e.chasing:
				continue
			var l: Vector2 = (e.pos - u.pos).rotated(-u.angle)
			var d: float = battle._dist_to_block(e.pos, u)
			if e.is_cav() and d < GUARD_HORSE and l.x < 150.0:
				threat = true
			elif not e.is_cav() and d < GUARD_FOOT and l.x < -u.depth() * 0.5:
				threat = true
			if threat:
				break
		if threat:
			_threat_at[u.id] = battle.time
		var want: bool = battle.time - float(_threat_at.get(u.id, -INF)) < 30.0
		if want != u.both:
			_send(u, {"kind": "both", "on": want})


# ---------------------------------------------------------------- orders

## Sends an order unless much the same one is already on its way.
func _send(u, order: Dictionary) -> void:
	var kind: String = order["kind"]
	# already doing it: nothing to send
	match kind:
		"move":
			var to: Vector2 = order["pos"]
			if (u.has_move and u.move_target.distance_to(to) < 10.0) or (not u.has_move and u.pos.distance_to(to) < 5.0 and absf(angle_difference(u.angle, float(order["angle"]))) < 0.1):
				return
		"attack":
			if u.attack_target == order["target"]:
				return
	var mem: Dictionary = _last.get_or_add(u.id, {})
	var last = mem.get(kind)
	var since: float = battle.time - float(last["sent"]) if last != null else INF
	if last != null:
		match kind:
			"attack":
				if last["target"] == order["target"] and since < 60.0:
					return
			"fire_box":
				if last.get("for", -1) == order.get("for", -2) and since < 30.0:
					return
			"move":
				if (last["pos"] as Vector2).distance_to(order["pos"]) < 40.0 \
						and absf(angle_difference(float(last["angle"]), float(order["angle"]))) < 0.2 and since < 60.0:
					return
			"route":
				if last.get("for", -1) == order.get("for", -2) and since < 60.0:
					return
			"both", "shield":
				if last["on"] == order["on"] and since < 30.0:
					return
			_:
				if since < 15.0:
					return
	var mem_o := order.duplicate()
	mem_o["sent"] = battle.time
	mem[kind] = mem_o
	var o := order.duplicate()
	if debug:
		print("%5.0f s  %s <- %s" % [battle.time, u.name, str(order).replace("\"", "")])
	o.erase("for")
	o["unit"] = u.id
	if o.has("target"):
		o["target"] = o["target"].id
	if o.has("with"):
		o["with"] = o["with"].id
	battle.command(o)


func _nearest(u, list: Array):
	var best = null
	var bd := INF
	for e in list:
		var d: float = u.pos.distance_to(e.pos)
		if d < bd:
			bd = d
			best = e
	return best


## Nobody of his in sight (a hill or a wood between): the foot go on towards where he was last
## seen, or straight ahead; the riders and archers keep behind the foot.
func _search(mine: Array) -> void:
	var foot: Array = []
	for u in mine:
		if not u.is_cav() and u.type != "archers":
			foot.append(u)
	var mid := Vector2.ZERO
	for u in foot:
		mid += u.pos / maxf(foot.size(), 1.0)
	for u in mine:
		if not u.engaged.is_empty() or u.col:
			continue
		var ahead: Vector2 = u.facing() if foot.is_empty() else foot[0].facing()
		if _seen_at != Vector2.ZERO and (_seen_at - mid).dot(ahead) < 50.0:
			ahead = (_seen_at - mid).normalized()
		var going: bool = u.has_move and u.pos.distance_to(u.move_target) > 120.0
		if u in foot:
			if not going:
				_send(u, {"kind": "move", "pos": u.pos + ahead * 400.0, "angle": ahead.angle(), "fast": true})
		elif u.is_cav():
			# the riders scout: they ride out ahead of the foot, where a man on a horse sees
			# furthest, and find him
			var at: Vector2 = mid + ahead * 700.0
			if u.pos.distance_to(at) > 120.0 and not (u.has_move and u.move_target.distance_to(at) < 120.0):
				_send(u, {"kind": "move", "pos": at, "angle": ahead.angle(), "fast": true})
		elif not foot.is_empty():
			var g = _nearest(u, foot)
			var at: Vector2 = g.pos - g.facing() * (g.depth() * 0.5 + 60.0 + u.depth() * 0.5)
			if u.pos.distance_to(at) > 100.0 and not going:
				_send(u, {"kind": "move", "pos": at, "angle": g.angle, "fast": true})
