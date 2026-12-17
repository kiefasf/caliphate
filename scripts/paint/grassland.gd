extends Node3D
## The grassland painter (style test, 18 Dec 2026): paints one stretch of grassland from a seed. The land, its
## colour and brushwork, the sky, the sun and the air, and painted grass round a spot. Every seed paints a new
## stretch in the same style. Sizes are real: metres.

const SIDE := 40000.0        # the ground drawn, 40 km a side, so its edge is never seen (the battlefield is 8 x 5 km)
const GRID := 640            # its squares a side (about 60 m each: the rises are hundreds of metres across)
const GRASS_RADIUS := 115.0  # painted grass round the spot, this far
const GRASS_STEP := 0.42     # one tuft every 42 cm or so

var seed_value := 1
var sun: DirectionalLight3D
var env: Environment
var ground_mat: ShaderMaterial
var grass_mat: ShaderMaterial
var grass: MultiMeshInstance3D


func paint(s: int, sun_height_deg: float = 9.0, sun_turn_deg: float = 205.0) -> void:
	seed_value = s
	var big := await _noise(s, 0.9, 5, 1024)
	var mid := await _noise(s + 101, 1.6, 4, 512)
	var fine := await _noise(s + 202, 6.0, 3, 512)
	var cloud := await _noise(s + 303, 2.2, 5, 1024)
	var wash := await _noise(s + 404, 0.8, 3, 512)

	ground_mat = ShaderMaterial.new()
	ground_mat.shader = load("res://shaders/paint/ground.gdshader")
	grass_mat = ShaderMaterial.new()
	grass_mat.shader = load("res://shaders/paint/grass.gdshader")
	for m in [ground_mat, grass_mat]:
		m.set_shader_parameter("n_big", big)
		m.set_shader_parameter("n_mid", mid)
		m.set_shader_parameter("n_fine", fine)
		m.set_shader_parameter("n_cloud", cloud)

	var plane := PlaneMesh.new()
	plane.size = Vector2(SIDE, SIDE)
	plane.subdivide_width = GRID
	plane.subdivide_depth = GRID
	var ground := MeshInstance3D.new()
	ground.mesh = plane
	ground.material_override = ground_mat
	ground.extra_cull_margin = 200.0
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ground)

	# the sun: low and warm
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-sun_height_deg, sun_turn_deg, 0.0)
	sun.light_color = Color(1.0, 0.76, 0.46)   # amber gold, toward #E6B83C
	sun.light_energy = 1.0
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 120.0
	add_child(sun)

	# the sky and the air: haze that turns the distance soft and blue
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = load("res://shaders/paint/sky.gdshader")
	sky_mat.set_shader_parameter("clouds", cloud)
	sky_mat.set_shader_parameter("wash", wash)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	# the fill in the shade: cool teal, never grey (canopy cerulean #1E6B7B)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.118, 0.420, 0.482)
	env.ambient_light_energy = 0.22
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.8
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color(0.52, 0.66, 0.64)   # between jade mist #38A89D and pale haze #DCE6E2
	env.fog_density = 0.00011
	env.fog_height = 60.0              # thicker low over the land, thinner high up: the armies stay clear from above
	env.fog_height_density = 0.004
	env.fog_sky_affect = 0.0
	env.fog_sun_scatter = 0.08
	env.fog_aerial_perspective = 0.35
	env.glow_enabled = true
	env.glow_intensity = 0.3
	env.glow_bloom = 0.08
	env.glow_hdr_threshold = 1.2
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.0
	env.adjustment_contrast = 1.1
	env.adjustment_color_correction = teal_gold_grade()
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	grass = MultiMeshInstance3D.new()
	grass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	grass.material_override = grass_mat
	grass.extra_cull_margin = 10.0
	add_child(grass)


## Painted grass round a spot (only near the camera is it worth drawing).
func grass_at(centre: Vector2) -> int:
	var card := ArrayMesh.new()
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-0.3, 0, 0), Vector3(0.3, 0, 0), Vector3(0.3, 0.6, 0), Vector3(-0.3, 0.6, 0)])
	a[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)])
	a[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	a[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	card.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 7919
	var spots: Array[Transform3D] = []
	var n := int(GRASS_RADIUS / GRASS_STEP)
	for i in range(-n, n + 1):
		for j in range(-n, n + 1):
			var p := Vector2(i, j) * GRASS_STEP + Vector2(rng.randf_range(-0.2, 0.2), rng.randf_range(-0.2, 0.2))
			if p.length() < GRASS_RADIUS:
				var sz := rng.randf_range(0.6, 1.35)
				var b := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(sz, sz, sz))
				spots.append(Transform3D(b, Vector3(centre.x + p.x, 0.0, centre.y + p.y)))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = card
	mm.instance_count = spots.size()
	for k in spots.size():
		mm.set_instance_transform(k, spots[k])
	grass.multimesh = mm
	return spots.size()


func _noise(s: int, freq: float, octaves: int, size: int) -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.seed = s
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq / float(size)
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = octaves
	var t := NoiseTexture2D.new()
	t.width = size
	t.height = size
	t.seamless = true
	t.generate_mipmaps = true
	t.noise = n
	await t.changed
	return t


## The height of the land at a spot, as the ground shader paints it (for placing the camera).
var _bi: Image
var _mi: Image

func height_at(p: Vector2) -> float:
	if _bi == null:
		_bi = (ground_mat.get_shader_parameter("n_big") as NoiseTexture2D).get_image()
		_mi = (ground_mat.get_shader_parameter("n_mid") as NoiseTexture2D).get_image()
	var bi := _bi
	var mi := _mi
	var turn_a := Transform2D(Vector2(0.8, 0.6), Vector2(-0.6, 0.8), Vector2.ZERO)
	var turn_b := Transform2D(Vector2(0.28, 0.96), Vector2(-0.96, 0.28), Vector2.ZERO)
	var b := (_sample(bi, p / 2600.0) + _sample(bi, turn_a.basis_xform(p) / (2600.0 * 1.618) + Vector2(0.37, 0.37))) * 0.5 - 0.5
	var m := _sample(mi, turn_b.basis_xform(p) / 760.0 + Vector2(0.21, 0.21)) - 0.5
	return (b * 3.0 + m * 0.6) * 7.0


func _sample(img: Image, uv: Vector2) -> float:
	var w := img.get_width()
	return img.get_pixel(posmod(int(floor(uv.x * w)), w), posmod(int(floor(uv.y * w)), w)).r


const Props = preload("res://scripts/paint/props.gd")
const Brushes = preload("res://scripts/paint/brushes.gd")

## Things on the land, scattered as they grow: trees in small groves and alone, shrubs in patches, rocks in
## small outcrops. Wide open ground is left between them, and a clear stretch round the middle where armies
## would stand (half_open, metres each way). Returns how many of each.
func scatter(half: float, half_open: Vector2) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 31337
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/paint/thing.gdshader")
	mat.set_shader_parameter("leaves", Brushes.leaf_clumps(seed_value))
	for k in ["n_big", "n_mid", "n_fine", "n_cloud"]:
		mat.set_shader_parameter(k, ground_mat.get_shader_parameter(k))
	var kinds := {}
	for i in 6:
		kinds["tree%d" % i] = [Props.tree(seed_value * 100 + i), []]
	for i in 5:
		kinds["shrub%d" % i] = [Props.shrub(seed_value * 200 + i), []]
	for i in 6:
		kinds["rock%d" % i] = [Props.rock(seed_value * 300 + i, [0.25, 0.4, 0.6, 0.9, 1.4, 2.2][i]), []]
	var km2 := (half * 2.0 / 1000.0) * (half * 2.0 / 1000.0)
	var open := Rect2(-half_open, half_open * 2.0)
	var put := func(kind: String, p: Vector2, turn: float, size: float, sink: float) -> void:
		if open.has_point(p) or absf(p.x) > half or absf(p.y) > half:
			return
		var b := Basis(Vector3.UP, turn).scaled(Vector3(size, size, size))
		kinds[kind][1].append(Transform3D(b, Vector3(p.x, height_at(p) - sink, p.y)))
	# groves: 0.6 a square km, 3 to 14 trees within 25 to 70 m, with shrubs round their edges
	var groves: Array[Vector2] = []
	for g in int(km2 * 0.6):
		var c := Vector2(rng.randf_range(-half, half), rng.randf_range(-half, half))
		if not open.has_point(c):
			groves.append(c)
		var r := rng.randf_range(25.0, 70.0)
		for t in rng.randi_range(3, 14):
			var p := c + Vector2.from_angle(rng.randf() * TAU) * r * sqrt(rng.randf())
			put.call("tree%d" % rng.randi_range(0, 5), p, rng.randf() * TAU, rng.randf_range(0.8, 1.15), 0.3)
		for s in rng.randi_range(6, 20):
			var p := c + Vector2.from_angle(rng.randf() * TAU) * r * rng.randf_range(0.8, 1.4)
			put.call("shrub%d" % rng.randi_range(0, 4), p, rng.randf() * TAU, rng.randf_range(0.7, 1.3), 0.1)
	# lone trees: 1.2 a square km
	for t in int(km2 * 1.2):
		var p := Vector2(rng.randf_range(-half, half), rng.randf_range(-half, half))
		put.call("tree%d" % rng.randi_range(0, 5), p, rng.randf() * TAU, rng.randf_range(0.85, 1.25), 0.3)
	# shrub patches: 6 a square km, 4 to 25 shrubs within 6 to 25 m
	for g in int(km2 * 6.0):
		var c := Vector2(rng.randf_range(-half, half), rng.randf_range(-half, half))
		var r := rng.randf_range(6.0, 25.0)
		for s in rng.randi_range(4, 25):
			var p := c + Vector2.from_angle(rng.randf() * TAU) * r * sqrt(rng.randf())
			put.call("shrub%d" % rng.randi_range(0, 4), p, rng.randf() * TAU, rng.randf_range(0.6, 1.3), 0.1)
	# rock outcrops: 1.5 a square km, a boulder or two with smaller stones round them
	for g in int(km2 * 1.5):
		var c := Vector2(rng.randf_range(-half, half), rng.randf_range(-half, half))
		for s in rng.randi_range(3, 12):
			var p := c + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, 9.0) * sqrt(rng.randf())
			var big := rng.randf() < 0.25
			put.call("rock%d" % (rng.randi_range(3, 5) if big else rng.randi_range(0, 2)), p, rng.randf() * TAU, rng.randf_range(0.7, 1.3), 0.2)
	# drawn in squares of land, each only as far off as it can still be seen: shrubs and stones near, trees and
	# boulders further (so the far land costs nothing)
	var counts := {}
	for k in kinds:
		var list: Array = kinds[k][1]
		var kind: String = k.rstrip("0123456789")
		counts[kind] = counts.get(kind, 0) + list.size()
		var square := 500.0
		var groups := {}
		for t in list:
			var key := Vector2i(floori(t.origin.x / square), floori(t.origin.z / square))
			if not groups.has(key):
				groups[key] = []
			groups[key].append(t)
		var reach: float = {"tree": 6000.0, "shrub": 1400.0, "rock": 900.0}[kind]
		if k in ["rock4", "rock5"]:
			reach = 3000.0
		for key in groups:
			var g: Array = groups[key]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = kinds[k][0]
			mm.instance_count = g.size()
			for i in g.size():
				mm.set_instance_transform(i, g[i])
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = mm
			mi.material_override = mat
			mi.extra_cull_margin = 8.0
			mi.visibility_range_end = reach
			mi.visibility_range_end_margin = reach * 0.1
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if kind == "tree" or k in ["rock4", "rock5"] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
	counts["groves"] = groves
	return counts


## The colour grade, made here instead of downloaded: a 3D table that pushes the darks toward deep teal and
## the lights toward amber gold, the split both reference paintings are built on. One cheap pass at the end.
static func teal_gold_grade() -> ImageTexture3D:
	const N := 17
	var teal := Vector3(-0.03, 0.015, 0.035)
	var gold := Vector3(0.035, 0.01, -0.04)
	var layers: Array[Image] = []
	for b in N:
		var img := Image.create(N, N, false, Image.FORMAT_RGB8)
		for g in N:
			for r in N:
				var c := Vector3(r, g, b) / float(N - 1)
				var l := c.dot(Vector3(0.2126, 0.7152, 0.0722))
				var dark := pow(1.0 - l, 2.0)
				var light := pow(l, 2.5)
				var o := (c + teal * dark + gold * light).clamp(Vector3.ZERO, Vector3.ONE)
				img.set_pixel(r, g, Color(o.x, o.y, o.z))
		layers.append(img)
	var tex := ImageTexture3D.new()
	tex.create(Image.FORMAT_RGB8, N, N, N, false, layers)
	return tex
