extends RefCounted
## Riders on the move (Game Design 4.5, 6.5, 6.6). Riders each face the way they ride; on a
## route they ride as a column, each rank following the one before along the ground the head
## rode over, and at the end they form line again facing the way they rode. Splitting and
## joining are men riding to their new places. The block never spins.
## The battle (the rules) and the men's pieces (men_view.gd) both lay the men out from here.

const Rules = preload("res://scripts/rules/rules.gd")

## A column on a route rides this many abreast (estimate: the Strategikon marches the horse in
## column but gives no width; ten riders take 9 m, a track's width).
const COL_FILES := 10
## Only the head of a column meets an enemy: the first ranks count as its block (estimate).
const HEAD_ROWS := 6
## A route must begin within this of the mobile unit (decided, N2).
const ROUTE_START := 50.0
## The smallest part a split may leave (estimate, Game Design 6.6).
const MIN_SPLIT := 50
## Riders going to their new places in a new shape ride at a canter (as the messengers: 6 m/s).
const FORM_SPEED := 6.0
## Two parts join once the one riding to the other is this close beside it (m).
const JOIN_GAP := 3.0


## Points `spacing` apart back along the trail from its newest end, the first `first` back:
## each as two entries, the place and the way the riders there are going. Beyond the trail's
## start the line runs straight on back.
static func samples(trail: PackedVector2Array, first: float, spacing: float, count: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	if trail.is_empty():
		return out
	var i := trail.size() - 1
	var acc := 0.0   # how far back trail[i] is from the head
	var want := first
	var d0 := Vector2.RIGHT
	if trail.size() > 1:
		d0 = (trail[1] - trail[0]).normalized()
	var k := 0
	while k < count:
		if i <= 0:
			out.append(trail[0] - d0 * (want - acc))
			out.append(d0)
			k += 1
			want += spacing
			continue
		var seg: Vector2 = trail[i] - trail[i - 1]
		var l := seg.length()
		if l < 0.0001:
			i -= 1
			continue
		if acc + l >= want:
			out.append(trail[i].lerp(trail[i - 1], (want - acc) / l))
			out.append(seg / l)
			k += 1
			want += spacing
		else:
			acc += l
			i -= 1
	return out


## Every man's place (and the way he faces, as an angle) in a column along u's trail,
## the head first: each as Vector3(x, y, facing). Riders on the move don't keep a drill
## grid (your picture of Khalid's horse, 6 Dec 2026): each rides a little off his place and
## pace, the stream swells and narrows along its length and sways gently as it goes. `t` (the
## battle's time) moves the sway; `seed` keeps each group's riders their own.
static func column_men(type: String, n: int, trail: PackedVector2Array, t := 0.0, seed := 0.0) -> PackedVector3Array:
	return column_flat(type, n, trail, t, seed).to_byte_array().to_vector3_array()


## The same, flat: [x, y, facing] per man (worked out in the crowd module, for speed).
static var _calc: RefCounted = null
static func column_flat(type: String, n: int, trail: PackedVector2Array, t := 0.0, seed := 0.0) -> PackedFloat32Array:
	if _calc == null:
		_calc = ClassDB.instantiate("Crowd")
	var k: Dictionary = Rules.KINDS[type]
	return _calc.column(n, trail.to_byte_array().to_float32_array(), float(k["frontage"]), float(k["rank_depth"]), t, seed)


## (The same in GDScript: the tests check the module against it.)
static func column_men_gd(type: String, n: int, trail: PackedVector2Array, t := 0.0, seed := 0.0) -> PackedVector3Array:
	var k: Dictionary = Rules.KINDS[type]
	var fr := float(k["frontage"])
	var rd := float(k["rank_depth"])
	var files := mini(COL_FILES, n)
	var rows := ceili(float(n) / files)
	var s := samples(trail, rd * 0.5, rd, rows)
	var out := PackedVector3Array()
	out.resize(n)
	for i in n:
		var r := i / files
		var f := i % files
		var dir: Vector2 = s[r * 2 + 1]
		var side := Vector2(-dir.y, dir.x)
		# the stream swells and narrows along its length (about 6 to 12 m across)
		var swell := 1.0 + 0.5 * sin(r * 0.17 + seed) + 0.25 * sin(r * 0.53 + seed * 2.3)
		swell = maxf(swell, 0.55) * (1.25 if r < 4 else 1.0)   # the head bunches wider
		var lat := ((f + 0.5) * fr - files * fr * 0.5) * swell * 1.3
		# each rider a little off his place, across and along; a few straggle out to the sides
		var h1 := fposmod(i * 0.7548777 + seed, 1.0) - 0.5
		var h2 := fposmod(i * 0.5698403 + seed * 0.37, 1.0) - 0.5
		var h3 := fposmod(i * 0.4142136 + seed * 0.71, 1.0)
		# the stream snakes slowly as it goes, the bends running back along it
		lat += h1 * fr * 2.0 + sin(r * 0.06 - t * 0.35 + seed) * 4.0 + sin(r * 0.15 - t * 0.6 + seed * 1.7) * 1.5
		if h3 > 0.93:
			lat += signf(lat) * fr * (1.0 + (h3 - 0.93) * 40.0)
		var along := h2 * rd * 1.3
		# and no rider keeps his place: each drifts up and back and from side to side as he rides
		var ph := i * 2.3999632 + seed
		lat += sin(t * (0.25 + 0.2 * (h1 + 0.5)) + ph) * fr * 0.9
		along += sin(t * (0.2 + 0.2 * (h2 + 0.5)) + ph * 1.3) * rd * 1.2
		var p: Vector2 = s[r * 2] + side * lat - dir * along
		out[i] = Vector3(p.x, p.y, dir.angle() + h1 * 0.25)
	return out


## Every man's place and facing in a block standing in line (the rules' slots).
static func line_men(type: String, n: int, ranks: int, pos: Vector2, angle: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(n)
	var rot := angle + PI / 2.0
	var slots := Rules.slots_of(type, n, ranks)
	for i in n:
		var p: Vector2 = pos + slots[i].rotated(rot)
		out[i] = Vector3(p.x, p.y, angle)
	return out


## Where every man of u stands now (ignoring a change of shape still under way).
static func men_of(u, t := 0.0) -> PackedVector3Array:
	if u.col:
		return column_men(u.type, u.count(), u.trail, t, u.id * 1.618)
	return line_men(u.type, u.count(), u.shape(), u.pos, u.angle)


## Which man of the old shape becomes each man of the new, so they ride the short way and
## don't cross: for each new place, the index of the old one.
##  "lead": into a column going along `axis`: the men furthest that way lead, from the middle out.
##  "fan": a column forming line facing `axis`: the head fills the front rank from the middle,
##         the rest the outer files and the ranks behind.
##  "side": a block split or joined across its front (`axis` along the front): each keeps his
##         order across it.
static func match_men(from: PackedVector3Array, to: PackedVector3Array, mode: String, axis: Vector2, centre: Vector2) -> PackedInt32Array:
	var n := mini(from.size(), to.size())
	var side := Vector2(-axis.y, axis.x)
	var key_of := func(p: Vector3, m: String) -> float:
		var v := Vector2(p.x, p.y) - centre
		match m:
			"lead":
				return -roundf(v.dot(axis) * 0.5) * 100000.0 + absf(v.dot(side))
			"fan":
				return -roundf(v.dot(axis) * 0.5) * 100000.0 + absf(v.dot(side))
			_:
				return v.dot(axis) * 1000.0 + v.dot(side)
	# (each key worked out once, then sorted by the engine: [key, index], ties by index)
	var by_key := func(pts: PackedVector3Array, m: String) -> Array:
		var ks: Array = []
		ks.resize(pts.size())
		for i in pts.size():
			ks[i] = [key_of.call(pts[i], m), i]
		ks.sort()
		var out: Array = []
		out.resize(ks.size())
		for i in ks.size():
			out[i] = ks[i][1]
		return out
	var fi: Array = range(from.size())
	var ti: Array = range(to.size())
	if mode == "lead":
		fi = by_key.call(from, "lead")
	elif mode == "fan":
		ti = by_key.call(to, "fan")
	else:
		fi = by_key.call(from, "side")
		ti = by_key.call(to, "side")
	var out := PackedInt32Array()
	out.resize(to.size())
	for k in to.size():
		out[ti[k]] = fi[mini(k, n - 1)] if n > 0 else 0
	return out


## The length of a path.
static func path_len(path: Array) -> float:
	var l := 0.0
	for i in range(1, path.size()):
		l += (path[i] - path[i - 1]).length()
	return l


## Re-forming foot (4.1): where each man of the new shape started, in the group's own frame.
## The men keep their order across the front, so each walks the short way: outer files close
## in behind, or rear ranks fan out. Shared by the rules and the men's pieces.
static func reform_starts(type: String, n: int, from_ranks: int, to_ranks: int) -> PackedVector2Array:
	var olds := PackedVector2Array()
	var news := PackedVector2Array()
	olds = Rules.slots_of(type, n, from_ranks)
	news = Rules.slots_of(type, n, to_ranks)
	var by_x := func(pts: PackedVector2Array) -> Array:
		var idx := range(pts.size())
		idx.sort_custom(func(a: int, b: int) -> bool:
			return pts[a].x < pts[b].x - 0.01 or (absf(pts[a].x - pts[b].x) <= 0.01 and pts[a].y < pts[b].y))
		return idx
	var oi: Array = by_x.call(olds)
	var ni: Array = by_x.call(news)
	var start := PackedVector2Array()
	start.resize(n)
	for k in n:
		start[ni[k]] = olds[oi[k]]
	return start


## Which edges of a block in line the man in slot i stands on (front rank, rear rank, the end
## man of each rank on the sides).
static func edges_of(i: int, n: int, files: int) -> Array:
	var out := []
	var r := i / files
	var f := i % files
	if r == 0:
		out.append("front")
	if r == (n - 1) / files:
		out.append("rear")
	if f == 0 or f == files - 1 or i == n - 1:
		out.append("side")
	return out
