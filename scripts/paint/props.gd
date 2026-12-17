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
	# a tapering bough along a path: rings of 7 sides
	var sides := 7
	for i in path.size() - 1:
		var a := path[i]
		var b := path[i + 1]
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
			var quad := [[a + n0 * ra, n0, fa], [b + n0 * rb, n0, fb], [b + n1 * rb, n1, fb], [a + n0 * ra, n0, fa], [b + n1 * rb, n1, fb], [a + n1 * ra, n1, fa]]
			for q in quad:
				st.set_color(Color(BARK, lerpf(sway0, sway1, q[2]), tone))
				st.set_normal(q[1])
				st.set_uv(Vector2.ZERO)
				st.set_uv2(Vector2.ZERO)
				st.add_vertex(q[0])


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
	for i in 3:
		d = (d + Vector3(rng.randf_range(-0.45, 0.45), rng.randf_range(-0.15, 0.3), rng.randf_range(-0.45, 0.45))).normalized()
		p += d * length / 3.0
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
		var from := path[2] if k == 0 and depth > 1 else p
		_bough(st, from, nd, length * rng.randf_range(0.6, 0.75), radius * 0.6, depth - 1, tone, sway1, rng, tips)
	# a leafy spot partway along the bigger boughs too
	if depth <= 2:
		tips.append(path[2])


## A broad, old field tree: a stout, leaning trunk that splits into twisting boughs, and a crown of painted
## clumps lit as one mass. About 9 to 15 m high, like the lone oaks of open country.
static func tree(seed_value: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var height := rng.randf_range(9.0, 15.0)
	var tone := rng.randf()
	var lean := Vector3(rng.randf_range(-0.25, 0.25), 1.0, rng.randf_range(-0.25, 0.25)).normalized()
	var trunk_len := height * rng.randf_range(0.30, 0.40)
	var trunk_r := height * rng.randf_range(0.035, 0.05)
	var top := Vector3(0, -0.4, 0) + lean * trunk_len
	_limb(st, PackedVector3Array([Vector3(0, -0.6, 0), Vector3(0, 0.5, 0) + lean * 0.3, Vector3(0, -0.4, 0) + lean * trunk_len * 0.6 + Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3)), top]), trunk_r * 1.5, trunk_r, tone, 0.0, 0.05)
	var tips: Array = []
	var boughs := rng.randi_range(3, 4)
	for i in boughs:
		var ang := TAU * i / boughs + rng.randf_range(-0.5, 0.5)
		var dir := (Vector3(cos(ang), 0, sin(ang)) * rng.randf_range(0.6, 1.0) + Vector3(0, rng.randf_range(0.6, 1.1), 0)).normalized()
		_bough(st, top, dir, height * rng.randf_range(0.26, 0.34), trunk_r * 0.65, 2, tone, 0.05, rng, tips)
	# the crown: where the tips are; a clump at each, and more filling it out
	var crown := Vector3.ZERO
	for t in tips:
		crown += t
	crown /= float(tips.size())
	var crown_r := 0.0
	for t in tips:
		crown_r = maxf(crown_r, (t - crown).length())
	crown_r += height * 0.12
	var clump := height * 0.16
	for t in tips:
		for j in rng.randi_range(1, 2):
			var c: Vector3 = t + Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.3, 0.8), rng.randf_range(-1, 1)) * clump * 0.5
			_clump(st, c, clump * rng.randf_range(0.8, 1.25), crown, crown_r, 1.0, rng)
	for j in rng.randi_range(4, 7):
		var c := crown + Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.3, 0.6), rng.randf_range(-1, 1)) * crown_r * 0.45
		_clump(st, c, clump * rng.randf_range(1.1, 1.5), crown, crown_r, 1.0, rng)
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
