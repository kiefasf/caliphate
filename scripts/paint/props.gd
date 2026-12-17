extends RefCounted
## The painted things that stand on the land (style test, 18 Dec 2026): trees, shrubs and rocks, built in code
## from a seed, a few hundred triangles each, at real sizes. Painted, not scanned: the free scans we have
## are photographic and far too heavy (1.6 million triangles for one tree).
##
## Each vertex carries a colour that tells the painted shader what it is: r = 0 bark, 0.5 rock, 1 leaves;
## g = how much it sways in the wind (0 at the ground, 1 at the tips); b = a random tone for the part.

const BARK := 0.0
const ROCK := 0.5
const LEAF := 1.0

## Building the far version of a tree: the same seed gives the same shape, with a third of the leaf clumps
## made larger to cover the same crown, and plainer wood; drawn beyond a few hundred metres.
static var far := false
## Building the middle version (70–350 m off): every leaf clump the same, the bark with fewer sides, which at
## that distance cannot be told apart on the screen.
static var mid := false
static var clump_n := 0


static func _blob(st: SurfaceTool, centre: Vector3, radius: Vector3, kind: float, sway: float, tone: float, rng: RandomNumberGenerator, rough: float, subdiv: int) -> void:
	# a lumpy ball: an icosahedron, split, pushed in and out a little
	var t := (1.0 + sqrt(5.0)) / 2.0
	var v: Array[Vector3] = [Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0), Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t), Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
	var f: Array = [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]]
	for i in v.size():
		v[i] = v[i].normalized()
	for s in subdiv:
		var nf: Array = []
		var mid := {}
		for tri in f:
			var m: Array[int] = []
			for e in 3:
				var a: int = tri[e]
				var b: int = tri[(e + 1) % 3]
				var key := Vector2i(mini(a, b), maxi(a, b))
				if not mid.has(key):
					mid[key] = v.size()
					v.append(((v[a] + v[b]) * 0.5).normalized())
				m.append(mid[key])
			nf.append([tri[0], m[0], m[2]])
			nf.append([tri[1], m[1], m[0]])
			nf.append([tri[2], m[2], m[1]])
			nf.append([m[0], m[1], m[2]])
		f = nf
	var push: Array[float] = []
	for i in v.size():
		push.append(1.0 + rng.randf_range(-rough, rough))
	for tri in f:
		for k in 3:
			var d: Vector3 = v[tri[k]]
			var p := centre + d * radius * push[tri[k]]
			st.set_color(Color(kind, sway * clampf((p.y - centre.y + radius.y) / (radius.y * 2.0), 0.0, 1.0), tone))
			st.set_normal(d)
			st.set_uv(Vector2.ZERO)
			st.set_uv2(Vector2.ZERO)
			st.add_vertex(p)


static func _limb(st: SurfaceTool, path: PackedVector3Array, r0: float, r1: float, tone: float, sway0: float, sway1: float) -> void:
	# a tapering bough along a path: rings of 7 sides; UV carries the bark's pattern (round, along in metres)
	# far off, boughs and roots are hidden in the crown or too thin to see: only the trunk is drawn
	if far:
		return
	var sides := 4 if mid else 7
	var along := 0.0
	for i in path.size() - 1:
		var a := path[i]
		var b := path[i + 1]
		var seg := a.distance_to(b)
		var fa := float(i) / float(path.size() - 1)
		var fb := float(i + 1) / float(path.size() - 1)
		var ra := lerpf(r0, r1, fa)
		var rb := lerpf(r0, r1, fb)
		var axis := (b - a).normalized()
		var side := axis.cross(Vector3.FORWARD if absf(axis.z) < 0.9 else Vector3.RIGHT).normalized()
		var up := side.cross(axis)
		for k in sides:
			var t0 := TAU * k / sides
			var t1 := TAU * (k + 1) / sides
			var n0 := side * cos(t0) + up * sin(t0)
			var n1 := side * cos(t1) + up * sin(t1)
			var u0 := float(k) / sides
			var u1 := float(k + 1) / sides
			var quad := [[a + n0 * ra, n0, fa, Vector2(u0, along)], [b + n0 * rb, n0, fb, Vector2(u0, along + seg)], [b + n1 * rb, n1, fb, Vector2(u1, along + seg)], [a + n0 * ra, n0, fa, Vector2(u0, along)], [b + n1 * rb, n1, fb, Vector2(u1, along + seg)], [a + n1 * ra, n1, fa, Vector2(u1, along)]]
			for q in quad:
				st.set_color(Color(BARK, lerpf(sway0, sway1, q[2]), tone))
				st.set_normal(q[1])
				st.set_uv(q[3])
				st.set_uv2(Vector2(ra * TAU, 0.0))
				st.add_vertex(q[0])
		along += seg


## A great trunk: rings of 14 sides along a path, swelling at the foot into buttresses (lobes) that run out
## into the roots, the lobes twisting a little as the trunk climbs, so no two trunks share a pattern.
## Returns the angles of the buttresses, so roots can grow from them.
static func _trunk(st: SurfaceTool, path: PackedVector3Array, r_base: float, r_top: float, flare: float, lobes: int, lobe_amt: float, twist: float, tone: float, rng: RandomNumberGenerator) -> Array[float]:
	var sides := 8 if far else (12 if mid else 32)
	var rings := 6 if far else (9 if mid else 18)
	var ph := rng.randf() * TAU
	var lobe_size: Array[float] = []
	for l in lobes:
		lobe_size.append(rng.randf_range(0.5, 1.3))
	var length := 0.0
	for i in path.size() - 1:
		length += path[i].distance_to(path[i + 1])
	var pts: Array[Vector3] = []
	var axes: Array[Vector3] = []
	var tees: Array[float] = []
	for j in rings + 1:
		var t := float(j) / rings
		var f := t * (path.size() - 1)
		var i := mini(int(f), path.size() - 2)
		pts.append(path[i].lerp(path[i + 1], f - i))
		axes.append((path[i + 1] - path[i]).normalized())
		tees.append(t)
	var ring_pts: Array = []
	var ring_nrm: Array = []
	var ring_crease: Array = []
	for j in rings + 1:
		var t: float = tees[j]
		var h := t * length
		var axis: Vector3 = axes[j]
		var side := axis.cross(Vector3.FORWARD if absf(axis.z) < 0.9 else Vector3.RIGHT).normalized()
		var up := side.cross(axis)
		var r := lerpf(r_base, r_top, pow(t, 0.7)) * (1.0 + flare * exp(-h / (r_base * 1.6)))
		var lobe_here := lobe_amt * (0.45 + 0.55 * exp(-h / (r_base * 2.5))) * (1.0 - smoothstep(0.7, 1.0, t))
		var pr: Array[Vector3] = []
		var pn: Array[Vector3] = []
		var pc: Array[float] = []
		for k in sides:
			var th := TAU * k / sides
			var a := th * lobes + ph + twist * h
			var li := int(posmod(floor((th + (ph + twist * h) / lobes) / TAU * lobes), lobes))
			var bump := pow(maxf(0.0, sin(a)), 1.5) * lobe_size[li]
			var rr := r * (1.0 + lobe_here * bump + 0.04 * sin(th * 5.0 + h * 1.3))
			var n := side * cos(th) + up * sin(th)
			pr.append(pts[j] + n * rr)
			pn.append(n)
			pc.append(1.0 - bump / 1.3)
		ring_pts.append(pr)
		ring_nrm.append(pn)
		ring_crease.append(pc)
	for j in rings:
		var v0 := tees[j] * length
		var v1 := tees[j + 1] * length
		var circ := r_base * TAU
		for k in sides:
			var k1 := (k + 1) % sides
			var u0 := float(k) / sides
			var u1 := float(k + 1) / sides
			var quad := [[j, k, u0, v0], [j + 1, k, u0, v1], [j + 1, k1, u1, v1], [j, k, u0, v0], [j + 1, k1, u1, v1], [j, k1, u1, v0]]
			for q in quad:
				st.set_color(Color(BARK, tees[q[0]] * 0.08, tone))
				st.set_normal(ring_nrm[q[0]][q[1]])
				st.set_uv(Vector2(q[2], q[3]))
				st.set_uv2(Vector2(circ, ring_crease[q[0]][q[1]] * lobe_amt))
				st.add_vertex(ring_pts[q[0]][q[1]])
	var angles: Array[float] = []
	for l in lobes:
		angles.append(TAU * (l + 0.25) / lobes - ph / lobes)
	return angles


## Roots: from each buttress a root runs out over the ground, sinking as it goes, now and then forking.
static func _roots(st: SurfaceTool, foot: Vector3, angles: Array[float], r_base: float, tone: float, rng: RandomNumberGenerator) -> void:
	for a in angles:
		var dir := Vector3(cos(a), 0, sin(a))
		var reach := r_base * rng.randf_range(2.5, 5.0)
		var bend := Vector3(-dir.z, 0, dir.x) * rng.randf_range(-0.4, 0.4)
		var p0 := foot + dir * r_base * 0.6 + Vector3(0, r_base * 0.9 + 0.3, 0)
		var p1 := foot + (dir + bend * 0.5) * reach * 0.45 + Vector3(0, r_base * 0.3 + 0.35, 0)
		var p2 := foot + (dir + bend) * reach + Vector3(0, 0.1, 0)
		_limb(st, PackedVector3Array([p0, p1, p2]), r_base * rng.randf_range(0.4, 0.55), r_base * 0.08, tone, 0.0, 0.0)
		if rng.randf() < 0.5:
			var fork := (dir - bend * 1.5).normalized()
			_limb(st, PackedVector3Array([p1, p1 + fork * reach * 0.4 + Vector3(0, -0.25, 0)]), r_base * 0.2, r_base * 0.04, tone, 0.0, 0.0)


## A painted leaf clump: one brush shape that always turns to face the camera (the shader does that), so from
## any angle it reads as paint on a canvas. Its corners are kept in UV2 (metres across the clump), its middle
## in VERTEX; NORMAL points out from the middle of the whole crown, so the crown is lit as one mass. COLOR:
## r = 1 (a painted clump), g = sway, b = tone, a = how far out in the crown (0 inside, 1 at the edge).
static func _clump(st: SurfaceTool, c: Vector3, size: float, crown: Vector3, crown_r: float, sway: float, rng: RandomNumberGenerator) -> void:
	var cell := rng.randi_range(0, 3)
	var u0 := Vector2((cell % 2) * 0.5, (cell / 2) * 0.5)
	var out := c - crown
	var n := (out / maxf(crown_r, 0.01) + Vector3(0, 0.35, 0)).normalized()
	var edge := clampf(out.length() / maxf(crown_r, 0.01), 0.0, 1.0)
	var flip := 1.0 if rng.randf() < 0.5 else -1.0
	var tone := rng.randf()
	clump_n += 1
	if far:
		if clump_n % 3 != 0:
			return
		# a third of the clumps, each grown to cover what three covered (and a little more), so the crown stays one
		# closed mass seen from above, not scattered flakes
		size *= 1.9
	var corners := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, -1), Vector2(1, 1), Vector2(-1, 1)]
	for k in corners:
		var q: Vector2 = k
		st.set_color(Color(LEAF, sway, tone, edge))
		st.set_normal(n)
		st.set_uv(u0 + Vector2((q.x * flip * 0.5 + 0.5) * 0.5, (0.5 - q.y * 0.5) * 0.5))
		st.set_uv2(q * size)
		st.add_vertex(c)


## A bough and the boughs that grow from it, twisting as they go; their ends are where the leaves gather.
static func _bough(st: SurfaceTool, start: Vector3, dir: Vector3, length: float, radius: float, depth: int, tone: float, sway0: float, rng: RandomNumberGenerator, tips: Array) -> void:
	var path := PackedVector3Array([start])
	var p := start
	var d := dir
	# a slow bend that carries on, so the bough curves and winds rather than kinks
	var bend := Vector3(rng.randf_range(-0.22, 0.22), rng.randf_range(-0.08, 0.14), rng.randf_range(-0.22, 0.22))
	for i in 6:
		bend = (bend + Vector3(rng.randf_range(-0.08, 0.08), rng.randf_range(-0.04, 0.05), rng.randf_range(-0.08, 0.08))) * 0.9
		d = (d + bend).normalized()
		p += d * length / 6.0
		path.append(p)
	var sway1 := minf(1.0, sway0 + 0.12 + 0.18 * (3 - depth))
	_limb(st, path, radius, radius * 0.6, tone, sway0, sway1)
	if depth == 0:
		tips.append(p)
		return
	var kids := rng.randi_range(2, 3)
	for k in kids:
		var spread := Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized()
		var nd := (d * 0.7 + spread * rng.randf_range(0.5, 0.9) + Vector3(0, rng.randf_range(0.1, 0.5), 0)).normalized()
		var from := path[rng.randi_range(3, 5)] if k == 0 and depth > 1 else p
		_bough(st, from, nd, length * rng.randf_range(0.6, 0.75), radius * 0.6, depth - 1, tone, sway1, rng, tips)
	# a leafy spot partway along the bigger boughs too
	if depth <= 2:
		tips.append(path[4])


## The kinds of tree, each with its own build; every seed of a kind comes out differently.
const OAK := 0        # a broad field tree: stout, short trunk splitting into wide boughs
const SLENDER := 1    # tall and thin, its trunk curving as it climbs, a high, airy crown
const WINDSWEPT := 2  # bent hard one way by the wind, its crown thrown out over its foot
const TWIN := 3       # two or three slender stems from one foot, leaning apart
const PINE := 4       # tall and straight, its needles in flat tufts up its top third
const DEAD := 5       # bare, grey boughs, no leaves
const GIANT := 6      # an old giant: a vast buttressed trunk, heavy twisting boughs, a low, wide crown
const TREE_KINDS := 7


## A trunk that curves as it climbs: it starts upright and bends toward lean, wandering by wander.
static func _stem(rng: RandomNumberGenerator, foot: Vector3, length: float, lean: Vector3, wander: float, steps: int) -> PackedVector3Array:
	var path := PackedVector3Array([foot])
	var p := foot
	var d := Vector3.UP
	var drift := Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)) * wander
	for i in steps:
		var f := float(i + 1) / steps
		d = (d + lean * f / steps * 3.0 + drift / steps + Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)) * wander * 0.4 / steps).normalized()
		if d.y < 0.25:
			d = (d + Vector3(0, 0.25 - d.y, 0)).normalized()
		p += d * length / steps
		path.append(p)
	return path


## Leaves round the tips: a clump at each tip, and more filling the crown out.
static func _crown(st: SurfaceTool, rng: RandomNumberGenerator, tips: Array, clump: float, fill: int) -> void:
	if tips.is_empty():
		return
	var crown := Vector3.ZERO
	for t in tips:
		crown += t
	crown /= float(tips.size())
	var crown_r := 0.0
	for t in tips:
		crown_r = maxf(crown_r, (t - crown).length())
	crown_r += clump * 0.8
	# a heavy mass, as painted: clumps round every tip, then layer on layer filling the crown out to its
	# rounded edge, flattened a little, so it reads as one body of leaves, dark beneath and lit on top
	for t in tips:
		for j in rng.randi_range(2, 3):
			var c: Vector3 = t + Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.3, 0.8), rng.randf_range(-1, 1)) * clump * 0.6
			_clump(st, c, clump * rng.randf_range(1.0, 1.5), crown, crown_r, 1.0, rng)
	for j in fill * 3:
		var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
		var c := crown + Vector3(d.x, d.y * 0.6, d.z) * crown_r * rng.randf_range(0.35, 0.85)
		_clump(st, c, clump * rng.randf_range(1.2, 1.7), crown, crown_r, 1.0, rng)


## Boughs spreading from the top of a stem, their tips gathered for the crown.
static func _spread(st: SurfaceTool, rng: RandomNumberGenerator, top: Vector3, up: Vector3, count: int, length: float, radius: float, depth: int, rise: Vector2, tone: float, tips: Array) -> void:
	for i in count:
		var ang := TAU * i / count + rng.randf_range(-0.5, 0.5)
		var dir := (Vector3(cos(ang), 0, sin(ang)) * rng.randf_range(0.6, 1.0) + up * rng.randf_range(rise.x, rise.y)).normalized()
		# each bough starts inside the trunk's top, so wood flows into wood
		_bough(st, top - up.normalized() * radius * 1.5, dir, length * rng.randf_range(0.8, 1.2), radius, depth, tone, 0.05, rng, tips)


## A tree of the given kind; 6 to 22 m high by kind, each seed different in height, lean, bend and crown.
static func tree(seed_value: int, kind: int = OAK) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	clump_n = 0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tone := rng.randf()
	var tips: Array = []
	var foot := Vector3(0, -0.6, 0)
	var a := rng.randf() * TAU
	var lean_dir := Vector3(cos(a), 0, sin(a))
	match kind:
		OAK:
			var height := rng.randf_range(9.0, 15.0)
			var r := height * rng.randf_range(0.035, 0.05)
			var stem := _stem(rng, foot, height * rng.randf_range(0.30, 0.40), lean_dir * 0.15, 0.3, 3)
			_roots(st, Vector3.ZERO, _trunk(st, stem, r * 1.4, r * 0.75, rng.randf_range(0.3, 0.8), rng.randi_range(3, 6), rng.randf_range(0.25, 0.6), rng.randf_range(-0.3, 0.3), tone, rng), r * 1.4, tone, rng)
			_spread(st, rng, stem[stem.size() - 1], Vector3.UP, rng.randi_range(3, 5), height * 0.3, r * 0.65, 2, Vector2(0.6, 1.1), tone, tips)
			_crown(st, rng, tips, height * 0.16, rng.randi_range(4, 7))
		SLENDER:
			var height := rng.randf_range(13.0, 21.0)
			var r := height * rng.randf_range(0.014, 0.02)
			var stem := _stem(rng, foot, height * rng.randf_range(0.62, 0.75), lean_dir * rng.randf_range(0.1, 0.35), 0.7, 6)
			_roots(st, Vector3.ZERO, _trunk(st, stem, r * 1.6, r * 0.7, rng.randf_range(0.2, 0.5), rng.randi_range(3, 4), rng.randf_range(0.15, 0.35), rng.randf_range(-0.2, 0.2), tone, rng), r * 1.6, tone, rng)
			# a few side boughs up the trunk, then the crown at the top
			for i in rng.randi_range(1, 3):
				var at := stem[rng.randi_range(3, stem.size() - 2)]
				_spread(st, rng, at, Vector3.UP, 1, height * 0.16, r * 0.5, 1, Vector2(0.3, 0.8), tone, tips)
			var top := stem[stem.size() - 1]
			var up := (top - stem[stem.size() - 2]).normalized()
			_spread(st, rng, top, up, rng.randi_range(2, 4), height * 0.18, r * 0.6, 2, Vector2(0.8, 1.6), tone, tips)
			_crown(st, rng, tips, height * 0.12, rng.randi_range(2, 4))
		WINDSWEPT:
			var height := rng.randf_range(7.0, 12.0)
			var r := height * rng.randf_range(0.03, 0.045)
			var stem := _stem(rng, foot, height * rng.randf_range(0.65, 0.85), lean_dir * rng.randf_range(0.8, 1.3), 0.25, 5)
			_roots(st, Vector3.ZERO, _trunk(st, stem, r * 1.5, r * 0.6, rng.randf_range(0.4, 0.9), rng.randi_range(3, 5), rng.randf_range(0.3, 0.6), rng.randf_range(-0.4, 0.4), tone, rng), r * 1.5, tone, rng)
			var top := stem[stem.size() - 1]
			_spread(st, rng, top, lean_dir * 0.5 + Vector3.UP * 0.4, rng.randi_range(3, 4), height * 0.26, r * 0.55, 2, Vector2(0.1, 0.5), tone, tips)
			_crown(st, rng, tips, height * 0.15, rng.randi_range(2, 4))
		TWIN:
			var height := rng.randf_range(11.0, 18.0)
			var r := height * rng.randf_range(0.016, 0.024)
			var stems := rng.randi_range(2, 3)
			for s in stems:
				var b := a + TAU * s / stems + rng.randf_range(-0.4, 0.4)
				var out := Vector3(cos(b), 0, sin(b))
				var stem := _stem(rng, foot + out * r, height * rng.randf_range(0.55, 0.72), out * rng.randf_range(0.2, 0.45), 0.5, 5)
				_roots(st, foot + out * r + Vector3(0, 0.6, 0), _trunk(st, stem, r * 1.4, r * 0.6, rng.randf_range(0.2, 0.5), 3, rng.randf_range(0.15, 0.35), rng.randf_range(-0.2, 0.2), tone, rng).slice(0, 2), r * 1.4, tone, rng)
				var top := stem[stem.size() - 1]
				_spread(st, rng, top, (top - stem[stem.size() - 2]).normalized(), rng.randi_range(2, 3), height * 0.17, r * 0.55, 2, Vector2(0.7, 1.4), tone, tips)
			_crown(st, rng, tips, height * 0.12, rng.randi_range(3, 5))
		PINE:
			var height := rng.randf_range(14.0, 22.0)
			var r := height * rng.randf_range(0.015, 0.022)
			var stem := _stem(rng, foot, height * 0.95, lean_dir * rng.randf_range(0.0, 0.15), 0.35, 6)
			_roots(st, Vector3.ZERO, _trunk(st, stem, r * 1.5, r * 0.3, rng.randf_range(0.3, 0.6), 4, rng.randf_range(0.2, 0.4), 0.0, tone, rng), r * 1.5, tone, rng)
			# flat tufts on short boughs, in tiers up the top part of the trunk
			var tiers := rng.randi_range(3, 6)
			for i in tiers:
				var f := lerpf(0.55, 1.0, float(i) / maxf(1.0, tiers - 1))
				var idx := int(f * (stem.size() - 1))
				var at := stem[idx]
				for j in rng.randi_range(1, 3):
					var b := rng.randf() * TAU
					var reach := height * rng.randf_range(0.05, 0.12) * (1.2 - f * 0.6)
					var end := at + Vector3(cos(b), rng.randf_range(-0.05, 0.15), sin(b)) * reach
					_limb(st, PackedVector3Array([at, end]), r * 0.35, r * 0.15, tone, 0.2, 0.5)
					var crown := stem[stem.size() - 1] * 0.5 + at * 0.5
					_clump(st, end + Vector3(0, 0.3, 0), height * rng.randf_range(0.07, 0.1), crown, height * 0.3, 1.0, rng)
		DEAD:
			var height := rng.randf_range(7.0, 14.0)
			var r := height * rng.randf_range(0.025, 0.04)
			var stem := _stem(rng, foot, height * rng.randf_range(0.45, 0.6), lean_dir * rng.randf_range(0.1, 0.5), 0.5, 4)
			_roots(st, Vector3.ZERO, _trunk(st, stem, r * 1.4, r * 0.6, rng.randf_range(0.4, 0.9), rng.randi_range(3, 5), rng.randf_range(0.3, 0.6), rng.randf_range(-0.5, 0.5), 0.0, rng), r * 1.4, 0.0, rng)
			_spread(st, rng, stem[stem.size() - 1], Vector3.UP, rng.randi_range(2, 4), height * 0.3, r * 0.55, 2, Vector2(0.5, 1.4), 0.0, tips)
		GIANT:
			var height := rng.randf_range(14.0, 22.0)
			var r := height * rng.randf_range(0.06, 0.09)
			var stem := _stem(rng, foot, height * rng.randf_range(0.28, 0.4), lean_dir * rng.randf_range(0.05, 0.3), 0.4, 4)
			_roots(st, Vector3.ZERO, _trunk(st, stem, r * 1.3, r * 0.6, rng.randf_range(0.7, 1.2), rng.randi_range(4, 7), rng.randf_range(0.45, 0.9), rng.randf_range(-0.35, 0.35), tone, rng), r * 1.3, tone, rng)
			# heavy boughs reaching out wide and low, twisting as they go
			_spread(st, rng, stem[stem.size() - 1], Vector3.UP, rng.randi_range(3, 5), height * 0.42, r * 0.55, 3, Vector2(0.15, 0.7), tone, tips)
			_crown(st, rng, tips, height * 0.13, rng.randi_range(6, 10))
	# corners with the same place, normal, colour and texture spots are stored once and shared: the same shape,
	# each corner worked out once instead of up to six times
	st.index()
	return st.commit()


## A shrub: a few painted clumps on short stems, 0.6 to 2 m high, as broad.
static func shrub(seed_value: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var size := rng.randf_range(0.6, 2.0)
	var crown := Vector3(0, size * 0.4, 0)
	for j in rng.randi_range(2, 4):
		var c := Vector3(rng.randf_range(-1, 1) * size * 0.4, size * rng.randf_range(0.35, 0.6), rng.randf_range(-1, 1) * size * 0.4)
		_limb(st, PackedVector3Array([Vector3(c.x * 0.2, -0.1, c.z * 0.2), c * 0.8]), size * 0.03, size * 0.015, rng.randf(), 0.0, 0.5)
		_clump(st, c, size * rng.randf_range(0.45, 0.65), crown, size * 0.6, 1.0, rng)
	st.index()
	return st.commit()



## Ground cover: a low, wide, dark mound of leaves, as grows under trees and along rocks; 2 to 6 m across,
## knee to waist high, flat on the ground.
static func cover(seed_value: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wide := rng.randf_range(1.0, 3.0)
	var high := rng.randf_range(0.3, 0.9)
	var crown := Vector3(0, -high * 0.5, 0)
	for j in rng.randi_range(9, 16):
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * wide
		var c := Vector3(cos(a) * r, high * (1.0 - r / wide * 0.7) * rng.randf_range(0.5, 1.0), sin(a) * r)
		_clump(st, c, rng.randf_range(0.5, 0.9) * (0.6 + high), crown, wide, 0.4, rng)
	st.index()
	return st.commit()


## A rock: a weathered lump half sunk in the ground, from a stone to a boulder.
static func rock(seed_value: int, size: float) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := Vector3(size * rng.randf_range(0.8, 1.3), size * rng.randf_range(0.45, 0.75), size * rng.randf_range(0.7, 1.1))
	_blob(st, Vector3(0, r.y * 0.35, 0), r, ROCK, 0.0, rng.randf(), rng, 0.22, 1)
	if rng.randf() < 0.5:
		var r2 := r * rng.randf_range(0.45, 0.65)
		_blob(st, Vector3(r.x * 0.7, r2.y * 0.3, r.z * rng.randf_range(-0.5, 0.5)), r2, ROCK, 0.0, rng.randf(), rng, 0.22, 1)
	st.generate_normals()
	return st.commit()
