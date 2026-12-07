extends Node2D
## The world, 1 unit = 1 metre. The battlefield is the 8 km x 5 km in the middle; the land
## around it goes on for 20 km in every direction and is made by the same rules: the same
## kind of hills, woods and trees, the same ground. It is cut into 2 km squares ("chunks"),
## each made from the map's seed and its own place, so a square always comes out the same
## and is only made when it is first needed (looked at, or asked about).
## Hills give height (fighting downhill is easier, and you see further),
## forests slow movement and hide units, the river slows and disorders except at fords.

const SIZE := Vector2(8000, 5000)
const FAR := 20000.0      # the land goes on this far past the field, then the world ends
const CHUNK := 2000.0     # side of one square of land
const Ground = preload("res://scripts/battle/ground.gd")
const Rules = preload("res://scripts/rules/rules.gd")

var rng := RandomNumberGenerator.new()
var hills: Array = []        # the battlefield's own: [center, radius, height]
var forests: Array = []      # [center, radius]
## (trees are planted by the ground drawing, ground.gd, from each wood: they are scenery only)
var river := PackedVector2Array()
var fords: Array[Vector2] = []
var clear_zones: Array[Rect2] = []   # where the armies stand at the start: no scrub or stones drawn there (the men have trodden it)
var _seed := 0
var _field_items := {}   # chunk -> the battlefield's hills and forests whose centre is in it
var _chunks := {}        # chunk -> {"hills", "forests"}: everything in that square
var _ground   # draws the land, chunk by chunk around the camera (ground.gd)


func _ready() -> void:
	_ground = Ground.new()
	_ground.field = self
	add_child(_ground)


## The whole world: the field plus FAR on every side.
static func world_rect() -> Rect2:
	return Rect2(-Vector2(FAR, FAR), SIZE + Vector2(FAR, FAR) * 2.0)


func generate(seed_value: int) -> void:
	_seed = seed_value
	rng.seed = seed_value
	hills.clear()
	forests.clear()
	river = PackedVector2Array()
	fords.clear()
	_field_items.clear()
	_chunks.clear()

	for i in rng.randi_range(5, 8):
		hills.append([_rand_point(), rng.randf_range(500, 1300), rng.randf_range(20, 60)])

	rng.randi_range(4, 7)   # (kept so the river falls where it did)
	var forest_count := 0   # no woods on the field (Game Design 4.8.5)
	var tries := 0
	while forests.size() < forest_count and tries < 200:
		tries += 1
		var c := _rand_point()
		var r := rng.randf_range(200, 550)
		# Keep the two deployment zones clear.
		if absf(c.y - 1500.0) < r + 250.0 or absf(c.y - 3500.0) < r + 250.0:
			continue
		forests.append([c, r])

	rng.randf()   # (kept so the land falls where it did)
	if true:   # the Yarmouk always runs by the field (the vision: "a sunburnt plain by the Yarmouk")
		_make_river()

	for h in hills:
		_items(chunk_of(h[0]))["hills"].append(h)
	for fo in forests:
		_items(chunk_of(fo[0]))["forests"].append(fo)

	_build_grid()
	if _ground != null:
		_ground.reset()
	_make_water()
	queue_redraw()


## The river: a band of wet earth for the banks, and the pack's water tile laid along it
## (Line2D repeats it along the line). Both lie on the ground, under the fords (_draw).
var _water: Line2D
var _bank: Line2D
func _make_water() -> void:
	if _bank == null:
		_bank = Line2D.new()
		_bank.default_color = Color("3f3426")   # wet mud at the water's edge
		_bank.width = 64.0
		_bank.joint_mode = Line2D.LINE_JOINT_ROUND
		_bank.antialiased = true
		_bank.show_behind_parent = true
		add_child(_bank)
	var curve := _smooth(river)   # drawn as a smooth curve through the points (no corners)
	_bank.points = curve
	_bank.visible = river.size() > 1
	if _water == null:
		_water = Line2D.new()
		_water.texture = _with_mipmaps(load("res://assets/ground/rd/water.png"))   # rubberduck's water (CC0), made murky by tools/make_rd_ground.gd
		_water.texture_mode = Line2D.LINE_TEXTURE_TILE
		_water.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		_water.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		_water.width = 56.0
		var wm := ShaderMaterial.new()   # the tile laid by place, drifting downstream (no stripes at bends)
		wm.shader = preload("res://shaders/water.gdshader")
		_water.material = wm
		_water.joint_mode = Line2D.LINE_JOINT_ROUND
		_water.begin_cap_mode = Line2D.LINE_CAP_ROUND
		_water.end_cap_mode = Line2D.LINE_CAP_ROUND
		_water.show_behind_parent = true
		add_child(_water)
	_water.points = curve
	_water.visible = river.size() > 1


static func _with_mipmaps(t: Texture2D) -> Texture2D:
	var img := t.get_image()
	if img.is_compressed():
		img.decompress()
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _items(c: Vector2i) -> Dictionary:
	if not _field_items.has(c):
		_field_items[c] = {"hills": [], "forests": []}
	return _field_items[c]


## The trees of one wood, for drawing: x, y, crown radius, x, y, radius... Always the same
## trees for the same wood. Real sizes: the woods of this country are open oak woodland
## (Tabor oak, with carob, terebinth and wild olive). Most crowns are 5-8 m across, old
## oaks up to about 16 m (a big Tabor oak's crown covers about 400 m2, some 22 m across).
## Crowns cover about 40% of the ground (estimate for open Mediterranean oak woodland).
const TREE_COVER := 0.4
static func trees_of(forest: Array) -> PackedFloat32Array:
	var c: Vector2 = forest[0]
	var r: float = forest[1]
	var g := RandomNumberGenerator.new()
	g.seed = hash([roundi(c.x), roundi(c.y), roundi(r)])
	# crown radius 2.5 + 5.5 u^2 m: mean crown area about 67 m2
	var n := int(TREE_COVER * PI * r * r / 67.0)
	var out := PackedFloat32Array()
	out.resize(n * 3)
	for i in n:
		var p := c + Vector2.from_angle(g.randf() * TAU) * r * sqrt(g.randf())
		var u := g.randf()
		out[i * 3] = p.x
		out[i * 3 + 1] = p.y
		out[i * 3 + 2] = 2.5 + 5.5 * u * u
	return out


# ---------------------------------------------------------------- chunks

static func chunk_of(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / CHUNK), floori(p.y / CHUNK))


static func chunk_rect(c: Vector2i) -> Rect2:
	return Rect2(Vector2(c) * CHUNK, Vector2(CHUNK, CHUNK))


## Everything whose centre lies in square c, made the first time it is asked for.
## Outside the battlefield the land follows the battlefield's own rules: about 5-8 hills and
## 4-7 woods per 40 square km, the same sizes and heights.
func features(c: Vector2i) -> Dictionary:
	if _chunks.has(c):
		return _chunks[c]
	var f := {"hills": [], "forests": []}
	if _field_items.has(c):
		for k in f:
			f[k].append_array(_field_items[c][k])
	if world_rect().intersects(chunk_rect(c)):
		var g := RandomNumberGenerator.new()
		g.seed = hash([_seed, c.x, c.y])
		var area := chunk_rect(c)
		var field := Rect2(Vector2.ZERO, SIZE)
		for i in 3:   # on average 0.65 hills per square
			var p := _point_in(area, g)
			var r := g.randf_range(500, 1300)
			var h := g.randf_range(20, 60)
			if g.randf() < 0.22 and not field.has_point(p):
				f["hills"].append([p, r, h])
		for i in 2:   # on average 0.55 woods per square
			var p := _point_in(area, g)
			var r := g.randf_range(200, 550)
			var lucky := g.randf() < 0.28
			if false and lucky and not field.grow(r + 100.0).has_point(p) and river_distance(p) > r + 60.0:
				f["forests"].append([p, r])
	_chunks[c] = f
	return f


static func _point_in(r: Rect2, g: RandomNumberGenerator) -> Vector2:
	return Vector2(g.randf_range(r.position.x, r.end.x), g.randf_range(r.position.y, r.end.y))


## The hills and woods that can reach into square c (theirs and its neighbours').
func nearby(c: Vector2i, what: String) -> Array:
	var out: Array = []
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			out.append_array(features(c + Vector2i(dx, dy))[what])
	return out


func _make_river() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = rng.randi()
	noise.frequency = 0.0006
	var base_x := rng.randf_range(900, 1700) if rng.randf() < 0.5 else rng.randf_range(6300, 7100)
	# runs on through the land beyond the field at both ends
	var y := -FAR - 500.0
	var first_inside := -1
	while y <= SIZE.y + FAR + 500.0:
		if first_inside < 0 and y >= 0.0:
			first_inside = river.size()
		river.append(Vector2(base_x + noise.get_noise_1d(y) * 600.0, y))
		y += 60.0
	# eased: a river 56 m wide can't turn tighter than its width (its inner bank creased there)
	for n in 3:
		var eased := river.duplicate()
		for i in range(1, river.size() - 1):
			eased[i].x = (river[i - 1].x + 2.0 * river[i].x + river[i + 1].x) / 4.0
		river = eased
	var inside := int(SIZE.y / 60.0)
	for i in 3:
		var idx := first_inside + int(inside * (0.2 + 0.3 * i)) + rng.randi_range(-3, 3)
		fords.append(river[clampi(idx, 0, river.size() - 1)])


func _rand_point() -> Vector2:
	return Vector2(rng.randf_range(0, SIZE.x), rng.randf_range(0, SIZE.y))


# ---------------------------------------------------------------- terrain queries

## Height in metres. A hill reaches at most 1300 m from its centre, so only the hills of
## this square and the ones around it count.
func elevation(p: Vector2) -> float:
	var h := 0.0
	var c := chunk_of(p)
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			for hill in features(c + Vector2i(dx, dy))["hills"]:
				var t := clampf(1.0 - p.distance_to(hill[0]) / float(hill[1]), 0.0, 1.0)
				h += float(hill[2]) * t * t * (3.0 - 2.0 * t)
	return h


func in_forest(p: Vector2) -> bool:
	var c := chunk_of(p)
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			for f in features(c + Vector2i(dx, dy))["forests"]:
				if in_wood(f, p):
					return true
	return false


## Is p inside this wood? A wood is not a circle: its edge wanders in and out with the
## direction from its middle (a few overlapping waves, set by where the wood is), between
## 56% and 100% of its radius. Every check of woods (movement, sight, drawing) uses this.
static func in_wood(f: Array, p: Vector2) -> bool:
	var c: Vector2 = f[0]
	var r: float = f[1]
	var d := p - c
	var l := d.length()
	if l >= r:
		return false
	var a := d.angle()
	var s := c.x * 0.0137 + c.y * 0.0291
	var k := 0.78 + 0.10 * sin(2.0 * a + s) + 0.07 * sin(3.0 * a + s * 1.7) + 0.05 * sin(5.0 * a + s * 2.3)
	return l < r * k


func in_river(p: Vector2) -> bool:
	return river.size() > 1 and river_distance(p) < 30.0


## Distance to the river's centre line. Its points run down the map every 60 m, so only
## the few segments near this point's height need checking.
func river_distance(p: Vector2) -> float:
	if river.size() < 2:
		return INF
	var mid := clampi(int((p.y - river[0].y) / 60.0), 0, river.size() - 2)
	var best := INF
	for i in range(maxi(mid - 3, 0), mini(mid + 4, river.size() - 1)):
		best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, river[i], river[i + 1])))
	return best


func at_ford(p: Vector2) -> bool:
	for f in fords:
		if p.distance_to(f) < 70.0:
			return true
	return false


## ---------------------------------------------------------------- the ground grid
## Height, woods and water around the field are worked out once, on a 25 m grid, so that
## every man on the deployment screen and every formation in battle can ask about the
## ground at every step cheaply. Outside the grid the slow exact queries above are used.

const GRID := 25.0
const GRID_MARGIN := 4000.0
var _grid := Rect2()
var _gw := 0
var _gh := 0
var _height := PackedFloat32Array()
var _cover := PackedByteArray()   # bit 0: woods; bits 1-2: 0 dry, 1 rough bank, 2 ford, 3 deep water


func _build_grid() -> void:
	_grid = Rect2(-Vector2(GRID_MARGIN, GRID_MARGIN), SIZE + Vector2(GRID_MARGIN, GRID_MARGIN) * 2.0)
	_gw = int(_grid.size.x / GRID) + 1
	_gh = int(_grid.size.y / GRID) + 1
	_height = PackedFloat32Array()
	_height.resize(_gw * _gh)
	_height.fill(0.0)
	_cover = PackedByteArray()
	_cover.resize(_gw * _gh)
	_cover.fill(0)
	var lo := chunk_of(_grid.position - Vector2(1400, 1400))
	var hi := chunk_of(_grid.end + Vector2(1400, 1400))
	for cy in range(lo.y, hi.y + 1):
		for cx in range(lo.x, hi.x + 1):
			var f := features(Vector2i(cx, cy))
			for hill in f["hills"]:
				var hc: Vector2 = hill[0]
				var hr: float = hill[1]
				var hh: float = hill[2]
				_splat(hc, hr, func(i: int, p: Vector2) -> void:
					var t := clampf(1.0 - p.distance_to(hc) / hr, 0.0, 1.0)
					_height[i] += hh * t * t * (3.0 - 2.0 * t))
			for fo in f["forests"]:
				var fc: Vector2 = fo[0]
				var fr: float = fo[1]
				_splat(fc, fr, func(i: int, p: Vector2) -> void:
					if in_wood(fo, p):
						_cover[i] |= 1)
	if river.size() > 1:
		for k in river.size():
			_splat(river[k], 90.0, func(i: int, p: Vector2) -> void:
				if (_cover[i] >> 1) != 0:
					return
				var d := river_distance(p)
				var w := 0
				if d < 30.0:
					w = 2 if at_ford(p) else 3
				elif d < 60.0 and not at_ford(p):
					w = 1   # the cut banks of the river
				_cover[i] |= w << 1)


## Calls fn(index, cell centre) for every grid cell within r of c.
func _splat(c: Vector2, r: float, fn: Callable) -> void:
	var x0 := maxi(int((c.x - r - _grid.position.x) / GRID), 0)
	var x1 := mini(int((c.x + r - _grid.position.x) / GRID) + 1, _gw - 1)
	var y0 := maxi(int((c.y - r - _grid.position.y) / GRID), 0)
	var y1 := mini(int((c.y + r - _grid.position.y) / GRID) + 1, _gh - 1)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			fn.call(y * _gw + x, _grid.position + Vector2(x, y) * GRID)


## Height in metres, smoothly between grid points.
func height_at(p: Vector2) -> float:
	var g := (p - _grid.position) / GRID
	if g.x < 0.0 or g.y < 0.0 or g.x >= _gw - 1 or g.y >= _gh - 1:
		return elevation(p)
	var x := int(g.x)
	var y := int(g.y)
	var fx := g.x - x
	var fy := g.y - y
	var i := y * _gw + x
	var top := lerpf(_height[i], _height[i + 1], fx)
	var bottom := lerpf(_height[i + _gw], _height[i + _gw + 1], fx)
	return lerpf(top, bottom, fy)


func _cell(p: Vector2) -> int:
	var g := (p - _grid.position) / GRID + Vector2(0.5, 0.5)
	if g.x < 0.0 or g.y < 0.0 or g.x >= _gw or g.y >= _gh:
		return -1
	return int(g.y) * _gw + int(g.x)


func woods_at(p: Vector2) -> bool:
	var i := _cell(p)
	return in_forest(p) if i < 0 else (_cover[i] & 1) != 0


## "" on dry ground, "bank", "ford" or "deep".
func water_at(p: Vector2) -> String:
	var i := _cell(p)
	var w: int
	if i < 0:
		if not in_river(p):
			return ""
		return "ford" if at_ford(p) else "deep"
	w = _cover[i] >> 1
	return ["", "bank", "ford", "deep"][w]


## How much the ground slows men (or horses) at p going in direction dir (a unit vector):
## the rules' slope, woods, water and rough ground, all from scripts/rules/rules.gd.
func ground_mult(p: Vector2, dir: Vector2, cav: bool) -> float:
	var grade := (height_at(p + dir * 12.5) - height_at(p - dir * 12.5)) / 25.0
	var w := water_at(p)
	return Rules.ground_mult(cav, grade, woods_at(p), "" if w == "bank" else w, w == "bank")


## Can an eye at a (eye_h metres above the ground) see something b_h tall at b? Hills,
## woods and the curve of the earth can hide it.
func can_see(a: Vector2, eye_h: float, b: Vector2, b_h: float) -> bool:
	var d := a.distance_to(b)
	var ha := height_at(a) + eye_h
	var hb := height_at(b) + b_h
	if d > Rules.horizon(ha, hb):
		return false
	if woods_at(b) and d > Rules.WOODS_SEE:
		return false
	var steps := int(d / 50.0)
	var in_woods := 0.0
	for s in range(1, steps):
		var t := float(s) / steps
		var p := a.lerp(b, t)
		if height_at(p) > lerpf(ha, hb, t):
			return false   # a hill in the way
		if woods_at(p):
			in_woods += d / steps
			if in_woods > Rules.WOODS_SEE:
				return false
	return true


func in_bounds(p: Vector2) -> bool:
	return Rect2(Vector2.ZERO, SIZE).has_point(p)


# ---------------------------------------------------------------- drawing

var _shallows: Texture2D

func _draw() -> void:
	# The ground, woods and trees are drawn square by square by the Ground child (ground.gd):
	# the ground underneath, the trees above this river.
	if river.size() > 1:
		# shallows over a gravel bar: soft-edged, broad across the stream, paler in the middle
		if _shallows == null:
			var g := Gradient.new()
			g.set_color(0, Color(1, 1, 1, 0.8))
			g.set_color(1, Color(1, 1, 1, 0))
			g.add_point(0.55, Color(1, 1, 1, 0.5))
			var t := GradientTexture2D.new()
			t.gradient = g
			t.fill = GradientTexture2D.FILL_RADIAL
			t.fill_from = Vector2(0.5, 0.5)
			t.fill_to = Vector2(1.0, 0.5)
			_shallows = t
		for f in fords:
			draw_texture_rect(_shallows, Rect2(f - Vector2(75, 50), Vector2(150, 100)), false, Color(0.58, 0.54, 0.42, 0.75))
			draw_texture_rect(_shallows, Rect2(f - Vector2(40, 28) + Vector2(6, -4), Vector2(80, 56)), false, Color(0.66, 0.61, 0.48, 0.5))


## A line through the same points, with 6 more between each two on a Catmull-Rom curve,
## so the river bends smoothly. (The rules use the points themselves; the curve strays
## from the straight lines between them by a metre or two at most.)
static func _smooth(pts: PackedVector2Array) -> PackedVector2Array:
	if pts.size() < 3:
		return pts
	var out := PackedVector2Array()
	for i in pts.size() - 1:
		var p0 := pts[maxi(i - 1, 0)]
		var p1 := pts[i]
		var p2 := pts[i + 1]
		var p3 := pts[mini(i + 2, pts.size() - 1)]
		for k in 7:
			var t := k / 7.0
			var t2 := t * t
			var t3 := t2 * t
			out.append(0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3))
	out.append(pts[pts.size() - 1])
	return out
