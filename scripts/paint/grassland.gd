extends Node3D
## The grassland painter (style test, 18 Dec 2026): paints one stretch of grassland from a seed. The land, its
## colour and brushwork, the sky, the sun and the air, and painted grass round a spot. Every seed paints a new
## stretch in the same style. Sizes are real: metres.

const SIDE := 40000.0        # the ground drawn, 40 km a side, so its edge is never seen (the battlefield is 8 x 5 km)
const GRID := 640            # its squares a side (about 60 m each: the rises are hundreds of metres across)
const NEAR_SIDE := 6000.0   # the finer sheet round the battle ground
const NEAR_GRID := 750      # 8 m squares: the tiers' edges stay crisp
const GRASS_RADIUS := 115.0  # painted grass round the spot, this far
const GRASS_STEP := 0.42     # one tuft every 42 cm or so

var seed_value := 1
## how far real trees are drawn in the woods: past the farthest the game's widest view shows (1 pixel a metre,
## tilted: about 2 km from the camera). Past it the woods are painted on the ground (ground.gdshader, canopy_from)
const WOOD_REACH := 2300.0
var sun: DirectionalLight3D
var env: Environment
var ground_mat: ShaderMaterial
var grass_mat: ShaderMaterial
var grass: MultiMeshInstance3D
var rock_spots: Array[Vector3] = []   # x, z, size: where rocks stand, so grass gathers round their feet


func paint(s: int, sun_height_deg: float = 9.0, sun_turn_deg: float = 205.0) -> void:
	seed_value = s
	var big := await _noise(s, 0.9, 5, 1024)
	var mid := await _noise(s + 101, 1.6, 4, 512)
	var fine := await _noise(s + 202, 6.0, 3, 512)
	var cloud := await _noise(s + 303, 2.2, 5, 1024)
	var wash := await _noise(s + 404, 0.8, 3, 512)
	var soft := await _noise(s + 505, 0.9, 2, 512)

	ground_mat = ShaderMaterial.new()
	ground_mat.shader = load("res://shaders/paint/ground.gdshader")
	grass_mat = ShaderMaterial.new()
	grass_mat.shader = load("res://shaders/paint/grass.gdshader")
	for m in [ground_mat, grass_mat]:
		m.set_shader_parameter("n_big", big)
		m.set_shader_parameter("n_mid", mid)
		m.set_shader_parameter("n_fine", fine)
		m.set_shader_parameter("n_cloud", cloud)
		m.set_shader_parameter("n_soft", soft)
	# the land's height baked into textures once, so every shader reads it in one lookup
	bake_heights(Vector2.ZERO)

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
	# the near sheet: finer, so the tiers' edges are crisp round the battle ground; the far sheet steps aside
	var near_plane := PlaneMesh.new()
	near_plane.size = Vector2(NEAR_SIDE, NEAR_SIDE)
	near_plane.subdivide_width = NEAR_GRID
	near_plane.subdivide_depth = NEAR_GRID
	var near_mat := ground_mat.duplicate() as ShaderMaterial
	near_mat.set_shader_parameter("normal_step", 2.0)
	ground_mat.set_shader_parameter("hole", NEAR_SIDE * 0.5 - SIDE / GRID - 2.0)
	var near_ground := MeshInstance3D.new()
	near_ground.mesh = near_plane
	near_ground.material_override = near_mat
	near_mat_ref = near_mat
	near_ground.extra_cull_margin = 200.0
	near_ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(near_ground)

	# the sun: low and warm
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-sun_height_deg, sun_turn_deg, 0.0)
	sun.light_color = Color(1.0, 0.76, 0.46)   # amber gold, toward #E6B83C
	sun.light_energy = 1.0
	sun.shadow_enabled = not OS.get_environment("PAINT_SKIP").contains("shadow")
	sun.directional_shadow_max_distance = 120.0
	if OS.get_environment("SHADOWQ") != "":
		RenderingServer.directional_soft_shadow_filter_set_quality(int(OS.get_environment("SHADOWQ")))
	if OS.get_environment("SHADOWSIZE") != "":
		RenderingServer.directional_shadow_atlas_set_size(int(OS.get_environment("SHADOWSIZE")), true)
	if OS.get_environment("PAINT_SKIP").contains("smallmap"):
		RenderingServer.directional_shadow_atlas_set_size(1024, true)
	if OS.get_environment("PAINT_SKIP").contains("onesplit"):
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	add_child(sun)

	# the sky and the air: haze that turns the distance soft and blue
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = load("res://shaders/paint/sky.gdshader")
	sky_mat.set_shader_parameter("clouds", cloud)
	sky_mat.set_shader_parameter("wash", wash)
	sky_material = sky_mat
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	# the clouds drift slowly: the light they cast round the scene is updated over a few frames, not every frame
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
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
	# the air of a clear day: things fade to 2% of their contrast at about 33 km (3.9 / density), so each range
	# of hills farther back stands paler and bluer, as in life
	env.fog_density = 0.00012
	env.fog_height = 60.0              # thicker low over the land, thinner high up: the armies stay clear from above
	env.fog_height_density = 0.0012
	env.fog_sky_affect = 0.0
	env.fog_sun_scatter = 0.08
	env.fog_aerial_perspective = 0.35
	env.glow_enabled = true
	env.glow_intensity = 0.3
	env.glow_bloom = 0.08
	env.glow_hdr_threshold = 1.2
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.15
	env.adjustment_contrast = 1.25
	env.adjustment_color_correction = teal_gold_grade()
	# valley mist in three layers: low banks in the hollows nearer, deeper seas of mist between the far
	# mountains; each a level sheet (the shader works out how deep the land lies under it), none on the battle
	# ground
	for layer in [[150.0, 170.0, 6500.0, 3000.0], [380.0, 300.0, 9000.0, 4800.0]]:
		var mist_mat := ShaderMaterial.new()
		mist_mat.shader = load("res://shaders/paint/mist.gdshader")
		mist_mat.set_shader_parameter("n_cloud", ground_mat.get_shader_parameter("n_cloud"))
		mist_mat.set_shader_parameter("n_mid", ground_mat.get_shader_parameter("n_mid"))
		mist_mat.set_shader_parameter("top", layer[0])
		mist_mat.set_shader_parameter("deep", layer[1])
		mist_mat.set_shader_parameter("clear_r", layer[2])
		mist_mat.set_shader_parameter("scale", layer[3])
		var sheet := PlaneMesh.new()
		sheet.size = Vector2(SIDE, SIDE)
		var mist := MeshInstance3D.new()
		mist.mesh = sheet
		mist.material_override = mist_mat
		mist.position.y = layer[0]
		mist.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mist)
	# ground mist lying in the hollows, 3 km across round the eye, a point every 15 m; it reads the land as the
	# ground does, so it is given the ground's noises and settings
	var gm_mat := ShaderMaterial.new()
	gm_mat.shader = load("res://shaders/paint/ground_mist.gdshader")
	for u in ground_mat.shader.get_shader_uniform_list():
		var val = ground_mat.get_shader_parameter(u["name"])
		if val != null:
			gm_mat.set_shader_parameter(u["name"], val)
	var gm_sheet := PlaneMesh.new()
	gm_sheet.size = Vector2(3000, 3000)
	gm_sheet.subdivide_width = 199
	gm_sheet.subdivide_depth = 199
	ground_mist = MeshInstance3D.new()
	ground_mist.mesh = gm_sheet
	ground_mist.material_override = gm_mat
	ground_mist.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ground_mist.extra_cull_margin = 200.0
	ground_mist.visible = false   # the far sheet read as a hard white strip: the mist in the air reaches far enough
	add_child(ground_mist)
	# near the eye the mist is real fog in the air (within about 250 m, where the sheet fades out): lit by the
	# sun, shadowed by trees, glowing toward the light
	env.volumetric_fog_enabled = not OS.get_environment("PAINT_SKIP").contains("mist")
	env.volumetric_fog_density = 0.0
	env.volumetric_fog_length = 800.0
	env.volumetric_fog_detail_spread = 2.0
	env.volumetric_fog_albedo = Color(0.95, 0.94, 0.88)
	env.volumetric_fog_anisotropy = 0.55
	env.volumetric_fog_ambient_inject = 0.6
	env.volumetric_fog_sky_affect = 0.0
	var air_mat := ShaderMaterial.new()
	air_mat.shader = load("res://shaders/paint/ground_mist_air.gdshader")
	for u in ground_mat.shader.get_shader_uniform_list():
		var val = ground_mat.get_shader_parameter(u["name"])
		if val != null:
			air_mat.set_shader_parameter(u["name"], val)
	air_mist = FogVolume.new()
	air_mist.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	air_mist.size = Vector3(1700, 400, 1700)
	air_mist.material = air_mat
	add_child(air_mist)
	# the paint pass over the finished picture: brush dabs, wet edges, paper grain
	var paint_mat := ShaderMaterial.new()
	paint_mat.shader = load("res://shaders/paint/paint.gdshader")
	paint_mat.set_shader_parameter("grain", await _noise(s + 909, 40.0, 2, 512))
	var quad := QuadMesh.new()
	quad.size = Vector2(1, 1)
	var paint_node := MeshInstance3D.new()
	paint_node.mesh = quad
	paint_node.material_override = paint_mat
	paint_node.custom_aabb = AABB(Vector3(-1e6, -1e6, -1e6), Vector3(2e6, 2e6, 2e6))
	paint_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	paint_node.visible = not OS.get_environment("PAINT_SKIP").contains("paint")
	add_child(paint_node)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	grass = MultiMeshInstance3D.new()
	grass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	grass.material_override = grass_mat
	grass.extra_cull_margin = 10.0
	grass.visible = not OS.get_environment("PAINT_SKIP").contains("tufts")
	add_child(grass)


## Painted grass round a spot (only near the camera is it worth drawing).
## (grass near a spot is rebuilt as the eye moves: the old is taken away)
var _grass_holder: Node3D

var _fur_node: MultiMeshInstance3D
var _fur_mat: ShaderMaterial
var _card: ArrayMesh

func grass_at(centre: Vector2) -> int:
	var t0 := Time.get_ticks_usec()
	if _card == null:
		_card = _grass_card()
	# the soft grass: one even layer over the land near the eye, drawn as 16 thin layers stacked up (each
	# showing only the strands that reach its height); nothing placed one by one. Built once and moved (17 Dec
	# 2026: building it anew each time stalled a frame for 70 ms whenever a zoom moved the view 40 m).
	if _fur_node == null:
		_make_fur()
	_fur_mat.set_shader_parameter("centre", centre)
	for k in 16:
		_fur_node.multimesh.set_instance_transform(k, Transform3D(Basis(), Vector3(centre.x, 0.0, centre.y)))
	# the tufts: on a grid fixed to the land, in squares of TUFT_CELL, each worked out once and kept; the squares
	# not yet worked out are worked out away from the drawing (a second thread), so no frame waits for them
	_tuft_centre = centre
	var want := _cells_round(centre)
	var missing: Array[Vector2i] = []
	for key in want:
		if not _tuft_cells.has(key):
			missing.append(key)
	if missing.is_empty():
		_show_tufts(want)
	elif _tuft_task >= 0:
		pass   # (squares are still being worked out: when they are done, the rest round the new centre follows)
	elif grass.multimesh == null:
		# the first growing (the world opening): here and now
		var left: Array[Vector2i] = []
		for key in missing:
			if not _tuft_cells.has(key):
				left.append(key)
		_work_cells(left)
		_take_done()
		_show_tufts(want)
	else:
		_tuft_task = WorkerThreadPool.add_task(_work_cells.bind(missing))
	var mm := grass.multimesh
	if OS.get_environment("GRASS_TIME") != "":
		print("grass grown in %.1f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))
	return mm.instance_count if mm != null else 0


func _grass_card() -> ArrayMesh:
	var card := ArrayMesh.new()
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-0.3, 0, 0), Vector3(0.3, 0, 0), Vector3(0.3, 0.6, 0), Vector3(-0.3, 0.6, 0)])
	a[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)])
	a[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	a[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	card.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return card


func _make_fur() -> void:
	_fur_mat = ShaderMaterial.new()
	_fur_mat.shader = load("res://shaders/paint/fur.gdshader")
	for k in ["n_big", "n_mid", "n_fine", "n_cloud", "n_soft"]:
		_fur_mat.set_shader_parameter(k, ground_mat.get_shader_parameter(k))
	var sheet := PlaneMesh.new()
	sheet.size = Vector2(300, 300)
	sheet.subdivide_width = 199
	sheet.subdivide_depth = 199
	var fmm := MultiMesh.new()
	fmm.transform_format = MultiMesh.TRANSFORM_3D
	fmm.mesh = sheet
	fmm.instance_count = 16
	_fur_node = MultiMeshInstance3D.new()
	_fur_node.multimesh = fmm
	_fur_node.material_override = _fur_mat
	_fur_node.extra_cull_margin = 60.0
	_fur_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fur_node.visible = not OS.get_environment("PAINT_SKIP").contains("fur")
	add_child(_fur_node)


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
var _si: Image
var near_mat_ref: ShaderMaterial
## the ground mist: a sheet at its top, following the eye
var ground_mist: MeshInstance3D
## and the same mist as real fog in the air near the eye, so on foot you stand in it
var air_mist: FogVolume
## the squares of trees and big rocks that cast the sun's shadow: [node, centre, side]
var shadow_tiles: Array = []
## the ground the views from above look at (INF when the eye is on the ground)
var look_point := Vector3.INF
var sky_material: ShaderMaterial
var hour := -1.0               # the time of day, when set_hour has set it (-1: the fixed low sun paint() lit)
## how far from the eye the sun's shadows are drawn, round: set with the shadows' own reach
var shadow_reach := 190.0
var _shadow_eye := Vector3(1e9, 0, 0)
var _shadow_r := 0.0

func height_at(p: Vector2) -> float:
	if _bi == null:
		_bi = (ground_mat.get_shader_parameter("n_big") as NoiseTexture2D).get_image()
		_mi = (ground_mat.get_shader_parameter("n_mid") as NoiseTexture2D).get_image()
		_si = (ground_mat.get_shader_parameter("n_soft") as NoiseTexture2D).get_image()
	var bi := _bi
	var mi := _mi
	var turn_a := Transform2D(Vector2(0.8, 0.6), Vector2(-0.6, 0.8), Vector2.ZERO)
	var turn_b := Transform2D(Vector2(0.28, 0.96), Vector2(-0.96, 0.28), Vector2.ZERO)
	var b := _base(p, turn_a) / 30.0 + 0.5
	var m := _sample(mi, turn_b.basis_xform(p) / 760.0 + Vector2(0.21, 0.21)) - 0.5
	# as land_height in land.gdshaderinc: tiers, the rare great heights, and the small swells
	var base := (b - 0.5) * 30.0
	var st := smoothstep(0.50, 0.58, _sample(_si, turn_a.basis_xform(p) / 7000.0 + Vector2(0.13, 0.13)))
	var step_h := lerpf(2.0, 5.0, smoothstep(2500.0, 6000.0, p.length()))
	# stepped only where the land climbs enough for a real terrace (as land_height_raw)
	var gx := _base(p + Vector2(2, 0), turn_a) - _base(p - Vector2(2, 0), turn_a)
	var gz := _base(p + Vector2(0, 2), turn_a) - _base(p - Vector2(0, 2), turn_a)
	var grad := maxf(Vector2(gx, gz).length() * 0.25, 0.0005)
	st *= 1.0 - smoothstep(10.0, 30.0, 0.2 * step_h / grad)
	var far := smoothstep(3500.0, 6000.0, p.length())
	var g := _sample(bi, turn_b.basis_xform(p) / 11000.0 + Vector2(0.61, 0.61))
	var great := smoothstep(0.58, 0.78, g) * 140.0 * far
	return lerpf(base, _tiers(base, step_h, 0.2), st) + _tiers(great, 14.0, 0.12) + m * 4.0


## The land's broad swell, as base_height in land.gdshaderinc.
func _base(p: Vector2, turn_a: Transform2D) -> float:
	return ((_sample(_si, p / 2600.0) + _sample(_si, turn_a.basis_xform(p) / (2600.0 * 1.618) + Vector2(0.37, 0.37))) * 0.5 - 0.5) * 30.0


static func _tiers(h: float, step_h: float, riser: float) -> float:
	var s := h / step_h
	var i := floorf(s)
	return (i + smoothstep(1.0 - riser, 1.0, s - i)) * step_h


func _sample(img: Image, uv: Vector2) -> float:
	# smoothed between the four nearest pixels, as the graphics card reads it
	var w := img.get_width()
	var x := uv.x * w - 0.5
	var y := uv.y * w - 0.5
	var x0 := int(floor(x))
	var y0 := int(floor(y))
	var fx := x - x0
	var fy := y - y0
	var a := img.get_pixel(posmod(x0, w), posmod(y0, w)).r
	var b := img.get_pixel(posmod(x0 + 1, w), posmod(y0, w)).r
	var c := img.get_pixel(posmod(x0, w), posmod(y0 + 1, w)).r
	var d := img.get_pixel(posmod(x0 + 1, w), posmod(y0 + 1, w)).r
	return lerpf(lerpf(a, b, fx), lerpf(c, d, fx), fy)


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
	for k in ["n_big", "n_mid", "n_fine", "n_cloud", "n_soft"]:
		mat.set_shader_parameter(k, ground_mat.get_shader_parameter(k))
	var kinds := {}
	# fourteen trees of six kinds, built once; every one placed is turned, sized and coloured its own way
	var t0 := Time.get_ticks_msec()
	# thirty-two shapes of seven kinds: every tree placed is then stretched to its own height and width, turned
	# and coloured its own way, so no two in view are alike
	var forms: Array[int] = []
	for f in [[Props.OAK, 6], [Props.SLENDER, 6], [Props.WINDSWEPT, 4], [Props.TWIN, 4], [Props.PINE, 5], [Props.DEAD, 3], [Props.GIANT, 4]]:
		for n in f[1]:
			forms.append(f[0])
	var far_meshes := {}
	for i in forms.size():
		kinds["tree%d" % i] = [Props.tree(seed_value * 100 + i, forms[i]), []]
		kinds["wood%d" % i] = [kinds["tree%d" % i][0], []]
		Props.far = true
		far_meshes["tree%d" % i] = Props.tree(seed_value * 100 + i, forms[i])
		far_meshes["wood%d" % i] = far_meshes["tree%d" % i]
		Props.far = false
		# the full tree carries its far version inside it, picked by how big the tree is on the screen
		kinds["tree%d" % i][0] = _with_far(kinds["tree%d" % i][0], far_meshes["tree%d" % i])
		kinds["wood%d" % i][0] = kinds["tree%d" % i][0]
	var of_form := func(f: int) -> String:
		var picks: Array[int] = []
		for i in forms.size():
			if forms[i] == f:
				picks.append(i)
		return "tree%d" % picks[rng.randi_range(0, picks.size() - 1)]
	var grove_forms: Array[int] = [Props.OAK, Props.SLENDER, Props.TWIN, Props.PINE, Props.GIANT]
	for i in 5:
		kinds["shrub%d" % i] = [Props.shrub(seed_value * 200 + i), []]
	for i in 6:
		kinds["cover%d" % i] = [Props.cover(seed_value * 400 + i), []]
	for i in 8:
		kinds["rock%d" % i] = [Props.rock(seed_value * 300 + i, [0.25, 0.4, 0.6, 0.9, 1.4, 2.2, 3.6, 6.0][i]), []]
	var km2 := (half * 2.0 / 1000.0) * (half * 2.0 / 1000.0)
	var open := Rect2(-half_open, half_open * 2.0)
	var giants: Array[Vector2] = []
	var put := func(kind: String, p: Vector2, turn: float, size: float, sink: float) -> void:
		if open.has_point(p) or absf(p.x) > half or absf(p.y) > half:
			return
		# each one its own proportions: a little taller or squatter, broader or slimmer
		var w := size * rng.randf_range(0.82, 1.22)
		var hh := size * rng.randf_range(0.85, 1.2)
		var b := Basis(Vector3.UP, turn).scaled(Vector3(w, hh, w))
		if kind.begins_with("tree") and forms[int(kind.substr(4))] == Props.GIANT and not open.has_point(p):
			giants.append(p)
		kinds[kind][1].append(Transform3D(b, Vector3(p.x, height_at(p) - sink, p.y)))
		if kind.begins_with("rock"):
			rock_spots.append(Vector3(p.x, p.y, size * [0.25, 0.4, 0.6, 0.9, 1.4, 2.2, 3.6, 6.0][int(kind.substr(4))]))
	# groves: 0.6 a square km, 3 to 14 trees within 25 to 70 m, with shrubs round their edges
	var groves: Array[Vector2] = []
	for g in int(km2 * 1.2):
		var c := Vector2(rng.randf_range(-half, half), rng.randf_range(-half, half))
		if not open.has_point(c):
			groves.append(c)
		var r := rng.randf_range(25.0, 70.0)
		# a grove is mostly of one kind, as real woods are, with a few others among them
		var main: int = grove_forms[rng.randi_range(0, grove_forms.size() - 1)]
		for t in rng.randi_range(3, 14):
			var p := c + Vector2.from_angle(rng.randf() * TAU) * r * sqrt(rng.randf())
			var f: int = main if rng.randf() < 0.75 else rng.randi_range(0, Props.TREE_KINDS - 1)
			put.call(of_form.call(f), p, rng.randf() * TAU, rng.randf_range(0.8, 1.15), 0.12)
			# dark leafy cover in the tree's shade
			for u in rng.randi_range(1, 4):
				put.call("cover%d" % rng.randi_range(0, 5), p + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(1.0, 6.0), rng.randf() * TAU, rng.randf_range(0.7, 1.4), 0.05)
		for s in rng.randi_range(6, 20):
			var p := c + Vector2.from_angle(rng.randf() * TAU) * r * rng.randf_range(0.8, 1.4)
			put.call("shrub%d" % rng.randi_range(0, 4), p, rng.randf() * TAU, rng.randf_range(0.7, 1.3), 0.1)
	# woods, where the wood mask runs high: a tree every 10 m or so, cover beneath, out to 1.4 km; beyond that the
	# ground paints them as a canopy (so they cost nothing far off)
	ground_mat.set_shader_parameter("open_half", half_open)
	near_mat_ref.set_shader_parameter("open_half", half_open)
	if ground_mist:
		(ground_mist.material_override as ShaderMaterial).set_shader_parameter("open_half", half_open)
	if air_mist:
		(air_mist.material as ShaderMaterial).set_shader_parameter("open_half", half_open)
	var wood_reach := 900.0
	var step := 12.0
	var n := int(wood_reach / step)
	for ix in range(-n, n):
		for iz in range(-n, n):
			var p := Vector2((ix + rng.randf()) * step, (iz + rng.randf()) * step)
			if p.length() > wood_reach:
				continue
			var w := wood_at(p, half_open)
			if w < 0.05 or rng.randf() > w:
				continue
			var f: int = grove_forms[clampi(int(_sample(_si, p / 900.0) * 9.0) - 2, 0, grove_forms.size() - 1)] if rng.randf() < 0.7 else grove_forms[rng.randi_range(0, grove_forms.size() - 1)]
			put.call("wood" + of_form.call(f).substr(4), p, rng.randf() * TAU, rng.randf_range(0.8, 1.2), 0.12)
			if rng.randf() < 0.3:
				put.call("cover%d" % rng.randi_range(0, 5), p + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(1.0, 6.0), rng.randf() * TAU, rng.randf_range(0.8, 1.5), 0.05)
	# lone trees: 1.2 a square km
	for t in int(km2 * 1.2):
		var p := Vector2(rng.randf_range(-half, half), rng.randf_range(-half, half))
		# lone trees: windswept and dead ones stand alone more often than in groves
		var f: int = [Props.OAK, Props.SLENDER, Props.WINDSWEPT, Props.WINDSWEPT, Props.TWIN, Props.PINE, Props.DEAD][rng.randi_range(0, 6)]
		put.call(of_form.call(f), p, rng.randf() * TAU, rng.randf_range(0.85, 1.25), 0.12)
	# shrub patches: 6 a square km, 4 to 25 shrubs within 6 to 25 m
	for g in int(km2 * 16.0):
		var c := Vector2(rng.randf_range(-half, half), rng.randf_range(-half, half))
		var r := rng.randf_range(6.0, 25.0)
		for s in rng.randi_range(4, 25):
			var p := c + Vector2.from_angle(rng.randf() * TAU) * r * sqrt(rng.randf())
			if rng.randf() < 0.35:
				put.call("cover%d" % rng.randi_range(0, 5), p, rng.randf() * TAU, rng.randf_range(0.6, 1.3), 0.05)
			else:
				put.call("shrub%d" % rng.randi_range(0, 4), p, rng.randf() * TAU, rng.randf_range(0.6, 1.3), 0.1)
	# rock outcrops: 1.5 a square km, a boulder or two with smaller stones round them
	for g in int(km2 * 1.5):
		var c := Vector2(rng.randf_range(-half, half), rng.randf_range(-half, half))
		# one outcrop in four is a great mass of rock, 4 to 8 m high, with the rest broken round it
		var mass := rng.randf() < 0.25
		if mass:
			put.call("rock7", c, rng.randf() * TAU, rng.randf_range(0.7, 1.3), 0.8)
			for s in rng.randi_range(1, 3):
				put.call("rock6", c + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(5.0, 10.0), rng.randf() * TAU, rng.randf_range(0.7, 1.2), 0.5)
		for s in rng.randi_range(3, 12):
			var p := c + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, 16.0 if mass else 9.0) * sqrt(rng.randf())
			var big := rng.randf() < 0.25
			put.call("rock%d" % (rng.randi_range(3, 5) if big else rng.randi_range(0, 2)), p, rng.randf() * TAU, rng.randf_range(0.7, 1.3), 0.2)
	print("trees built and things placed in ", Time.get_ticks_msec() - t0, " ms")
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
		var reach: float = {"tree": 6000.0, "wood": WOOD_REACH, "shrub": 800.0, "cover": 600.0, "rock": 900.0}[kind]
		if k in ["rock4", "rock5", "rock6", "rock7"]:
			reach = 3000.0
		# trees: the full tree near, its plain far version beyond 350 m
		var near_end := NEAR_END if kind in ["tree", "wood"] else reach
		var skip := OS.get_environment("PAINT_SKIP")
		if skip != "" and (kind in skip.split(",") or (kind == "tree" and "far" in skip.split(",") and false)):
			continue
		for key in groups:
			var g: Array = groups[key]
			if kind in ["tree", "wood"] and not ("far" in skip.split(",")):
				var fm := MultiMesh.new()
				fm.transform_format = MultiMesh.TRANSFORM_3D
				fm.mesh = far_meshes[k]
				fm.instance_count = g.size()
				for i in g.size():
					fm.set_instance_transform(i, g[i])
				var fi := MultiMeshInstance3D.new()
				fi.multimesh = fm
				fi.material_override = mat
				fi.extra_cull_margin = 8.0
				fi.visibility_range_begin = near_end
				fi.visibility_range_begin_margin = 30.0
				fi.visibility_range_end = reach
				fi.visibility_range_end_margin = reach * 0.1
				fi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
				fi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(fi)
		# the full versions in small squares (150 m for trees, 250 m for the rest): a square is drawn in full only
		# when it is near and in view, so the power goes to what is looked at
		var fine := 150.0 if kind in ["tree", "wood"] else 250.0
		var near_groups := {}
		for t in list:
			var nk := Vector2i(floori(t.origin.x / fine), floori(t.origin.z / fine))
			if not near_groups.has(nk):
				near_groups[nk] = []
			near_groups[nk].append(t)
		for nk in near_groups:
			var g: Array = near_groups[nk]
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
			mi.visibility_range_end = near_end
			mi.visibility_range_end_margin = 30.0 if kind in ["tree", "wood"] else reach * 0.1
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if kind in ["tree", "wood"] or k in ["rock4", "rock5", "rock6", "rock7"] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
			var caster: GeometryInstance3D = mi
			if kind in ["tree", "wood"] and not OS.get_environment("PAINT_SKIP").contains("bigcast"):
				# (17 Dec 2026) the shadow is cast by the tree's light version, drawn into the shadow only: the full tree
				# in four shadow layers cost 6.8 ms of a 13 ms frame in the thickest wood; the dappled shade stays
				var sm := MultiMesh.new()
				sm.transform_format = MultiMesh.TRANSFORM_3D
				sm.mesh = far_meshes[k]
				sm.instance_count = g.size()
				for i in g.size():
					sm.set_instance_transform(i, g[i])
				var si := MultiMeshInstance3D.new()
				si.multimesh = sm
				si.material_override = mat
				si.extra_cull_margin = 8.0
				si.visibility_range_end = near_end
				si.visibility_range_end_margin = 30.0
				si.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
				add_child(si)
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				caster = si
			if caster.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				shadow_tiles.append([caster, (Vector2(nk) + Vector2(0.5, 0.5)) * fine, fine, caster.cast_shadow])
	counts["giants"] = giants
	counts["groves"] = groves
	return counts


## The colour grade, made here instead of downloaded: a 3D table that pushes the darks toward deep teal and
## the lights toward amber gold, the split both reference paintings are built on. One cheap pass at the end.
static func teal_gold_grade() -> ImageTexture3D:
	const N := 17
	var teal := Vector3(-0.05, 0.0, 0.07)
	var gold := Vector3(0.06, 0.03, -0.06)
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


## For pictures: how stepped the land is here (0 smooth swells, 1 tiers), and how high the great heights rise.
func stepped_at(p: Vector2) -> float:
	height_at(p)
	var turn_a := Transform2D(Vector2(0.8, 0.6), Vector2(-0.6, 0.8), Vector2.ZERO)
	return smoothstep(0.50, 0.58, _sample(_si, turn_a.basis_xform(p) / 7000.0 + Vector2(0.13, 0.13)))


func great_at(p: Vector2) -> float:
	height_at(p)
	var turn_b := Transform2D(Vector2(0.28, 0.96), Vector2(-0.96, 0.28), Vector2.ZERO)
	var g := _sample(_bi, turn_b.basis_xform(p) / 11000.0 + Vector2(0.61, 0.61))
	return smoothstep(0.58, 0.78, g) * 140.0 * smoothstep(3500.0, 6000.0, p.length())


## How much woodland is here (0 to 1): the same as the ground's painted canopy, so the near trees stand where
## the far canopy is drawn.
func wood_at(p: Vector2, open_half: Vector2) -> float:
	height_at(p)
	var turn_b := Transform2D(Vector2(0.28, 0.96), Vector2(-0.96, 0.28), Vector2.ZERO)
	var w := smoothstep(0.54, 0.64, _sample(_si, turn_b.basis_xform(p) / 3200.0 + Vector2(0.71, 0.71)))
	var o := Vector2(absf(p.x), absf(p.y)) - open_half - Vector2(150.0, 150.0)
	return w * smoothstep(0.0, 150.0, maxf(o.x, o.y))


## The Earth's curve is measured from the eye: each frame every shader is told where the eye is.
func _process(_delta: float) -> void:
	_poll_tufts()
	var cam := get_viewport().get_camera_3d()
	if cam:
		RenderingServer.global_shader_parameter_set("eye_pos", cam.global_position)
		var ep := Vector2(cam.global_position.x, cam.global_position.z)
		if _bake_step < 0 and ep.distance_to(near_centre) > 500.0:
			bake_heights(ep)
		_bake_on()
		# the ground mist follows the eye, a whole step of its points at a time so it never swims
		if ground_mist:
			ground_mist.global_position = Vector3(snappedf(cam.global_position.x, 15.0), 0.0, snappedf(cam.global_position.z, 15.0))
		# the low mist is kept round what is looked at: the eye itself, or the ground in the middle of the views
		# from above (look_point, set by whoever moves those cameras)
		if air_mist:
			air_mist.global_position = look_point if look_point != Vector3.INF else cam.global_position
		_cull_shadow_casters(cam)


## For measuring: the wind stilled on everything (PAINT_SKIP containing "wind").
func still_wind() -> void:
	for n in find_children("*", "GeometryInstance3D", true, false):
		var m = (n as GeometryInstance3D).material_override
		if m is ShaderMaterial:
			(m as ShaderMaterial).set_shader_parameter("wind", 0.0)


## The land's height, drawn once by the GPU into two textures that every shader reads (one or two lookups instead
## of ten): a fine one 6 km across round the eye (1.5 m a texel), drawn again when the eye has gone 1 km, and a
## coarse one over the whole 40 km (10 m a texel). Same heights as the shaders' own sum, to a fraction of a mm.
const NEAR_BAKE := 6144.0
const FAR_BAKE := 40960.0
const BAKE_TEXELS := 4096
var _bake_near: SubViewport
var _bake_far: SubViewport
var near_centre := Vector2(1e9, 1e9)
var _bake_back: SubViewport
var _bake_step := -1
var _bake_rect := Vector4()
var _bake_centre := Vector2.ZERO
const BAKE_STRIPS := 32


func bake_heights(centre: Vector2) -> void:
	if _bake_far == null:
		var fr := Vector4(-FAR_BAKE * 0.5, -FAR_BAKE * 0.5, FAR_BAKE, 0.0)
		_bake_far = _bake_view(fr)
		RenderingServer.global_shader_parameter_set("h_far", _bake_far.get_texture())
		RenderingServer.global_shader_parameter_set("h_far_rect", fr)
	# the corner on whole texels, so the land never shifts as the bake moves
	var texel := NEAR_BAKE / BAKE_TEXELS
	var corner := ((centre - Vector2(NEAR_BAKE, NEAR_BAKE) * 0.5) / texel).round() * texel
	var nr := Vector4(corner.x, corner.y, NEAR_BAKE, 0.0)
	if _bake_near == null:
		# the world opening: drawn whole, at once; and a second copy to draw the next ones into
		_bake_near = _bake_view(nr)
		_bake_back = _bake_view(nr)
		RenderingServer.global_shader_parameter_set("h_near", _bake_near.get_texture())
		RenderingServer.global_shader_parameter_set("h_near_rect", nr)
		RenderingServer.global_shader_parameter_set("h_baked", 0.0 if OS.get_environment("PAINT_SKIP").contains("bake") else 1.0)
		near_centre = centre
		return
	# (17 Dec 2026) the next is drawn into the second copy a strip a frame (BAKE_STRIPS of them), while the land
	# goes on reading the first; then the two change places. Drawn whole at once it held a frame 25 ms.
	_bake_rect = nr
	_bake_centre = centre
	_bake_step = 0
	var m := (_bake_back.get_child(0) as ColorRect).material as ShaderMaterial
	m.set_shader_parameter("rect", nr)
	_bake_back.render_target_clear_mode = SubViewport.CLEAR_MODE_NEVER


## (each frame) the next strip of the copy being drawn; once all are drawn, it is the one the land reads.
func _bake_on() -> void:
	if _bake_step < 0:
		return
	if _bake_step == BAKE_STRIPS:
		var t := _bake_near
		_bake_near = _bake_back
		_bake_back = t
		RenderingServer.global_shader_parameter_set("h_near", _bake_near.get_texture())
		RenderingServer.global_shader_parameter_set("h_near_rect", _bake_rect)
		near_centre = _bake_centre
		_bake_step = -1
		return
	var cr := _bake_back.get_child(0) as ColorRect
	var h := float(BAKE_TEXELS) / BAKE_STRIPS
	cr.position = Vector2(0.0, _bake_step * h)
	cr.size = Vector2(BAKE_TEXELS, h)
	_bake_back.render_target_update_mode = SubViewport.UPDATE_ONCE
	_bake_step += 1


func _bake_view(rect: Vector4) -> SubViewport:
	var vp := SubViewport.new()
	vp.size = Vector2i(BAKE_TEXELS, BAKE_TEXELS)
	vp.use_hdr_2d = true
	vp.disable_3d = true
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/paint/bake_height.gdshader")
	for u in ground_mat.shader.get_shader_uniform_list():
		var val = ground_mat.get_shader_parameter(u["name"])
		if val != null:
			mat.set_shader_parameter(u["name"], val)
	mat.set_shader_parameter("rect", rect)
	var cr := ColorRect.new()
	cr.size = Vector2(BAKE_TEXELS, BAKE_TEXELS)
	cr.material = mat
	vp.add_child(cr)
	add_child(vp)
	return vp


## For checking: the baked height at a spot, read back from the near texture (slow; tests only).
func baked_height_at(p: Vector2, img: Image) -> float:
	var texel := NEAR_BAKE / BAKE_TEXELS
	var corner := ((near_centre - Vector2(NEAR_BAKE, NEAR_BAKE) * 0.5) / texel).round() * texel
	var f := (p - corner) / texel - Vector2(0.5, 0.5)
	var i := Vector2i(floori(f.x), floori(f.y))
	var t := f - Vector2(i)
	var c00 := img.get_pixel(i.x, i.y)
	var c10 := img.get_pixel(i.x + 1, i.y)
	var c01 := img.get_pixel(i.x, i.y + 1)
	var c11 := img.get_pixel(i.x + 1, i.y + 1)
	var h00 := c00.r + c00.g
	var h10 := c10.r + c10.g
	var h01 := c01.r + c01.g
	var h11 := c11.r + c11.g
	return lerpf(lerpf(h00, h10, t.x), lerpf(h01, h11, t.x), t.y)


## The sun's shadows reach 120 m from the eye. A square of trees whose shadow cannot fall inside that is left out
## of the shadow drawing: its shadow would never be drawn anyway, so the picture is the same, only cheaper. With
## the sun low, a square far off toward the sun still throws its shadow in, so the test follows the shadow's line.
const TALLEST := 50.0         # m: the tallest thing that casts a shadow (the giant trees, with room)
func _cull_shadow_casters(cam: Camera3D) -> void:
	if not sun.shadow_enabled or shadow_tiles.is_empty() or OS.get_environment("PAINT_SKIP").contains("allcast"):
		return
	var e := cam.global_position
	if e.distance_to(_shadow_eye) < 8.0 and absf(shadow_reach - _shadow_r) < 10.0:
		return
	_shadow_eye = e
	_shadow_r = shadow_reach
	var eye := Vector2(e.x, e.z)
	var above := e.y - height_at(eye)
	var to_sun := sun.global_basis.z
	var flat := Vector2(-to_sun.x, -to_sun.z).normalized()           # the way shadows fall
	var long := TALLEST / maxf(to_sun.y, 0.05)                       # how far they fall
	for t in shadow_tiles:
		var mi: MultiMeshInstance3D = t[0]
		var c: Vector2 = t[1]
		var half: float = t[2] * 0.75
		var on := false
		if above < shadow_reach:
			# the nearest point to the eye on the shadow's line from the square's middle
			var along := clampf((eye - c).dot(flat), 0.0, long)
			on = (c + flat * along).distance_to(eye) < shadow_reach + half
		var mode: int = t[3] if t.size() > 3 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mi.cast_shadow = mode if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## The time of day (decided 17 Dec 2026, Game Design 4.8.5): the sun crosses the sky from the east at 6 to the
## west at 18, as high as 70 degrees at noon (a summer's day in the Yarmouk country, about 33 degrees north);
## at night the same light is the moon's, pale blue and dim, so there is always one light and one set of shadows.
## Low suns throw long shadows, but faint and blue with the sky's light, never black.
func set_hour(h: float) -> void:
	hour = fposmod(h, 24.0)
	var day_t := (hour - 6.0) / 12.0                        # 0 at sunrise, 1 at sunset
	var sun_up := sin(PI * day_t) * 70.0                    # degrees above the horizon (below it at night)
	var is_day := sun_up > -2.0
	var elev: float
	var az: float                                            # degrees from north, clockwise
	if is_day:
		elev = maxf(sun_up, 2.0)
		az = 90.0 + clampf(day_t, 0.0, 1.0) * 180.0
	else:
		# the moon: up through the night, highest (45 degrees) at midnight, from the east-south-east
		var night_t := fposmod(hour - 18.0, 24.0) / 12.0
		elev = maxf(sin(PI * night_t) * 45.0, 4.0)
		az = 110.0 + night_t * 140.0
	var e := deg_to_rad(elev)
	var a := deg_to_rad(az)
	var to_light := Vector3(sin(a) * cos(e), sin(e), -cos(a) * cos(e))
	var up := Vector3.UP if absf(to_light.y) < 0.99 else Vector3.FORWARD
	sun.global_basis = Basis.looking_at(-to_light, up)
	# how far into dusk and night, each from 0 to 1
	var dusk := 1.0 - smoothstep(4.0, 20.0, absf(sun_up)) if sun_up > -8.0 else 0.0
	var night := 1.0 - smoothstep(-8.0, 0.0, sun_up)
	var low := 1.0 - smoothstep(6.0, 40.0, elev)
	var sun_c := Color(1.0, 0.95, 0.86).lerp(Color(1.0, 0.70, 0.40), low)
	sun.light_color = sun_c.lerp(Color(0.55, 0.68, 1.0), night)
	sun.light_energy = lerpf(lerpf(1.15, 0.85, low), 0.16, night)
	# the long shadows of a low sun are filled by the sky: faint, and blue from the fill below
	sun.shadow_opacity = lerpf(lerpf(0.85, 0.5, low), 0.6, night)
	env.ambient_light_color = Color(0.118, 0.420, 0.482).lerp(Color(0.10, 0.16, 0.32), night)
	env.ambient_light_energy = lerpf(lerpf(0.26, 0.32, low), 0.18, night)
	env.fog_light_color = Color(0.52, 0.66, 0.64).lerp(Color(0.80, 0.62, 0.50), dusk * 0.6).lerp(Color(0.06, 0.09, 0.15), night)
	env.tonemap_exposure = lerpf(0.8, 1.6, night)
	sky_material.set_shader_parameter("night", night)
	sky_material.set_shader_parameter("dusk", dusk * (1.0 - night))
	sky_material.set_shader_parameter("sun_col", Vector3(1.0, 0.86, 0.55).lerp(Vector3(0.75, 0.85, 1.0), night))
	# the mist has no lamp of its own: its glow takes the hour's light
	var tint := Vector3.ONE.lerp(Vector3(1.0, 0.80, 0.66), dusk * 0.7).lerp(Vector3(0.10, 0.14, 0.24), night)
	RenderingServer.global_shader_parameter_set("air_tint", tint)


## Trees are drawn full or as their far version by how big they are on the screen, not how far off: in the game's
## flat cameras distance means nothing, and a tree 40 pixels tall gains nothing from every leaf clump. Godot picks
## between the two inside one mesh (its "LOD"), by the screen: below FAR_BELOW pixels a metre the far version.
## Past NEAR_END from the eye the trees are drawn from the far version alone, in big squares, for fewer calls.
const FAR_BELOW := 3.5       # pixels a metre (the game's zoom): below it, the far version
const NEAR_END := 700.0
func _with_far(full: ArrayMesh, far: ArrayMesh) -> ArrayMesh:
	var a := full.surface_get_arrays(0)
	var b := far.surface_get_arrays(0)
	var n := (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	for k in Mesh.ARRAY_MAX:
		if a[k] == null or k == Mesh.ARRAY_INDEX:
			continue
		var joined = a[k].duplicate()
		joined.append_array(b[k])
		out[k] = joined
	out[Mesh.ARRAY_INDEX] = a[Mesh.ARRAY_INDEX]
	var far_idx := PackedInt32Array()
	for i in (b[Mesh.ARRAY_INDEX] as PackedInt32Array):
		far_idx.append(i + n)
	# the far version stands in when one metre is under FAR_BELOW pixels: Godot swaps a level in where its
	# error, in metres, would cover less than one pixel, so the error is set to make that happen at this zoom
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out, [], {1.0 / FAR_BELOW: far_idx})
	m.surface_set_material(0, full.surface_get_material(0))
	return m


## The tufts, square by square (17 Dec 2026). Each square of land gets its tufts from its own place and the seed,
## so they are the same every time it is worked out, and do not jump as the view moves.
const TUFT_CELL := 24.0
var _tuft_cells := {}            # Vector2i -> PackedFloat32Array (the MultiMesh's numbers for its tufts)
var _tuft_done := {}             # worked out on the other thread, not yet taken
var _tuft_lock := Mutex.new()
var _tuft_task := -1
var _tuft_centre := Vector2.ZERO


func _cells_round(centre: Vector2) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var r := int(ceil(GRASS_RADIUS / TUFT_CELL))
	var c := Vector2i(floori(centre.x / TUFT_CELL), floori(centre.y / TUFT_CELL))
	for i in range(-r, r + 1):
		for j in range(-r, r + 1):
			var key := c + Vector2i(i, j)
			var mid := (Vector2(key) + Vector2(0.5, 0.5)) * TUFT_CELL
			if mid.distance_to(centre) < GRASS_RADIUS + TUFT_CELL * 0.71:
				out.append(key)
	return out


## (may run on the other thread: touches nothing but its own things, rock_spots read only, and _tuft_done locked)
func _work_cells(keys: Array[Vector2i]) -> void:
	var clumps := FastNoiseLite.new()
	clumps.seed = seed_value * 31
	clumps.frequency = 1.0 / 9.0
	clumps.fractal_octaves = 2
	var n := int(round(TUFT_CELL / GRASS_STEP))
	for key in keys:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([seed_value, key.x, key.y])
		var buf := PackedFloat32Array()
		var corner := Vector2(key) * TUFT_CELL
		# grass as the paintings show it: not a carpet, but tufts gathered in clumps and round the feet of rocks,
		# tall and spiky, with bare painted ground between
		for i in n:
			for j in n:
				var w := corner + (Vector2(i, j) + Vector2(0.5, 0.5)) * GRASS_STEP + Vector2(rng.randf_range(-0.2, 0.2), rng.randf_range(-0.2, 0.2))
				var c := clumps.get_noise_2d(w.x, w.y)
				# single strands: only a few poking out of the soft grass here and there
				var keep := smoothstep(0.3, 0.6, c) * 0.22 + 0.015
				var tall := 0.7 + smoothstep(0.1, 0.5, c) * 0.9
				if rng.randf() > keep:
					continue
				_put(buf, w, rng.randf_range(0.6, 1.1) * tall, rng.randf_range(0.0, TAU))
		# a thick ring of tall tufts round the foot of each rock standing in this square
		for r in rock_spots:
			if floori(r.x / TUFT_CELL) != key.x or floori(r.y / TUFT_CELL) != key.y:
				continue
			var foot := r.z * 0.55
			for k in int(12.0 + r.z * 14.0):
				var w := Vector2(r.x, r.y) + Vector2.from_angle(rng.randf() * TAU) * (foot + absf(rng.randfn(0.0, 0.6 + r.z * 0.3)))
				_put(buf, w, rng.randf_range(1.0, 1.9), rng.randf() * TAU)
		_tuft_lock.lock()
		_tuft_done[key] = buf
		_tuft_lock.unlock()


static func _put(buf: PackedFloat32Array, w: Vector2, sz: float, turn: float) -> void:
	var b := Basis(Vector3.UP, turn).scaled(Vector3(sz * 0.8, sz, sz * 0.8))
	buf.append_array([b.x.x, b.y.x, b.z.x, w.x, b.x.y, b.y.y, b.z.y, 0.0, b.x.z, b.y.z, b.z.z, w.y])


func _take_done() -> void:
	_tuft_lock.lock()
	for key in _tuft_done:
		_tuft_cells[key] = _tuft_done[key]
	_tuft_done.clear()
	_tuft_lock.unlock()


func _show_tufts(want: Array[Vector2i]) -> void:
	var buf := PackedFloat32Array()
	for key in want:
		buf.append_array(_tuft_cells[key])
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _card
	mm.instance_count = buf.size() / 12
	mm.buffer = buf
	grass.multimesh = mm
	# squares far behind are let go
	if _tuft_cells.size() > want.size() * 4:
		for key in _tuft_cells.keys():
			if (Vector2(key) * TUFT_CELL).distance_to(_tuft_centre) > GRASS_RADIUS * 3.0:
				_tuft_cells.erase(key)


## (each frame) tufts worked out on the other thread are put in once they are all done
func _poll_tufts() -> void:
	if _tuft_task < 0 or not WorkerThreadPool.is_task_completed(_tuft_task):
		return
	WorkerThreadPool.wait_for_task_completion(_tuft_task)
	_tuft_task = -1
	_take_done()
	var want := _cells_round(_tuft_centre)
	for key in want:
		if not _tuft_cells.has(key):
			grass_at(_tuft_centre)   # (the view moved on meanwhile: the rest now)
			return
	var t0 := Time.get_ticks_usec()
	_show_tufts(want)
	if OS.get_environment("GRASS_TIME") != "":
		print("tufts shown in %.1f ms (%d)" % [(Time.get_ticks_usec() - t0) / 1000.0, grass.multimesh.instance_count])
