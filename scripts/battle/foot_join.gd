extends RefCounted
## Joining infantry or archers (Game Design 6.6c, your words 13 Dec 2026): groups of the same kind
## whose ranks touch (a gap of 2 m at most), or touch one already chosen, become one group: one
## grid, one general, one name: the group you opened Join on. The rules here; the picking, the
## order and the merge in battle.gd; the men's bodies in bodies.gd.

const TOUCH := 2.0   # m: the most a gap between two groups' outer ranks can be ("<= 2.0 m gap")


## Why u can't join now, in a few words; "" if it can.
## ("Grey it out if the group is currently in melee contact, Falling Back (20%), Fleeing (40%), or
## waiting on a pending Split/Join messenger.")
static func why_not(b, u) -> String:
	if u == null or u.state == "gone":
		return "gone"
	if u.is_cav():
		return "riders join by riding up"
	if u.state == "routing":
		return "fleeing" if u.fleeing else "falling back"
	if not u.touches.is_empty() or u.state == "fighting":
		return "fighting"
	if b.order_on_way(u, "split") != null or b.order_on_way(u, "join_foot") != null:
		return "an order to split or join is on its way"
	# (a grid that isn't a plain block can't be laid beside another)
	if u.withdrawing:
		return "pulling back out of a fight"
	if u.loose:
		return "out of their ranks"
	if u.bend > 0.0 or u.feign:
		return "standing in a U"
	if u.both:
		return "facing both ways"
	if u.reform_from > 0 and u.reform_t < 1.0:
		return "re-forming"
	return ""


## The four corners of u's block on the ground.
static func corners(u) -> PackedVector2Array:
	var f := Vector2.from_angle(u.angle)
	var s := Vector2(-f.y, f.x)
	var hw: float = u.width() * 0.5
	var hd: float = u.depth() * 0.5
	return PackedVector2Array([u.pos + f * hd - s * hw, u.pos + f * hd + s * hw, u.pos - f * hd + s * hw, u.pos - f * hd - s * hw])


## The gap between two groups' outer ranks (0 if their blocks meet or overlap).
static func gap(a, c) -> float:
	var pa := corners(a)
	var pc := corners(c)
	if not Geometry2D.intersect_polygons(pa, pc).is_empty():
		return 0.0
	var best := INF
	for i in 4:
		for j in 4:
			var pts := Geometry2D.get_closest_points_between_segments(pa[i], pa[(i + 1) % 4], pc[j], pc[(j + 1) % 4])
			best = minf(best, (pts[0] as Vector2).distance_to(pts[1]))
	return best


## Could group x be added to u's join? Same side and kind, its own commander's, and free to join.
static func can_add(b, u, x) -> bool:
	return x != u and x.is_active() and x.side == u.side and x.type == u.type and b.commander(x) == b.commander(u) and why_not(b, x) == ""


## The groups that can be chosen now: those touching u or one already chosen ("Chained Touching
## Rule"), not yet chosen.
static func choosable(b, u, chosen: Array) -> Array:
	var chain: Array = [u] + chosen
	var out := []
	for x in b.units:
		if chosen.has(x) or not can_add(b, u, x):
			continue
		for c in chain:
			if gap(c, x) <= TOUCH:
				out.append(x)
				break
	return out


## Are all of `chosen` still joined to u through groups touching one another? (Each one in turn
## must touch u or one already reached.)
static func still_chained(u, chosen: Array) -> bool:
	var reached: Array = [u]
	var left: Array = chosen.duplicate()
	var grew := true
	while grew and not left.is_empty():
		grew = false
		for x in left.duplicate():
			for c in reached:
				if gap(c, x) <= TOUCH:
					reached.append(x)
					left.erase(x)
					grew = true
					break
	return left.is_empty()
