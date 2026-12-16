extends Node2D
## Every man as a solid pentagon piece at his true size and place (Game Design 3.1, 4.8):
## drawn where his own body stands (bodies.gd, 3.4a),
## standing up from the ground in the tilted camera. Each kind of group looks different
## (4.8.3): infantry tall with a dark shield rim, archers low and light with a bow line,
## riders long on a brown horse, generals with a gold top. One batch per kind (3.6), filled
## each frame with only the groups in view, and only once the men are big enough to see.

const Rules = preload("res://scripts/rules/rules.gd")
const SHADER = preload("res://shaders/men.gdshader")
const DUST = preload("res://scripts/battle/dust.gd")
const Ride = preload("res://scripts/battle/ride.gd")
const Shapes = preload("res://scripts/battle/shapes.gd")
const MEN_ZOOM := 3.2   # pixels per metre at which the pieces show (below it, the shaded block)

# paints (men.gdshader paint())
const SIDE := 0.0
const LIGHT := 0.2
const DARK := 0.4
const HORSE := 0.6
const INK := 0.8
const PALE := 0.92   # a messenger's top
const GOLD := 1.0

var battle
var _mat: ShaderMaterial
var _layers := {}   # "foot", "archer", "rider", "general" -> MultiMeshInstance2D


func _ready() -> void:
	show_behind_parent = true   # under the battle's own marks: rings, arrows, pennants
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_mat.set_shader_parameter("side0", battle.side_colors[0])
	_mat.set_shader_parameter("side1", battle.side_colors[1])
	_layers["foot"] = _layer(_foot())
	_layers["shield"] = _layer(_foot(1))
	_layers["roof"] = _layer(_foot(2))
	_layers["shield_near"] = _layer(_foot(3))
	_layers["roof_near"] = _layer(_foot(4))
	_layers["archer"] = _layer(_archer())
	_layers["rider"] = _layer(_rider(0.6, 2.0, LIGHT))
	_layers["general"] = _layer(_rider(0.75, 2.3, GOLD))
	_layers["messenger"] = _layer(_rider(0.55, 2.2, PALE))   # a light, fast horse
	var dust = DUST.new()   # last, so it lies over the men
	dust.battle = battle
	dust.men_zoom = MEN_ZOOM
	add_child(dust)


func _layer(mesh: ArrayMesh) -> MultiMeshInstance2D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_custom_data = true
	mm.mesh = mesh
	# the men move every frame: its bounds are the whole world, or a stale one hides them
	mm.custom_aabb = AABB(Vector3(-30000, -30000, -1), Vector3(60000, 60000, 2))
	var n := MultiMeshInstance2D.new()
	n.multimesh = mm
	n.material = _mat
	n.visible = false
	add_child(n)
	return n


func kind_of(type: String) -> String:
	if type == "archers":
		return "archer"
	return "rider" if Rules.KINDS[type]["cav"] else "foot"


## Which of u's men go in this layer: 3 all of them, 0 none. In shield wall (4.3) every man
## is under his shield: the front rank holds them before it in a wall (1, the "shield" layer),
## the ranks behind hold theirs up before them on a slant against the arrows (2, the "roof"
## layer; "roof_near" when seen from in front).
func _part(u, kind: String) -> int:
	var k := kind_of(u.type)
	if (k == "foot" and u.shield) or (k != "rider" and u.cover):   # (archers under arrows raise their small shields too: 9.1)
		# the shields face the camera (the front points down the screen): drawn over the men
		var away: bool = u.facing().y * battle._flip() <= 0.0
		var wall := "shield" if away else "shield_near"
		var roof := "roof" if away else "roof_near"
		return 1 if kind == wall else (2 if kind == roof else 0)
	return 3 if k == kind else 0


var _built_ct := Transform2D()
var _built_step := -1
var _built_at := 0
func _process(_delta: float) -> void:
	if battle == null:
		return
	var z: float = battle._zoom()
	if z < MEN_ZOOM:
		for k in _layers:
			_layers[k].visible = false
		if not _marks.is_empty():
			_marks.clear()
			queue_redraw()
		return
	var t: float = battle._tilt()
	# (negative in the friend's turned view: up the screen is then south)
	_mat.set_shader_parameter("lift_k", (sqrt(maxf(1.0 - t * t, 0.0)) / t if t < 0.999 else 0.0) * battle._flip())
	# The men move only with the battle's steps: rebuilt then, or when the view moves, not
	# every frame (that cost more than all of them took to draw)
	# (a new step: rebuilt at most 60 times a second; fast, the steps come quicker than that)
	var ct := get_viewport().get_canvas_transform()
	var now := Time.get_ticks_msec()
	var shown_any: bool = _layers.values().any(func(l): return l.visible)
	if shown_any and ct == _built_ct and (battle.step_count == _built_step or now - _built_at < 16):
		return
	_built_ct = ct
	_built_step = battle.step_count
	_built_at = now
	var view: Rect2 = battle._view_rect().grow(40.0)
	var list: Array = []
	for u in battle.units:
		if u.state != "gone" and u.spotted:
			list.append(u)
	list.sort_custom(func(a, b): return a.pos.y < b.pos.y)
	_marks.clear()
	for u in list:
		if u.state != "routing" and view.grow(u.radius()).has_point(u.pos):
			_marks.append(u)
	queue_redraw()
	for kind in ["foot", "shield", "shield_near", "roof", "roof_near", "archer", "rider"]:
		var shown: Array = []
		var need := 0
		for u in list:
			if _part(u, kind) != 0 and view.grow(u.radius() * (3.0 if u.state == "routing" else 1.0)).has_point(u.pos):
				shown.append(u)
				need += u.count()
		var mm: MultiMesh = _room(kind, need)
		var buf := PackedFloat32Array()
		for u in shown:
			buf.append_array(_men_of(u, _part(u, kind)))
		var n := buf.size() / 12
		buf.resize(mm.instance_count * 12)
		_send(kind, buf, n)
	var gens: Array = []
	for u in list:
		if u.state != "routing" and view.has_point(u.gen_pos):
			gens.append(u)
	var gm: MultiMesh = _room("general", gens.size())
	var gb := PackedFloat32Array()
	gb.resize(gm.instance_count * 12)
	var gj := 0
	for u in gens:
		gj = _put(gb, gj, u.gen_pos, u.angle, 0.37, u.side, 0.0)
	_send("general", gb, gj / 12)
	# your messengers riding out and back (Game Design 5): each a rider of his own
	var mine: Array = []
	for c in battle.couriers:
		if c["side"] == battle.me and view.has_point(c["pos"]):
			mine.append(c)
	var cm: MultiMesh = _room("messenger", mine.size())
	var cb := PackedFloat32Array()
	cb.resize(cm.instance_count * 12)
	var cj := 0
	for c in mine:
		cj = _put(cb, cj, c["pos"], float(c.get("face", 0.0)), 0.53, c["side"], 0.0)
	_send("messenger", cb, cj / 12)


## A group's men from their bodies, ready for its batch: all of them (part 3), or in shield
## wall (4.3) the front rank alone (1) or the ranks behind (2). Ranks are laid in the order
## they stand on the screen, top first, so nearer men cover the ones behind.
func _men_of(u, part := 3) -> PackedFloat32Array:
	if battle.bodies == null:
		return PackedFloat32Array()
	var n: int = u.count()
	var files: int = Rules.files_of(n, u.shape())
	var from := 0
	var to := n
	if part == 1:
		to = mini(files, n)
	elif part == 2:
		from = mini(files, n)
	var routing: bool = u.state == "routing"
	var front_up: bool = u.facing().y <= 0.0
	var fade: float = 0.45 if routing else u.tint
	return battle.bodies.crowd.draw(u.id, from, to, 0 if front_up else 1, float(u.side), fade, u.id * 0.618034)


## The layer's batch, big enough for n men.
func _room(kind: String, n: int) -> MultiMesh:
	var mm: MultiMesh = _layers[kind].multimesh
	if mm.instance_count < n:
		mm.instance_count = maxi(n, mm.instance_count * 2)
	return mm


func _send(kind: String, buf: PackedFloat32Array, n: int) -> void:
	var mm: MultiMesh = _layers[kind].multimesh
	if n > 0:
		mm.buffer = buf
	mm.visible_instance_count = n
	_layers[kind].visible = n > 0


func _put(b: PackedFloat32Array, j: int, p: Vector2, face: float, r: float, side: int, fade: float) -> int:
	b[j] = 1.0
	b[j + 3] = p.x
	b[j + 5] = 1.0
	b[j + 7] = p.y
	b[j + 8] = face
	b[j + 9] = r
	b[j + 10] = float(side)
	b[j + 11] = fade
	return j + 12


# ------------------------------------------------------------------ the pieces, in metres
# Each faces +x (the shader turns it). Shadows first, then the sides, then the tops.

## A house-shaped pentagon: the back half a square-ish block, the front a point (3.1).
static func _pent(w: float, sq: float, tip: float, cx := 0.0) -> PackedVector2Array:
	var x0 := cx - (sq + tip) * 0.5
	var x1 := x0 + sq
	var x2 := x1 + tip
	return PackedVector2Array([Vector2(x0, -w * 0.5), Vector2(x1, -w * 0.5), Vector2(x2, 0.0), Vector2(x1, w * 0.5), Vector2(x0, w * 0.5)])


class Builder:
	var v := PackedVector2Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()

	func shadow(poly: PackedVector2Array, h: float) -> void:
		_fan(poly, Color(0.5, 0.5, 0.0, 0.0), Vector2(h, 1.0))

	func prism(poly: PackedVector2Array, h0: float, h1: float, side_paint: float, top_paint: float) -> void:
		var mid := Vector2.ZERO
		for p in poly:
			mid += p / poly.size()
		for i in poly.size():
			var a := poly[i]
			var b := poly[(i + 1) % poly.size()]
			var nrm := (b - a).orthogonal().normalized()
			if nrm.dot((a + b) * 0.5 - mid) < 0.0:
				nrm = -nrm
			var col := Color(nrm.x * 0.5 + 0.5, nrm.y * 0.5 + 0.5, side_paint, 0.0)
			var s := v.size()
			for q in [[a, h0], [b, h0], [b, h1], [a, h1]]:
				v.append(q[0])
				c.append(col)
				uv.append(Vector2(q[1], 0.0))
			idx.append_array([s, s + 1, s + 2, s, s + 2, s + 3])
		top(poly, h1, top_paint)

	func top(poly: PackedVector2Array, h: float, paint: float) -> void:
		_fan(poly, Color(0.5, 0.5, paint, 1.0), Vector2(h, 0.0))

	## A flat face on a slant: each corner at its own height (hs), lit as a top.
	func slant(poly: PackedVector2Array, hs: PackedFloat32Array, paint: float) -> void:
		var s := v.size()
		for i in poly.size():
			v.append(poly[i])
			c.append(Color(0.5, 0.5, paint, 1.0))
			uv.append(Vector2(hs[i], 0.0))
		for i in range(1, poly.size() - 1):
			idx.append_array([s, s + i, s + i + 1])

	## A thin flat strip lying on a top face, along the points.
	func strip(pts: PackedVector2Array, wid: float, h: float, paint: float) -> void:
		for i in pts.size() - 1:
			var a := pts[i]
			var b := pts[i + 1]
			var o := (b - a).orthogonal().normalized() * wid * 0.5
			var s := v.size()
			for q in [a - o, b - o, b + o, a + o]:
				v.append(q)
				c.append(Color(0.5, 0.5, paint, 1.0))
				uv.append(Vector2(h, 0.0))
			idx.append_array([s, s + 1, s + 2, s, s + 2, s + 3])

	func _fan(poly: PackedVector2Array, col: Color, uvv: Vector2) -> void:
		var s := v.size()
		for p in poly:
			v.append(p)
			c.append(col)
			uv.append(uvv)
		for i in range(1, poly.size() - 1):
			idx.append_array([s, s + i, s + i + 1])

	func mesh() -> ArrayMesh:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_COLOR] = c
		arr[Mesh.ARRAY_TEX_UV] = uv
		arr[Mesh.ARRAY_INDEX] = idx
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		return m


## Infantry: the plain pentagon (0.5 x 0.65 m), the tallest foot piece, its top ringed dark
## like a shield. In shield wall (4.3) wall = 1: a tall shield stood upright before the man,
## the front rank's wall; wall = 2: a round shield, 0.6 m across, held up
## before him on a slant against the arrows (the ranks behind). Side colour with a dark rim.
## Seen from behind the man covers the lower part of his shield (1, 2: drawn first); seen
## from in front the shield covers him (3, 4: drawn last).
static func _foot(wall := 0) -> ArrayMesh:
	var b := Builder.new()
	var p := _pent(0.5, 0.25, 0.4)
	# the front rank's shield: a tall board stood upright just before the man, taller than it is
	# wide (0.56 m across, 0.78 high: its long sides up and down), lit along its top edge
	var board := PackedVector2Array([Vector2(0.35, -0.28), Vector2(0.42, -0.28), Vector2(0.42, 0.28), Vector2(0.35, 0.28)])
	var slanted := wall == 2 or wall == 4
	if wall == 1 or wall == 3:
		b.shadow(board, 0.78)
	if slanted:
		var sh := PackedVector2Array()
		for i in 10:
			var a := TAU * i / 10.0
			sh.append(Vector2(0.44 + cos(a) * 0.12, sin(a) * 0.28))
		b.shadow(sh, 0.6)
	b.shadow(p, 0.38)
	if wall == 1:
		b.prism(board, 0.0, 0.78, SIDE, LIGHT)
	if wall == 2:
		_slant_shield(b, -1.0)
	b.prism(p, 0.0, 0.38, SIDE, DARK)
	b.top(_pent(0.34, 0.17, 0.27), 0.38, SIDE)
	if wall == 3:
		b.prism(board, 0.0, 0.78, SIDE, LIGHT)
	if wall == 4:
		_slant_shield(b, 1.0)
	return b.mesh()


## The round shield of the ranks behind, held before the man at his chest, its top leaning back
## toward his head and its bottom out, 25 degrees from upright (as men brace a shield): a dark rim, the
## painted face and a dark boss, on the side seen (toward: 1 its outer face, -1 its back).
static func _slant_shield(b: Builder, toward: float) -> void:
	var run := cos(deg_to_rad(65.0))   # how far forward, and up, for each metre along it
	var rise := sin(deg_to_rad(65.0))
	for ring in [[0.27, DARK, 0.0], [0.21, SIDE, 0.012], [0.05, DARK, 0.024]]:
		var poly := PackedVector2Array()
		var hs := PackedFloat32Array()
		var off: float = ring[2] * toward
		for i in 16:
			var a := TAU * i / 16.0
			var along: float = cos(a) * ring[0]
			# up the shield is back toward the man; its outer face looks forward and a little up
			poly.append(Vector2(0.44 - along * run + off * rise, sin(a) * ring[0]))
			hs.append(0.32 + along * rise + off * run)
		b.slant(poly, hs, ring[1])


## Archers: narrower and lower, lighter, a dark bow line curving across the shoulders.
static func _archer() -> ArrayMesh:
	var b := Builder.new()
	var p := _pent(0.42, 0.22, 0.32)
	b.shadow(p, 0.26)
	b.prism(p, 0.0, 0.26, LIGHT, LIGHT)
	var bow := PackedVector2Array()
	for i in 7:
		var a := lerpf(-1.1, 1.1, i / 6.0)
		bow.append(Vector2(-0.07 + cos(a) * 0.14, sin(a) * 0.19))
	b.strip(bow, 0.04, 0.26, INK)
	return b.mesh()


## A rider: a horse (a long body with rounded corners and a narrower head and neck reaching
## forward, w wide and l long in all), the rider a small pentagon on its back in the side's
## colour, its top lighter (or gold for a general). Each horse takes its own coat (men.gdshader).
static func _rider(w: float, l: float, top_paint: float) -> ArrayMesh:
	var b := Builder.new()
	var bw := w * 0.9
	var bl := l * 0.7
	var cx := -l * 0.13
	var c := bw * 0.3
	var body := PackedVector2Array([
		Vector2(cx - bl * 0.5, -bw * 0.5 + c), Vector2(cx - bl * 0.5 + c, -bw * 0.5),
		Vector2(cx + bl * 0.5 - c, -bw * 0.5), Vector2(cx + bl * 0.5, -bw * 0.5 + c),
		Vector2(cx + bl * 0.5, bw * 0.5 - c), Vector2(cx + bl * 0.5 - c, bw * 0.5),
		Vector2(cx - bl * 0.5 + c, bw * 0.5), Vector2(cx - bl * 0.5, bw * 0.5 - c)])
	var head_back := cx + bl * 0.5 - 0.12
	var head_len := l * 0.5 - head_back
	var head := _pent(w * 0.4, head_len * 0.55, head_len * 0.45, head_back + head_len * 0.5)
	b.shadow(body, 0.8)
	b.shadow(head, 0.55)
	b.prism(head, 0.0, 0.55, HORSE, HORSE)
	b.prism(body, 0.0, 0.45, HORSE, HORSE)
	var man := _pent(w * 0.7, w * 0.36, w * 0.42, cx + bl * 0.05)
	b.prism(man, 0.45, 0.85, SIDE, top_paint)
	return b.mesh()


# ------------------------------------------------------------------ the ground under them

var _marks: Array = []   # groups in view, standing in their ranks

## Where a group stands the grass is trodden and in its shade: a soft dark patch under it,
## a little wider than the ranks. It binds the men into one body you can see from further
## out, as the ground under a real army looks (drawn under the pieces: they are children).
func _draw() -> void:
	for u in _marks:
		if Shapes.listed(u.formation) and not u.col:
			_draw_shape_shade(u)
			continue
		var poly: PackedVector2Array = Rules.u_poly(u.type, u.count(), u.shape(), u.pos, u.angle, u.bend, u.hollow, u.wrap, u.wrap_on, u.held)
		# a U closing round an enemy folds back on itself: drawn as a band along the middle of
		# its ranks instead, which never crosses itself
		var mid := PackedVector2Array()
		var half := 0.0
		if u.col:
			# a column on a route: a band along the ground it rides over (6.5)
			var s := Ride.samples(u.trail, 0.0, 4.0, int(Ride.column_length(u) / 4.0) + 1)
			for i in range(0, s.size(), 2):
				mid.append(s[i])
			half = u.width() * 0.5
		elif u.wrap > 0.0 and poly.size() > 4:
			var n: int = poly.size() / 2
			for i in n:
				mid.append((poly[i] + poly[poly.size() - 1 - i]) * 0.5)
			half = u.depth() * 0.5
		for g in [[3.0, 0.05], [1.6, 0.07], [0.5, 0.09]]:
			var parts: Array = Geometry2D.offset_polyline(mid, half + g[0], Geometry2D.JOIN_ROUND, Geometry2D.END_ROUND) if not mid.is_empty() else Geometry2D.offset_polygon(poly, g[0], Geometry2D.JOIN_ROUND)
			for p in parts:
				if not Geometry2D.is_polygon_clockwise(p) or mid.is_empty():
					draw_colored_polygon(p, Color(0.17, 0.12, 0.06, g[1]))


## A group in a shape (0.6): the same soft trodden shade, under the places its men are taking (your words, 17 Dec 2026:
## "don't you notice that the shadow is still rectangle when it's supposed to be a triangle? It should adapt to the
## positions the men are taking"). Its outline is drawn from the places themselves (as they slide while the men walk into
## a new shape, or are shoved back), so a Wedge is shaded as a triangle and a Hollow Square's middle stays bare.
var _shade_held := {}   # group id -> [key, the layers' outlines in the group's frame]

func _draw_shape_shade(u) -> void:
	var n: int = u.count()
	var key := [u.formation, u.shape_ver, n, snappedf(u.reform_t, 0.05), u.fpush.size(), u.form_start.size()]
	if u.fpush.size() == n:
		var push := 0.0
		for f in u.fpush:
			push += f
		key.append(snappedf(push, 0.5))
	var held: Array = _shade_held.get(u.id, [])
	var layers: Array
	if not held.is_empty() and held[0] == key:
		layers = held[1]
	else:
		var lo: PackedFloat32Array = battle.bodies.local_places(u, n, u.reform_t < 1.0)
		var pts := PackedVector2Array()
		pts.resize(n)
		for i in n:
			pts[i] = Vector2(lo[i * 3], lo[i * 3 + 1])
		var k: Dictionary = Rules.KINDS[u.type]
		var body := shade_outline(pts, float(k["frontage"]) * 0.5 + 0.35, float(k["rank_depth"]) * 0.5 + 0.35)
		layers = []
		for g in [3.0, 1.6, 0.5]:
			var grown: Array = []
			for p in body:
				for q in Geometry2D.offset_polygon(p, g, Geometry2D.JOIN_ROUND):
					if not Geometry2D.is_polygon_clockwise(q):
						grown.append(q)
			layers.append(grown)
		_shade_held[u.id] = [key, layers]
	var xf := Transform2D(u.angle + PI / 2.0, u.pos)
	var alpha := [0.05, 0.07, 0.09]
	for j in layers.size():
		for p in layers[j]:
			draw_colored_polygon(xf * (p as PackedVector2Array), Color(0.17, 0.12, 0.06, alpha[j]))


## The ground under men standing at `pts` (each man hx across and hy deep), as polygons without holes: strips 1 m apart
## front to back, the same strips one after another joined, then all joined into one outline; a hole in it (a Hollow
## Square's middle) is cut open down its middle, so each part can be filled and the hole stays bare.
static func shade_outline(pts: PackedVector2Array, hx: float, hy: float) -> Array:
	if pts.is_empty():
		return []
	var g := 1.0
	var lo := Vector2(INF, INF)
	var hi := -lo
	for p in pts:
		lo = Vector2(minf(lo.x, p.x - hx), minf(lo.y, p.y - hy))
		hi = Vector2(maxf(hi.x, p.x + hx), maxf(hi.y, p.y + hy))
	var nx := maxi(1, ceili((hi.x - lo.x) / g))
	var ny := maxi(1, ceili((hi.y - lo.y) / g))
	var cells := PackedByteArray()
	cells.resize(nx * ny)
	for p in pts:
		var x0 := clampi(floori((p.x - hx - lo.x) / g), 0, nx - 1)
		var x1 := clampi(ceili((p.x + hx - lo.x) / g) - 1, 0, nx - 1)
		var y0 := clampi(floori((p.y - hy - lo.y) / g), 0, ny - 1)
		var y1 := clampi(ceili((p.y + hy - lo.y) / g) - 1, 0, ny - 1)
		for iy in range(y0, y1 + 1):
			for ix in range(x0, x1 + 1):
				cells[iy * nx + ix] = 1
	# strips front to back, each its runs across; the same runs one after another make one rectangle
	var rects: Array = []
	var open: Array = []
	var start := 0
	for iy in ny + 1:
		var runs: Array = []
		if iy < ny:
			var ix := 0
			while ix < nx:
				if cells[iy * nx + ix] == 1:
					var j := ix
					while j < nx and cells[iy * nx + j] == 1:
						j += 1
					runs.append(Vector2i(ix, j))
					ix = j
				else:
					ix += 1
		if iy == 0:
			open = runs
		elif runs != open or iy == ny:
			for r in open:
				var a := Vector2(lo.x + (r as Vector2i).x * g, lo.y + start * g)
				var b := Vector2(lo.x + (r as Vector2i).y * g, lo.y + iy * g)
				rects.append(PackedVector2Array([a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]))
			open = runs
			start = iy
	# all joined
	var polys: Array = []
	for r in rects:
		var cur: PackedVector2Array = r
		var rest: Array = []
		for p in polys:
			if Geometry2D.is_polygon_clockwise(p):
				rest.append(p)
				continue
			var joined: Array = Geometry2D.merge_polygons(cur, p)
			var outer: Array = joined.filter(func(q): return not Geometry2D.is_polygon_clockwise(q))
			if outer.size() == 1:
				cur = outer[0]
				for q in joined:
					if Geometry2D.is_polygon_clockwise(q):
						rest.append(q)   # (a hole it closed: kept, to be cut open below)
			else:
				rest.append(p)
		rest.append(cur)
		polys = rest
	var outers: Array = polys.filter(func(q): return not Geometry2D.is_polygon_clockwise(q))
	var holes: Array = polys.filter(func(q): return Geometry2D.is_polygon_clockwise(q))
	if holes.is_empty():
		return outers
	var out: Array = []
	for o in outers:
		var mine: Array = holes.filter(func(h): return Geometry2D.is_point_in_polygon((h as PackedVector2Array)[0], o))
		if mine.is_empty():
			out.append(o)
			continue
		# cut down the middle of its first hole: each half is open, and the holes are taken out of each half
		var hx0 := 0.0
		for q in mine[0]:
			hx0 += q.x / (mine[0] as PackedVector2Array).size()
		var big := 1.0e5
		for half in [PackedVector2Array([Vector2(-big, -big), Vector2(hx0, -big), Vector2(hx0, big), Vector2(-big, big)]),
				PackedVector2Array([Vector2(hx0, -big), Vector2(big, -big), Vector2(big, big), Vector2(hx0, big)])]:
			var parts: Array = Geometry2D.intersect_polygons(o, half)
			for h in mine:
				var cut: Array = []
				for p in parts:
					if Geometry2D.is_polygon_clockwise(p):
						continue
					cut.append_array(Geometry2D.clip_polygons(p, h))
				parts = cut
			for p in parts:
				if not Geometry2D.is_polygon_clockwise(p):
					out.append(p)
	return out
