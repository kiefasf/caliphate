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
				st.add_vertex(q[0])


## A broad, old field tree: a stout, leaning trunk that splits into boughs, and a crown of dark clumps.
## About 9 to 15 m high and as wide, like the lone oaks of open country.
static func tree(seed_value: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var height := rng.randf_range(9.0, 15.0)
	var lean := Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized() * rng.randf_range(0.4, 1.6)
	var fork := Vector3(0, height * rng.randf_range(0.32, 0.42), 0) + lean * 0.6
	var trunk_r := height * rng.randf_range(0.045, 0.06)
	var tone := rng.randf()
	_limb(st, PackedVector3Array([Vector3(0, -0.5, 0), Vector3(0, 0.6, 0) + lean * 0.1, fork * 0.6 + lean * 0.2, fork]), trunk_r * 1.5, trunk_r * 0.8, tone, 0.0, 0.05)
	var boughs := rng.randi_range(3, 5)
	var ends: Array[Vector3] = []
	for i in boughs:
		var ang := TAU * i / boughs + rng.randf_range(-0.4, 0.4)
		var out := Vector3(cos(ang), 0, sin(ang)) * height * rng.randf_range(0.22, 0.38)
		var top := fork + out + Vector3(0, height * rng.randf_range(0.28, 0.5), 0)
		var mid := fork.lerp(top, 0.5) + Vector3(0, -height * 0.04, 0) + out * 0.15
		_limb(st, PackedVector3Array([fork, mid, top]), trunk_r * 0.7, trunk_r * 0.25, tone, 0.05, 0.3)
		ends.append(top)
	# the crown: clumps round the bough ends and over the middle; a few small ones loose at the edge
	var centre := fork + Vector3(0, height * 0.42, 0)
	var crown_r := height * rng.randf_range(0.42, 0.55)
	for e in ends:
		for j in rng.randi_range(2, 3):
			var c := e + Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.3, 0.8), rng.randf_range(-1, 1)) * crown_r * 0.25
			var r := crown_r * rng.randf_range(0.28, 0.42)
			_blob(st, c, Vector3(r, r * 0.78, r), LEAF, 1.0, rng.randf(), rng, 0.12, 2)
	for j in rng.randi_range(2, 4):
		var c := centre + Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.2, 0.5), rng.randf_range(-1, 1)) * crown_r * 0.35
		var r := crown_r * rng.randf_range(0.35, 0.5)
		_blob(st, c, Vector3(r, r * 0.75, r), LEAF, 1.0, rng.randf(), rng, 0.12, 2)
	return st.commit()


## A shrub: a low cluster of leafy clumps, 0.6 to 2 m high, as broad.
static func shrub(seed_value: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var size := rng.randf_range(0.6, 2.0)
	for j in rng.randi_range(3, 6):
		var c := Vector3(rng.randf_range(-1, 1) * size * 0.45, size * rng.randf_range(0.3, 0.6), rng.randf_range(-1, 1) * size * 0.45)
		var r := size * rng.randf_range(0.3, 0.5)
		_blob(st, c, Vector3(r, r * 0.8, r), LEAF, 1.0, rng.randf(), rng, 0.2, 1)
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
