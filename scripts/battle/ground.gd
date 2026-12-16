extends Node2D
## Draws the land square by square (the battlefield's 2 km chunks) around the camera:
## the textured ground underneath with each square's hill light, woods and river banks,
## and the woods and trees on top (above the river). Squares are made when they first come
## into view, nearest the middle of the screen first, a few each frame so nothing stutters,
## and are kept once made. Underneath everything a plain sheet of the same ground covers any
## square not made yet, so the land never has holes.
## Add it as a child of the battlefield; call reset() after the battlefield generates.

const SHADER = preload("res://shaders/ground.gdshader")
const TILES := "res://assets/ground/rd/"   # rubberduck's grassland tiles, 16 to a sheet (tools/make_rd_ground.gd)
const DATA_STEP := 40.0     # metres per pixel of a square's terrain data (smoothed when drawn)
const DRAW_TREES := false   # no trees or woods on the field (Game Design 4.8.5)
const BUDGET_MS := 6.0      # time per frame spent making new squares

var field
var _textures := {}         # the shared textures, set on every square's material
var _done := {}             # chunk -> true once made
var _base: Node2D           # the plain sheet underneath
var _woods: Node2D          # trees layer, drawn above the battlefield's river


class Sheet extends Node2D:
	var rect: Rect2
	func _draw() -> void:
		draw_rect(rect, Color.WHITE)

## One square's woods: real trees (rubberduck's oaks, CC0: assets/trees), real sizes,
## thousands to a wood (battlefield.trees_of), only where the wood's ragged edge allows
## (battlefield.in_wood) and thinning out at the edge. Drawn as two instanced batches per
## square, each one call: soft shadows on the ground, then the trees, the lower ones in front.
## Made the first time the camera comes close enough to see them.
class Woods extends Node2D:
	const ATLAS = preload("res://assets/trees/oaks.png")
	const TREE_SHADER = preload("res://shaders/trees.gdshader")
	const KINDS := 40   # trees on the sheet (10 x 4)
	var forests: Array
	var area: Rect2
	var field
	var made := false
	var trees_node: MultiMeshInstance2D   # null until made (or if no tree fits)
	var shadows_node: MultiMeshInstance2D

	## The trees: made the first time they are wanted.
	func make_trees() -> void:
		made = true
		var keep: Array = []   # [x, y, crown radius, kind]
		for f in forests:
			var inner := [f[0], float(f[1]) * 0.86]
			var all: PackedFloat32Array = field.trees_of(f)
			for i in all.size() / 3:
				var p := Vector2(all[i * 3], all[i * 3 + 1])
				if not field.in_wood(f, p):
					continue
				var h := fposmod(p.x * 0.1373 + p.y * 0.0719, 1.0)
				if not field.in_wood(inner, p) and h > 0.45:
					continue   # the edge of the wood: fewer trees
				keep.append([p.x, p.y, all[i * 3 + 2], int(fposmod(p.x * 0.731 + p.y * 1.917, 1.0) * KINDS) % KINDS])
		if keep.is_empty():
			return
		keep.sort_custom(func(a: Array, b: Array) -> bool: return a[1] < b[1])   # further back first
		var n := keep.size()
		var trees := _multimesh(n, _quad(), true)
		var shadows := _multimesh(n, _shadow(), false)
		var tb := PackedFloat32Array(); tb.resize(n * 16)
		var sb := PackedFloat32Array(); sb.resize(n * 12)
		for i in n:
			var t: Array = keep[i]
			var r: float = t[2]
			var shade := 0.86 + 0.24 * fposmod(t[0] * 0.211 + t[1] * 0.057, 1.0)
			var o := i * 16
			tb[o] = r; tb[o + 3] = t[0]; tb[o + 5] = r; tb[o + 7] = t[1]
			tb[o + 8] = shade; tb[o + 9] = shade; tb[o + 10] = shade; tb[o + 11] = 1.0
			tb[o + 12] = float(t[3])
			o = i * 12
			sb[o] = r; sb[o + 3] = t[0]; sb[o + 5] = r; sb[o + 7] = t[1]
			sb[o + 8] = 1.0; sb[o + 9] = 1.0; sb[o + 10] = 1.0; sb[o + 11] = 1.0
		trees.buffer = tb
		shadows.buffer = sb
		shadows_node = MultiMeshInstance2D.new()
		shadows_node.multimesh = shadows
		add_child(shadows_node)
		trees_node = MultiMeshInstance2D.new()
		trees_node.multimesh = trees
		trees_node.texture = _mipmapped(ATLAS)
		trees_node.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		var mat := tree_material()
		trees_node.material = mat
		add_child(trees_node)

	static var _mipped := {}
	## A picture with its smaller copies made, so it stays clean when seen small.
	static func _mipmapped(t: Texture2D) -> Texture2D:
		if not _mipped.has(t):
			var img := t.get_image()
			if img.is_compressed():
				img.decompress()
			img.fix_alpha_edges()   # the see-through pixels take their neighbours' colour: no dark fringe when shrunk
			img.generate_mipmaps()
			_mipped[t] = ImageTexture.create_from_image(img)
		return _mipped[t]

	static var _mat: ShaderMaterial
	## One material for every tree, so tilting the camera stands them all up at once.
	static func tree_material() -> ShaderMaterial:
		if _mat == null:
			_mat = ShaderMaterial.new()
			_mat.shader = TREE_SHADER
		return _mat

	func set_shown(on: bool) -> void:
		if trees_node != null:
			trees_node.visible = on
			shadows_node.visible = on

	static func _multimesh(n: int, mesh: Mesh, custom: bool) -> MultiMesh:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_2D
		mm.use_colors = true
		mm.use_custom_data = custom
		mm.mesh = mesh
		mm.instance_count = n
		return mm

	static var _quad_mesh: ArrayMesh
	## One tree for a crown of radius 1 m: the picture is 2.5 wide and 3.75 high, placed so
	## the middle of the crown is on the tree's spot and the trunk stands below it.
	static func _quad() -> ArrayMesh:
		if _quad_mesh == null:
			var a := Vector2(-1.25, -1.4)
			var b := Vector2(1.25, 2.35)
			var v := PackedVector2Array([a, Vector2(b.x, a.y), b, a, b, Vector2(a.x, b.y)])
			var uv := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)])
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = v
			arrays[Mesh.ARRAY_TEX_UV] = uv
			_quad_mesh = ArrayMesh.new()
			_quad_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return _quad_mesh

	static var _shadow_mesh: ArrayMesh
	## The shade a tree casts (sun from the upper left): a soft dark patch below and right of
	## the trunk, darkest in the middle.
	static func _shadow() -> ArrayMesh:
		if _shadow_mesh == null:
			var verts := PackedVector2Array()
			var cols := PackedColorArray()
			var c := Vector2(0.9, 2.0)
			var seg := 16
			for i in seg:
				var p0 := c + Vector2.from_angle(TAU * i / seg) * Vector2(1.5, 0.8)
				var p1 := c + Vector2.from_angle(TAU * (i + 1) / seg) * Vector2(1.5, 0.8)
				verts.append(c); verts.append(p0); verts.append(p1)
				cols.append(Color(0.05, 0.06, 0.02, 0.38)); cols.append(Color(0.05, 0.06, 0.02, 0.0)); cols.append(Color(0.05, 0.06, 0.02, 0.0))
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = verts
			arrays[Mesh.ARRAY_COLOR] = cols
			_shadow_mesh = ArrayMesh.new()
			_shadow_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return _shadow_mesh


## One square of the battle area dressed with what grows and lies on it (assets/scatter,
## rubberduck's grassland sheet, CC0): patches of scrub where bushes cluster, grass tufts
## thick in some places and thin in others, loose stones and here and there an outcrop of
## rocks, and lone oaks and small groups of them out on the open ground. Nothing in the woods
## (they have their own trees) or in the river. Only the battle area for now: the land there
## is made beautiful first, then spread. Made, like a wood's trees, when first in view.
class Scatter extends Node2D:
	const PROPS = preload("res://assets/scatter/props.png")
	const PROPS_GRID := Vector2(12, 7)
	const ROCKS = preload("res://assets/scatter/rocks.png")   # rock spires (tools/make_rock_atlas.gd)
	const ROCKS_GRID := Vector2(4, 4)
	const PX_PER_M := 40.0       # the props' pictures: about 40 source pixels to a metre
	const BIG := 1.8             # bushes and rocks drawn larger than that: the broad clumps of the maquis
	const SMALL_ZOOM := 0.8      # tufts and pebbles only from this close (smaller than a pixel further out)
	var area: Rect2
	var field
	var made := false
	var big_node: MultiMeshInstance2D    # bushes, rocks
	var small_node: MultiMeshInstance2D  # tufts, pebbles
	var trees_node: MultiMeshInstance2D  # lone oaks
	var shadows_node: MultiMeshInstance2D
	var rocks_node: MultiMeshInstance2D   # rock spires

	static var _kinds: Array = []   # props.json
	static var _bushes: Array[int] = []
	static var _grass: Array[int] = []
	static var _pebbles: Array[int] = []
	static var _rocks: Array[int] = []

	static func _load_kinds() -> void:
		if not _kinds.is_empty():
			return
		_kinds = JSON.parse_string(FileAccess.get_file_as_string("res://assets/scatter/props.json"))
		for i in _kinds.size():
			var k: Dictionary = _kinds[i]
			if k["kind"] == "plant":
				# the sheet's grass clumps sit in cells 20 to 49; the other plants are bushes
				if i >= 20 and i <= 49:
					_grass.append(i)
				else:
					_bushes.append(i)
			elif k["kind"] == "stone":
				if float(k["size"]) >= 60.0:
					_rocks.append(i)
				else:
					_pebbles.append(i)

	static var _props_mat: ShaderMaterial
	static func props_material() -> ShaderMaterial:
		if _props_mat == null:
			_props_mat = ShaderMaterial.new()
			_props_mat.shader = Woods.TREE_SHADER
			_props_mat.set_shader_parameter("grid", PROPS_GRID)
			_props_mat.set_shader_parameter("base", 1.0)
			_props_mat.set_shader_parameter("dry", 0.68)
		return _props_mat

	func _ok(p: Vector2) -> bool:
		for r in field.clear_zones:
			if r.has_point(p):
				return false
		return area.has_point(p) and not field.woods_at(p) and field.water_at(p) == ""

	func make_trees() -> void:
		made = true
		_load_kinds()
		var g := RandomNumberGenerator.new()
		g.seed = hash([field._seed, area.position.x, area.position.y, "scatter"])
		var km2 := area.get_area() / 1.0e6
		var big: Array = []     # [x, y, half size, cell]
		var small: Array = []
		var oaks: Array = []    # [x, y, crown radius, kind]
		# scrub: about 12 patches to the square km, each 15 to 60 m across, 8 to 40 bushes
		for i in int(km2 * 12.0):
			var c := Vector2(g.randf_range(area.position.x, area.end.x), g.randf_range(area.position.y, area.end.y))
			var r := g.randf_range(15.0, 60.0)
			for j in g.randi_range(8, 40):
				var p := c + Vector2.from_angle(g.randf() * TAU) * r * sqrt(g.randf())
				if _ok(p):
					big.append(_item(p, _bushes, g, 0.8 * BIG, 1.3 * BIG))
			for j in g.randi_range(10, 40):   # grass grows thick round the scrub
				var p := c + Vector2.from_angle(g.randf() * TAU) * r * 1.4 * sqrt(g.randf())
				if _ok(p):
					small.append(_item(p, _grass, g, 0.7, 1.2))
		# lone bushes
		for i in int(km2 * 120.0):
			var p := Vector2(g.randf_range(area.position.x, area.end.x), g.randf_range(area.position.y, area.end.y))
			if _ok(p):
				big.append(_item(p, _bushes, g, 0.7 * BIG, 1.1 * BIG))
		# grass tufts all over, thicker where the noise says (one to every 300 m2 on average)
		for i in int(km2 * 3300.0):
			var p := Vector2(g.randf_range(area.position.x, area.end.x), g.randf_range(area.position.y, area.end.y))
			var thick := 0.5 + 0.5 * sin(p.x * 0.011 + sin(p.y * 0.007) * 2.0) * sin(p.y * 0.013 + 1.3)
			if g.randf() < thick and _ok(p):
				small.append(_item(p, _grass, g, 0.6, 1.1))
		# loose stones, and outcrops: a few rocks with pebbles round them
		for i in int(km2 * 400.0):
			var p := Vector2(g.randf_range(area.position.x, area.end.x), g.randf_range(area.position.y, area.end.y))
			if _ok(p):
				small.append(_item(p, _pebbles, g, 0.6, 1.2))
		for i in int(km2 * 6.0):
			var c := Vector2(g.randf_range(area.position.x, area.end.x), g.randf_range(area.position.y, area.end.y))
			for j in g.randi_range(2, 6):
				var p := c + Vector2(g.randf_range(-12, 12), g.randf_range(-8, 8))
				if _ok(p):
					big.append(_item(p, _rocks, g, 1.2 * BIG, 2.2 * BIG))
			for j in g.randi_range(6, 16):
				var p := c + Vector2(g.randf_range(-20, 20), g.randf_range(-14, 14))
				if _ok(p):
					small.append(_item(p, _pebbles, g, 0.8, 1.4))
		# Outcrops of dark basalt, as on the Yarmouk plateau: a few rock spires (1 to 5 m) in a
		# huddle with stones and pebbles round them, about 5 to the square km, and lone spires.
		var spires: Array = []
		for i in int(km2 * 5.0):
			var c := Vector2(g.randf_range(area.position.x, area.end.x), g.randf_range(area.position.y, area.end.y))
			for j in g.randi_range(1, 5):
				var p := c + Vector2(g.randf_range(-10, 10), g.randf_range(-7, 7))
				if _ok(p):
					spires.append(_spire(p, g))
			for j in g.randi_range(3, 8):
				var p := c + Vector2(g.randf_range(-14, 14), g.randf_range(-10, 10))
				if _ok(p):
					big.append(_item(p, _rocks, g, 1.0 * BIG, 1.8 * BIG))
			for j in g.randi_range(8, 20):
				var p := c + Vector2(g.randf_range(-22, 22), g.randf_range(-15, 15))
				if _ok(p):
					small.append(_item(p, _pebbles, g, 0.8, 1.4))
		for i in int(km2 * 4.0):
			var p := Vector2(g.randf_range(area.position.x, area.end.x), g.randf_range(area.position.y, area.end.y))
			if _ok(p):
				spires.append(_spire(p, g))
		rocks_node = _layer(spires, ROCKS, rocks_material())
		if rocks_node != null:
			add_child(rocks_node)
		# no oaks: no trees on the field (Game Design 4.8.5)
		km2 = 0.0
		for i in int(km2 * 5.0):
			var p := Vector2(g.randf_range(area.position.x, area.end.x), g.randf_range(area.position.y, area.end.y))
			if _ok(p):
				oaks.append(_oak(p, g))
		for i in int(km2 * 2.0):
			var c := Vector2(g.randf_range(area.position.x, area.end.x), g.randf_range(area.position.y, area.end.y))
			for j in g.randi_range(2, 6):
				var p := c + Vector2.from_angle(g.randf() * TAU) * g.randf_range(6.0, 30.0)
				if _ok(p):
					oaks.append(_oak(p, g))
		big_node = _layer(big, PROPS, props_material())
		small_node = _layer(small, PROPS, props_material())
		var tq := _layer_trees(oaks)
		shadows_node = tq[0]
		trees_node = tq[1]
		for n in [shadows_node, small_node, big_node, trees_node]:
			if n != null:
				add_child(n)

	func _item(p: Vector2, from: Array[int], g: RandomNumberGenerator, lo: float, hi: float) -> Array:
		var cell: int = from[g.randi() % from.size()]
		var half := float(_kinds[cell]["size"]) / PX_PER_M * 0.5 * g.randf_range(lo, hi)
		return [p.x, p.y, half, cell]

	## A rock spire: its picture's true size (about 2.5 m tall at 40 px a metre), larger or
	## smaller, darkened from the pack's red-brown to the grey-brown of weathered basalt.
	func _spire(p: Vector2, g: RandomNumberGenerator) -> Array:
		var u := g.randf()
		var half := 1.7 * (0.6 + 1.4 * u * u)
		var s := g.randf_range(0.78, 0.95)
		return [p.x, p.y, half, g.randi() % 16, Color(s, s * 0.97, s * 0.95)]

	static var _rocks_mat: ShaderMaterial
	static func rocks_material() -> ShaderMaterial:
		if _rocks_mat == null:
			_rocks_mat = ShaderMaterial.new()
			_rocks_mat.shader = Woods.TREE_SHADER
			_rocks_mat.set_shader_parameter("grid", ROCKS_GRID)
			_rocks_mat.set_shader_parameter("base", 1.0)
			_rocks_mat.set_shader_parameter("dry", 0.45)
		return _rocks_mat

	func _oak(p: Vector2, g: RandomNumberGenerator) -> Array:
		var u := g.randf()
		return [p.x, p.y, 3.0 + 5.0 * u * u, g.randi() % Woods.KINDS]   # lone oaks grow broad

	## A batch of pictures, standing on their spots (bottom middle of each picture), the
	## nearer ones in front.
	static func _layer(items: Array, tex: Texture2D, mat: ShaderMaterial) -> MultiMeshInstance2D:
		if items.is_empty():
			return null
		items.sort_custom(func(a: Array, b: Array) -> bool: return a[1] < b[1])
		var mm := Woods._multimesh(items.size(), _square(), true)
		var buf := PackedFloat32Array()
		buf.resize(items.size() * 16)
		for i in items.size():
			var t: Array = items[i]
			var o := i * 16
			buf[o] = t[2]; buf[o + 3] = t[0]; buf[o + 5] = t[2]; buf[o + 7] = t[1]
			var tint: Color = t[4] if t.size() > 4 else Color.WHITE   # (optional: a shade of its own)
			buf[o + 8] = tint.r; buf[o + 9] = tint.g; buf[o + 10] = tint.b; buf[o + 11] = 1.0
			buf[o + 12] = float(t[3])
		mm.buffer = buf
		var node := MultiMeshInstance2D.new()
		node.multimesh = mm
		node.texture = Woods._mipmapped(tex)
		node.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		node.material = mat
		return node

	## The lone oaks: drawn like a wood's trees, with their shade.
	static func _layer_trees(oaks: Array) -> Array:
		if oaks.is_empty():
			return [null, null]
		oaks.sort_custom(func(a: Array, b: Array) -> bool: return a[1] < b[1])
		var n := oaks.size()
		var trees := Woods._multimesh(n, Woods._quad(), true)
		var shadows := Woods._multimesh(n, Woods._shadow(), false)
		var tb := PackedFloat32Array(); tb.resize(n * 16)
		var sb := PackedFloat32Array(); sb.resize(n * 12)
		for i in n:
			var t: Array = oaks[i]
			var r: float = t[2]
			var o := i * 16
			tb[o] = r; tb[o + 3] = t[0]; tb[o + 5] = r; tb[o + 7] = t[1]
			tb[o + 8] = 1.0; tb[o + 9] = 1.0; tb[o + 10] = 1.0; tb[o + 11] = 1.0
			tb[o + 12] = float(t[3])
			o = i * 12
			sb[o] = r; sb[o + 3] = t[0]; sb[o + 5] = r; sb[o + 7] = t[1]
			sb[o + 8] = 1.0; sb[o + 9] = 1.0; sb[o + 10] = 1.0; sb[o + 11] = 1.0
		trees.buffer = tb
		shadows.buffer = sb
		var sn := MultiMeshInstance2D.new()
		sn.multimesh = shadows
		var tn := MultiMeshInstance2D.new()
		tn.multimesh = trees
		tn.texture = Woods._mipmapped(Woods.ATLAS)
		tn.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		tn.material = Woods.tree_material()
		return [sn, tn]

	static var _square_mesh: ArrayMesh
	## One prop, 2 x 2 for a half size of 1, standing on its spot (the bottom edge's middle).
	static func _square() -> ArrayMesh:
		if _square_mesh == null:
			var a := Vector2(-1, -1)
			var b := Vector2(1, 1)
			var v := PackedVector2Array([a, Vector2(b.x, a.y), b, a, b, Vector2(a.x, b.y)])
			var uv := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)])
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = v
			arrays[Mesh.ARRAY_TEX_UV] = uv
			_square_mesh = ArrayMesh.new()
			_square_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return _square_mesh

	func set_shown(_on: bool) -> void:
		if small_node != null:
			small_node.visible = get_viewport().get_canvas_transform().get_scale().x >= SMALL_ZOOM


## An army's camp behind its line (assets/camp, rubberduck's props and tents, CC0): a cluster
## of tents round a fire for every 60 m or so of the line, with cooking pots by the fires and
## lean-tos over the stores at the edges. Nothing in the woods or the river.
class Camp extends Node2D:
	## An army's camp at true size (Game Design 4.8.6): a tent for every 8 men, about 6 m
	## across. Not a grid: the army camps by its companies and clans, each in its own loose
	## quarter of 20 to 70 tents round an open hearth with its cookfires and pots, the tents
	## facing every way, a shelter or two with barrels and crates at the quarter's edge. The
	## quarters lie scattered over the ground behind the army with worn paths between them,
	## and a broad way runs from the front of the camp to the army.
	const SHEET = preload("res://assets/camp/camp.png")
	const GRID := Vector2(8, 5)
	const TENTS: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
	const SHELTERS: Array[int] = [12, 13, 14, 15]           # open awnings
	const STORES: Array[int] = [16, 17, 18, 19, 20, 21, 22, 23]   # awnings over barrels and crates
	const FIRES: Array[int] = [26, 27, 28, 29]         # with wood on them
	const ASH: Array[int] = [24, 25, 30, 31]           # cold hearths, bones
	const POTS: Array[int] = [32, 33, 36, 37]          # (34, 35 hold a purple brew)
	const MEN_PER_TENT := 8
	const GAP := 7.2      # least distance between two tents' middles
	var area := Rect2()
	var rect := Rect2()   # the ground the camp covers
	var made := true
	var field
	var fires: Array[Vector2] = []
	var _quarters: Array = []   # [centre, radius]
	var _paths: Array = []      # [from, to]

	static var _sizes: Array = []
	static var _mat: ShaderMaterial
	static func material() -> ShaderMaterial:
		if _mat == null:
			_mat = ShaderMaterial.new()
			_mat.shader = Woods.TREE_SHADER
			_mat.set_shader_parameter("grid", GRID)
			_mat.set_shader_parameter("base", 1.0)
			_mat.set_shader_parameter("dry", 0.1)
		return _mat

	## front: the middle of its front edge (towards the army); back: the way away from the
	## enemy; width: across; men: how many it shelters.
	func build(front: Vector2, back: Vector2, width: float, men: int, seed_value: int) -> void:
		if _sizes.is_empty():
			for e in JSON.parse_string(FileAccess.get_file_as_string("res://assets/camp/camp.json")):
				_sizes.append(float(e["size"]))
		var g := RandomNumberGenerator.new()
		g.seed = seed_value
		var along := back.orthogonal()
		var tents := ceili(float(men) / MEN_PER_TENT)
		# the quarters: their sizes first, then their places, spread over the ground with room between
		var sizes: Array[int] = []
		var left := tents
		while left > 0:
			var n := mini(left, g.randi_range(20, 70))
			sizes.append(n)
			left -= n
		var depth := 0.0
		var placed: Array = []   # [centre, radius]
		var total_area := 0.0
		for n in sizes:
			total_area += n * GAP * GAP * 1.25 + 300.0
		depth = maxf(120.0, total_area * 1.9 / width)
		for n in sizes:
			var r := sqrt((n * GAP * GAP * 1.25 + 300.0) / PI)
			var best := Vector2.ZERO
			var best_d := -INF
			# of a dozen tries, the spot furthest from the quarters already placed (so they spread
			# evenly but not in rows), within the camp's ground
			for t in 14:
				var x := g.randf_range(-width * 0.5 + r, width * 0.5 - r)
				var y := g.randf_range(r, depth - r)
				var c := front + along * x + back * y
				var d := INF
				for q in placed:
					d = minf(d, c.distance_to(q[0]) - q[1] - r)
				if d > best_d:
					best_d = d
					best = c
			placed.append([best, r])
		var items: Array = []
		for qi in placed.size():
			_quarter(items, placed[qi][0], placed[qi][1], sizes[qi], along, back, g)
		_quarters = placed
		# worn paths: each quarter to its nearest neighbour, and the front quarters to the army
		for q in placed:
			var near = null
			var nd := INF
			for o in placed:
				if o != q and q[0].distance_to(o[0]) < nd:
					nd = q[0].distance_to(o[0])
					near = o
			if near != null:
				_paths.append([q[0], near[0]])
			if (q[0] - front).dot(back) < depth * 0.35:
				_paths.append([q[0], front + along * (q[0] - front).dot(along) * 0.6 - back * 20.0])
		rect = Rect2(front, Vector2.ZERO)
		for it in items:
			rect = rect.expand(Vector2(it[0], it[1]))
		rect = rect.grow(8.0)
		area = rect.grow(200.0)
		var node := Scatter._layer(items, SHEET, material())
		if node != null:
			add_child(node)
		var smoke := Smoke.new()
		smoke.camp = self
		add_child(smoke)   # after the tents: it rises over them

	## One quarter: n tents scattered round an open hearth (no two closer than GAP), its
	## cookfires and pots in the middle, stores and shelters at its edge.
	func _quarter(items: Array, c: Vector2, r: float, n: int, along: Vector2, back: Vector2, g: RandomNumberGenerator) -> void:
		var hearth := 5.0 + sqrt(n) * 0.6
		var spots: Array[Vector2] = []
		var tries := 0
		var rr := r
		while spots.size() < n and tries < n * 60:
			tries += 1
			if tries % (n * 15) == 0:
				rr += 3.0   # crowded: the quarter spreads a little
			var a := g.randf() * TAU
			var d := sqrt(g.randf_range(pow(hearth / rr, 2.0), 1.0)) * rr
			var p := c + along * cos(a) * d * 1.15 + back * sin(a) * d * 0.9
			var ok := true
			for s in spots:
				if s.distance_squared_to(p) < GAP * GAP:
					ok = false
					break
			if ok:
				spots.append(p)
		for p in spots:
			_add(items, p, TENTS if g.randf() > 0.12 else SHELTERS, g, g.randf_range(0.92, 1.08), _tent_shade(g))
		# the hearth: one cookfire for every 15 tents or so, each with a pot on its tripod
		var nf := maxi(1, roundi(n / 15.0))
		for i in nf:
			var f := c + (Vector2.ZERO if i == 0 else Vector2.from_angle(TAU * i / nf + g.randf()) * hearth * 0.55)
			if _add(items, f, FIRES, g, 0.55, Color.WHITE):
				fires.append(f)
				_add(items, f + along * g.randf_range(-2.2, 2.2) + back * g.randf_range(1.4, 2.2), POTS, g, 0.5, Color.WHITE)
		if g.randf() < 0.5:
			_add(items, c + Vector2.from_angle(g.randf() * TAU) * hearth * 0.8, ASH, g, 0.5, Color.WHITE)
		# stores at the edge, on the side towards the army's back
		for i in g.randi_range(1, 3):
			var a := g.randf_range(-0.9, 0.9)
			_add(items, c + (back * cos(a) + along * sin(a)) * (rr + 4.0), STORES, g, 0.95, _tent_shade(g))

	## Tents are not all one hide: some sun-bleached pale, some darker, a few with a reddish dye.
	func _tent_shade(g: RandomNumberGenerator) -> Color:
		var u := g.randf()
		if u < 0.3:
			return Color(1.32, 1.27, 1.16)    # bleached linen
		if u < 0.45:
			return Color(1.2, 0.98, 0.86)     # dyed red-brown
		if u < 0.6:
			return Color(0.85, 0.82, 0.78)    # dark hide
		var s := g.randf_range(1.0, 1.18)
		return Color(s, s * 0.98, s * 0.94)

	func _add(items: Array, p: Vector2, from: Array[int], g: RandomNumberGenerator, scale: float, shade: Color) -> bool:
		if field != null and (field.woods_at(p) or field.water_at(p) != "" or not field.in_bounds(p)):
			return false
		var cell: int = from[g.randi() % from.size()]
		items.append([p.x, p.y, _sizes[cell] / Scatter.PX_PER_M * 0.5 * scale, cell, shade])
		return true

	# the trodden ground: each quarter worn bare round its hearth, worn paths between them
	func _draw() -> void:
		for q in _quarters:
			draw_circle(q[0], q[1] * 1.1, Color(0.45, 0.36, 0.22, 0.14))
			draw_circle(q[0], q[1] * 0.75, Color(0.45, 0.36, 0.22, 0.12))
			draw_circle(q[0], 6.0, Color(0.36, 0.28, 0.17, 0.25))
		for p in _paths:
			draw_line(p[0], p[1], Color(0.42, 0.33, 0.2, 0.2), 3.5)

	func make_trees() -> void:
		pass

	func set_shown(_on: bool) -> void:
		pass


## Cookfire smoke: from each fire a thin column of soft grey puffs rises and leans with the
## wind, thinning as it goes (about 25 m up). Seen from far it is a haze over the camp.
class Smoke extends Node2D:
	const WIND := Vector2(0.8, -0.25)   # drifts east, a little north
	static var _puff: Texture2D
	var camp

	func _ready() -> void:
		if _puff == null:
			var g := Gradient.new()
			g.set_color(0, Color(1, 1, 1, 1))
			g.set_color(1, Color(1, 1, 1, 0))
			g.add_point(0.5, Color(1, 1, 1, 0.45))
			var t := GradientTexture2D.new()
			t.gradient = g
			t.fill = GradientTexture2D.FILL_RADIAL
			t.fill_from = Vector2(0.5, 0.5)
			t.fill_to = Vector2(1.0, 0.5)
			t.width = 64
			t.height = 64
			_puff = t

	func _process(_delta: float) -> void:
		queue_redraw()

	func _draw() -> void:
		var ct := get_viewport().get_canvas_transform()
		var inv := ct.affine_inverse()
		var view := Rect2(inv * Vector2.ZERO, Vector2.ZERO).expand(inv * get_viewport().get_visible_rect().size).grow(60.0)
		if not view.intersects(camp.area):
			return
		var sc := ct.get_scale()
		var t := clampf(sc.y / maxf(sc.x, 0.0001), 0.05, 1.0)
		var up := Vector2(0, -maxf(sqrt(maxf(1.0 - t * t, 0.0)) / t, 0.8) * signf(ct.x.x))   # one metre up, on the ground's plane (down the map in the turned view)
		var now := Time.get_ticks_msec() / 1000.0
		var i := 0
		var lit := []   # the fires in view, for their flames after all the smoke (one batch each: frame rate)
		for f in camp.fires:
			i += 1
			if not view.has_point(f):
				continue
			lit.append([f, i])
			var seed := float(i) * 0.6180339
			var nk := 8 if sc.x >= 1.0 else 3   # from far the puffs are a haze: fewer, bigger (frame rate)
			for k in nk:
				var ph := fposmod(now / 16.0 + seed + float(k) / nk, 1.0)
				var h := ph * 36.0
				var p: Vector2 = f + up * h + WIND * ph * ph * 30.0 + Vector2(sin(now * 0.7 + seed * 9.0 + ph * 5.0), 0) * ph * 2.0
				var r := maxf(1.2 + ph * 8.0, (2.0 + ph * 6.0) / sc.x)   # never thinner than a few pixels: seen from far, a haze
				var a := sin(PI * minf(ph * 1.6, 1.0)) * (1.0 - ph) * (0.7 if nk == 8 else 1.0)
				var shade := 0.78 - ph * 0.08
				draw_texture_rect(_puff, Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), false, Color(shade, shade * 0.98, shade * 0.95, a))
		# the fires themselves: a flicker of flame (under a pixel from far: not drawn)
		if sc.x < 1.0:
			return
		for fi in lit:
			var fl := 0.75 + 0.25 * sin(now * 13.0 + float(fi[1]) * 0.6180339 * 20.0)
			draw_circle(fi[0] + up * 0.3, 0.45 * fl, Color(1.0, 0.55, 0.15, 0.85))


## The river's banks (rubberduck's props, CC0): the
## slopes down to the Yarmouk are stony (shaders/ground.gdshader), with a huddle of fallen
## basalt blocks here and there. No cliff walls: the pack draws them for another camera,
## and the banks are rough ground men can cross (Game Design 4.8.5). None at the fords.
class Gorge extends Node2D:
	var field
	var made := true         # (built whole at once; the woods' loop asks)
	var area := Rect2()

	func set_shown(_near: bool) -> void:
		pass

	func build() -> void:
		var r: PackedVector2Array = field.river
		if r.size() < 2:
			return
		var g := RandomNumberGenerator.new()
		g.seed = hash([field._seed, "gorge"])
		var span := Rect2(Vector2.ZERO, field.SIZE).grow(900.0)
		var items: Array = []
		Scatter._load_kinds()   # the boulders are the props sheet's big stones
		for i in r.size() - 1:
			var a := r[i]
			var b := r[i + 1]
			if not span.has_point(a):
				continue
			var dir := (b - a).normalized()
			var side_v := dir.orthogonal()
			var length := a.distance_to(b)
			for side: float in [-1.0, 1.0]:
				# now and then a huddle of fallen basalt blocks on the slope (2 to 5, about
				# one every 25 m along each bank), never a wall
				var t := g.randf_range(0.0, 30.0)
				while t < length:
					t += g.randf_range(14.0, 40.0)
					var along := a + dir * t
					if _near_ford(along, 90.0):
						continue
					var c := along + side_v * side * g.randf_range(33.0, 52.0)
					for j in g.randi_range(2, 5):
						var q := c + Vector2(g.randf_range(-5.0, 5.0), g.randf_range(-3.5, 3.5))
						var u := g.randf()
						var cell: int = Scatter._rocks[g.randi() % Scatter._rocks.size()]
						var hs := float(Scatter._kinds[cell]["size"]) / Scatter.PX_PER_M * 0.5 * Scatter.BIG * (1.0 + 1.3 * u * u)
						var ps := g.randf_range(0.7, 0.9)
						items.append([q.x, q.y, hs * (1.0 if g.randf() < 0.5 else -1.0), cell, Color(ps, ps * 0.96, ps * 0.93), hs, 0])
		if items.is_empty():
			return
		items.sort_custom(func(x: Array, y: Array) -> bool: return x[1] < y[1])
		# in stretches of 400 m, so only the stretches on screen are drawn
		var groups := {}
		for it: Array in items:
			var key := Vector2i(floori(float(it[1]) / 400.0), 0)
			if not groups.has(key):
				groups[key] = []
			groups[key].append(it)
		var tex := Woods._mipmapped(Scatter.PROPS)
		for key: Vector2i in groups:
			var part: Array = groups[key]
			var mm := Woods._multimesh(part.size(), Scatter._square(), true)
			var buf := PackedFloat32Array()
			buf.resize(part.size() * 16)
			for i in part.size():
				var it: Array = part[i]
				var o := i * 16
				buf[o] = it[2]; buf[o + 3] = it[0]; buf[o + 5] = it[5]; buf[o + 7] = it[1]
				var c: Color = it[4]
				buf[o + 8] = c.r; buf[o + 9] = c.g; buf[o + 10] = c.b; buf[o + 11] = 1.0
				buf[o + 12] = float(it[3])
			mm.buffer = buf
			var node := MultiMeshInstance2D.new()
			node.multimesh = mm
			node.texture = tex
			node.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			node.material = Scatter.props_material()
			add_child(node)
			var box := Rect2(Vector2(part[0][0], part[0][1]), Vector2.ZERO)
			for it: Array in part:
				box = box.expand(Vector2(it[0], it[1]))
			_parts.append([node, box.grow(12.0), key.y == 1])   # key.y 1: drawn only from close   # (blocks stand up to ~12 m tall)

	# Each stretch drawn only while on screen (Godot drew them all, every frame).
	var _parts: Array = []
	func _process(_delta: float) -> void:
		var ct := get_viewport().get_canvas_transform()
		var inv := ct.affine_inverse()
		var view := Rect2(inv * Vector2.ZERO, Vector2.ZERO).expand(inv * get_viewport().get_visible_rect().size).grow(40.0)
		var near := ct.get_scale().x >= 0.8
		for pt: Array in _parts:
			pt[0].visible = (near or not pt[2]) and view.intersects(pt[1])

	func _near_ford(p: Vector2, r: float) -> bool:
		for f in field.fords:
			if p.distance_to(f) < r:
				return true
		return false


## Pitches an army's camp (battle_main.gd calls this once the armies are deployed) and
## returns the ground it covers. No scrub or stones are scattered on it.
func add_camp(front: Vector2, back: Vector2, width: float, men: int, seed_value: int) -> Rect2:
	var c := Camp.new()
	c.field = field
	c.build(front, back, width, men, seed_value)
	field.clear_zones.append(c.rect)
	_woods.add_child(c)
	return c.rect


func _ready() -> void:
	show_behind_parent = true
	_textures = {"noise_tex": _noise()}
	for k in ["grass", "grass2", "dirt", "dirt2", "sand"]:
		_textures[k + "_tex"] = _with_mipmaps(load(TILES + k + ".png"))
	# from the SBS Isometric Overworld Pack (CC0; tools/make_ground_tiles.gd): stony and cracked ground
	for k in ["rock", "rock2", "cracked", "pale"]:
		_textures[k + "_tex"] = _with_mipmaps(load("res://assets/ground/sbs_overworld/square/" + k + ".png"))
	_woods = Node2D.new()
	_woods.name = "Woods"
	field.add_child.call_deferred(_woods)   # a normal child of the field: drawn after its river
	reset()


## Forget every square (after the battlefield generates new land).
func reset() -> void:
	if _textures.is_empty():
		return
	for c in get_children():
		c.queue_free()
	if _woods != null:
		for c in _woods.get_children():
			c.queue_free()
	_done.clear()
	# the plain sheet: the same ground, flat, no woods, over the whole world and a bit more
	_base = Sheet.new()
	_base.rect = field.world_rect().grow(field.CHUNK * 2.0)
	_base.material = _material(_flat_data(), _base.rect.position, _base.rect.size)
	add_child(_base)
	_build_visible(INF)   # whatever is on screen right away
	if _woods != null:
		var gorge := Gorge.new()
		gorge.field = field
		gorge.build()
		_woods.add_child(gorge)


func _process(_delta: float) -> void:
	_build_visible(BUDGET_MS)
	_show_trees(BUDGET_MS)
	# the tilted camera squashes the land top to bottom; trees still stand at full height
	var s := get_viewport().get_canvas_transform().get_scale()
	Woods.tree_material().set_shader_parameter("stand", s.x / maxf(s.y, 0.001))
	Scatter.props_material().set_shader_parameter("stand", s.x / maxf(s.y, 0.001))
	Scatter.rocks_material().set_shader_parameter("stand", s.x / maxf(s.y, 0.001))
	Camp.material().set_shader_parameter("stand", s.x / maxf(s.y, 0.001))
	var turned := 1.0 if get_viewport().get_canvas_transform().x.x < 0.0 else 0.0   # the friend's view (Game Design 14a)
	for m in [Woods.tree_material(), Scatter.props_material(), Scatter.rocks_material(), Camp.material()]:
		m.set_shader_parameter("turned", turned)


## Trees are drawn once a typical crown (about 9 m across) is at least a pixel and a half
## on screen; further out the ground shader paints each wood the average colour of its
## crowns and their shade (shaders/ground.gdshader, at the same distance).
const TREE_ZOOM := 0.17

func _show_trees(budget: float) -> void:
	if _woods == null:
		return
	var z := get_viewport().get_canvas_transform().get_scale().x
	var near := z >= TREE_ZOOM
	var view := Rect2()
	if near:
		var inv := get_viewport().get_canvas_transform().affine_inverse()
		view = Rect2(inv * Vector2.ZERO, Vector2.ZERO).expand(inv * get_viewport().get_visible_rect().size).grow(600.0)
	var start := Time.get_ticks_usec()
	for w in _woods.get_children():
		if near and not w.made and w.area.intersects(view) and (Time.get_ticks_usec() - start) / 1000.0 < budget:
			w.make_trees()
		w.set_shown(near)


## Makes the squares in view that aren't made yet, nearest the middle first, until the
## time budget (milliseconds) runs out.
func _build_visible(budget: float) -> void:
	if field == null or not is_inside_tree() or _woods == null:
		return
	var inv := get_viewport().get_canvas_transform().affine_inverse()
	var vp := get_viewport().get_visible_rect().size
	var view := Rect2(inv * Vector2.ZERO, Vector2.ZERO).expand(inv * vp).grow(field.CHUNK * 0.5)
	view = view.intersection(field.world_rect())
	if view.size == Vector2.ZERO:
		return
	var lo: Vector2i = field.chunk_of(view.position)
	var hi: Vector2i = field.chunk_of(view.end)
	var todo: Array[Vector2i] = []
	for y in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			var c := Vector2i(x, y)
			if not _done.has(c):
				todo.append(c)
	if todo.is_empty():
		return
	var mid := view.get_center()
	todo.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return field.chunk_rect(a).get_center().distance_squared_to(mid) < field.chunk_rect(b).get_center().distance_squared_to(mid))
	var start := Time.get_ticks_usec()
	for c in todo:
		_build(c)
		if (Time.get_ticks_usec() - start) / 1000.0 > budget:
			break


## How many squares in view are not made yet (the loading bar waits for none: loading.gd).
func left_in_view() -> int:
	if field == null or not is_inside_tree() or _woods == null:
		return 0
	var inv := get_viewport().get_canvas_transform().affine_inverse()
	var vp := get_viewport().get_visible_rect().size
	var view := Rect2(inv * Vector2.ZERO, Vector2.ZERO).expand(inv * vp).grow(field.CHUNK * 0.5)
	view = view.intersection(field.world_rect())
	if view.size == Vector2.ZERO:
		return 0
	var lo: Vector2i = field.chunk_of(view.position)
	var hi: Vector2i = field.chunk_of(view.end)
	var n := 0
	for y in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			if not _done.has(Vector2i(x, y)):
				n += 1
	return n


## How many squares are made so far (for tests).
func built() -> int:
	return _done.size()


## One square: its ground (with hill light, woods and river banks) and its trees.
func _build(c: Vector2i) -> void:
	_done[c] = true
	var area: Rect2 = field.chunk_rect(c)
	var sheet := Sheet.new()
	sheet.rect = area
	# the data has one extra pixel on every side, so neighbouring squares blend without seams
	var origin := area.position - Vector2(DATA_STEP, DATA_STEP)
	var n := int(field.CHUNK / DATA_STEP) + 2
	sheet.material = _material(_data(c, origin, n), origin, Vector2(n, n) * DATA_STEP)
	add_child(sheet)

	if area.intersects(Rect2(Vector2.ZERO, field.SIZE)):
		var sc := Scatter.new()
		sc.field = field
		sc.area = area.intersection(Rect2(Vector2.ZERO, field.SIZE))
		_woods.add_child(sc)
	if not DRAW_TREES:
		return
	var f: Dictionary = field.features(c)
	if not f["forests"].is_empty():
		var w := Woods.new()
		w.field = field
		w.forests = f["forests"]
		w.area = area
		_woods.add_child(w)


## The terrain data for one square: R hill light (0.5 = flat), G forest, B river bank,
## one pixel every DATA_STEP metres starting at origin, n x n pixels.
func _data(c: Vector2i, origin: Vector2, n: int) -> ImageTexture:
	var hills: Array = field.nearby(c, "hills")
	var woods: Array = field.nearby(c, "forests")
	var area: Rect2 = field.chunk_rect(c)
	var near_river: bool = field.river.size() > 1 and field.river_distance(area.get_center()) < field.CHUNK * 0.75 + 100.0
	# heights on a grid one pixel wider still, for the slopes
	var m := n + 2
	var hgt := PackedFloat32Array()
	hgt.resize(m * m)
	for y in m:
		for x in m:
			var p := origin + Vector2(x - 0.5, y - 0.5) * DATA_STEP
			var h := 0.0
			for hill in hills:
				var t := clampf(1.0 - p.distance_to(hill[0]) / float(hill[1]), 0.0, 1.0)
				h += float(hill[2]) * t * t * (3.0 - 2.0 * t)
			hgt[y * m + x] = h
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var light := Vector3(-0.6, -0.6, 0.55).normalized()   # sun from the upper left
	for y in n:
		for x in n:
			var p := origin + Vector2(x + 0.5, y + 0.5) * DATA_STEP
			var i := (y + 1) * m + (x + 1)
			var dx := hgt[i + 1] - hgt[i - 1]
			var dy := hgt[i + m] - hgt[i - m]
			# exaggerate slopes 3x so gentle hills still read on the map
			var nrm := Vector3(-dx * 3.0, -dy * 3.0, 2.0 * DATA_STEP).normalized()
			var shade := clampf(0.5 + (nrm.dot(light) - light.z) * 1.6, 0.0, 1.0)
			var forest := 0.0
			for wd in woods:
				if field.in_wood(wd, p):
					forest = 1.0
					break
			var bank := 0.0
			if near_river:
				bank = clampf(1.0 - (field.river_distance(p) - 35.0) / 50.0, 0.0, 1.0)
			img.set_pixel(x, y, Color(shade, forest, bank))
	return ImageTexture.create_from_image(img)


func _material(data: Texture2D, origin: Vector2, size: Vector2) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	for k in _textures:
		mat.set_shader_parameter(k, _textures[k])
	mat.set_shader_parameter("data_tex", data)
	mat.set_shader_parameter("data_origin", origin)
	mat.set_shader_parameter("data_size", size)
	return mat


static func _flat_data() -> ImageTexture:
	var img := Image.create(1, 1, false, Image.FORMAT_RGB8)
	img.set_pixel(0, 0, Color(0.5, 0.0, 0.0))
	return ImageTexture.create_from_image(img)


static func _with_mipmaps(t: Texture2D) -> Texture2D:
	var img := t.get_image()
	if img.is_compressed():
		img.decompress()
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _noise() -> Texture2D:
	var n := FastNoiseLite.new()
	n.seed = 77
	n.frequency = 0.008
	n.fractal_octaves = 4
	var img := n.get_seamless_image(512, 512)
	img.convert(Image.FORMAT_RGB8)
	return ImageTexture.create_from_image(img)
