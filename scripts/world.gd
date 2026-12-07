extends Node2D
## Generates and draws the map: ground, river, roads, city wall, buildings, fields.
## Everything is drawn with simple shapes for now; painted tiles replace this later.

const MAP_SIZE := Vector2(4000, 3000)
const CITY_CENTER := Vector2(2000, 1500)
const WALL_RADIUS := 640.0

var rng := RandomNumberGenerator.new()
var river := PackedVector2Array()
var roads: Array[PackedVector2Array] = []
var blobs: Array = []        # [position, radius, color]
var fields: Array[Rect2] = []
var buildings: Array[Dictionary] = []  # {type, rect, color}
var gates: Array[Vector2] = []

# Places the people use.
var houses: Array[Rect2] = []
var workshops: Array[Rect2] = []
var palace := Rect2()
var mosque := Rect2()
var market := Rect2()
var barracks := Rect2()
var patrol_points := PackedVector2Array()

var _house_colors := [Color("e3d3ac"), Color("d9c49a"), Color("ccb68a"), Color("e8dcc0"), Color("d6bf94")]
var _awning_colors := [Color("b5432f"), Color("d08a2e"), Color("3f7d6e"), Color("8b5a9e"), Color("c9b037")]


func generate(seed_value: int) -> void:
	rng.seed = seed_value
	river = PackedVector2Array()
	roads.clear()
	blobs.clear()
	fields.clear()
	buildings.clear()
	gates.clear()
	houses.clear()
	workshops.clear()
	patrol_points = PackedVector2Array()

	_make_ground()
	_make_river()
	_make_roads()
	_make_landmarks()
	_make_workshops()
	_make_houses()
	_make_fields()
	_make_villages()
	_make_patrols()
	queue_redraw()


# ---------------------------------------------------------------- generation

func _make_ground() -> void:
	var greens := [Color("9aa55a"), Color("a7b065"), Color("8e9a4f"), Color("b5b678"), Color("c9b98a")]
	for i in 2200:
		var c: Color = greens[rng.randi() % greens.size()]
		c.a = 0.18
		blobs.append([_rand_point(Rect2(Vector2.ZERO, MAP_SIZE)), rng.randf_range(30, 140), c])
	for i in 700:
		var bush := Color("5f6b33")
		bush.a = 0.55
		blobs.append([_rand_point(Rect2(Vector2.ZERO, MAP_SIZE)), rng.randf_range(2.5, 6.0), bush])


func _make_river() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = rng.randi()
	noise.frequency = 0.0015
	var y := -40.0
	while y <= MAP_SIZE.y + 40.0:
		var x := CITY_CENTER.x - 1050.0 + noise.get_noise_1d(y) * 380.0
		river.append(Vector2(x, y))
		y += 50.0


func _make_roads() -> void:
	var base_angle := rng.randf_range(0, TAU)
	for i in 4:
		var angle := base_angle + i * TAU / 4.0 + rng.randf_range(-0.3, 0.3)
		var noise := FastNoiseLite.new()
		noise.seed = rng.randi()
		noise.frequency = 0.004
		var line := PackedVector2Array()
		var p := CITY_CENTER
		var step := 0
		while Rect2(Vector2(-50, -50), MAP_SIZE + Vector2(100, 100)).has_point(p):
			line.append(p)
			var a := angle + noise.get_noise_1d(step * 40.0) * 0.6
			p += Vector2.from_angle(a) * 40.0
			step += 1
		roads.append(line)
		# A gate where the road crosses the wall.
		for pt in line:
			if pt.distance_to(CITY_CENTER) >= WALL_RADIUS:
				gates.append(pt)
				break


func _make_landmarks() -> void:
	palace = Rect2(CITY_CENTER - Vector2(85, 65), Vector2(170, 130))
	_add_building("palace", palace, Color("dccaa2"))
	mosque = _place_near(CITY_CENTER + Vector2(250, -60), Vector2(130, 130))
	_add_building("mosque", mosque, Color("efe6cf"))
	market = _place_near(CITY_CENTER + Vector2(-20, 220), Vector2(220, 100))
	_add_building("market", market, Color("c8a979"))
	barracks = _place_near(CITY_CENTER + Vector2(-270, -170), Vector2(140, 80))
	_add_building("barracks", barracks, Color("b49c74"))


func _make_workshops() -> void:
	for i in 8:
		var r := _try_place(CITY_CENTER, 220.0, 420.0, Vector2(52, 40), 300)
		if r.has_area():
			workshops.append(r)
			_add_building("workshop", r, Color("bfa27a"))


func _make_houses() -> void:
	var placed := 0
	var attempts := 0
	while placed < 190 and attempts < 6000:
		attempts += 1
		var size := Vector2(rng.randf_range(24, 44), rng.randf_range(24, 40))
		var r := _try_place(CITY_CENTER, 140.0, WALL_RADIUS - 40.0, size, 1)
		if r.has_area():
			houses.append(r)
			_add_building("house", r, _house_colors[rng.randi() % _house_colors.size()])
			placed += 1


func _make_fields() -> void:
	var attempts := 0
	while fields.size() < 34 and attempts < 3000:
		attempts += 1
		var size := Vector2(rng.randf_range(110, 220), rng.randf_range(80, 160))
		var angle := rng.randf_range(0, TAU)
		var dist := rng.randf_range(WALL_RADIUS + 120, WALL_RADIUS + 700)
		var r := Rect2(CITY_CENTER + Vector2.from_angle(angle) * dist - size / 2.0, size)
		var c := r.get_center()
		if not Rect2(Vector2.ZERO, MAP_SIZE).encloses(r):
			continue
		if _dist_to_line(c, river) < 40.0 + size.length() / 2.0:
			continue
		if _near_roads(c, 20.0 + size.length() / 2.0):
			continue
		if _overlaps(r.grow(10)) or _overlaps_field(r.grow(10)):
			continue
		fields.append(r)


func _make_villages() -> void:
	for v in 2:
		var center := CITY_CENTER + Vector2.from_angle(rng.randf_range(0, TAU)) * rng.randf_range(1050, 1250)
		center = center.clamp(Vector2(200, 200), MAP_SIZE - Vector2(200, 200))
		for i in 14:
			var size := Vector2(rng.randf_range(22, 36), rng.randf_range(22, 34))
			var r := _try_place(center, 0.0, 150.0, size, 40)
			if r.has_area():
				houses.append(r)
				_add_building("house", r, _house_colors[rng.randi() % _house_colors.size()])


func _make_patrols() -> void:
	for road in roads:
		for pt in road:
			if pt.distance_to(CITY_CENTER) < WALL_RADIUS + 60.0:
				patrol_points.append(pt)
	for i in 24:
		patrol_points.append(CITY_CENTER + Vector2.from_angle(i * TAU / 24.0) * (WALL_RADIUS - 22.0))


# ---------------------------------------------------------------- placement helpers

func _add_building(type: String, rect: Rect2, color: Color) -> void:
	buildings.append({"type": type, "rect": rect, "color": color})


## Tries random spots in a ring around center until one is free. Returns an empty Rect2 on failure.
func _try_place(center: Vector2, min_dist: float, max_dist: float, size: Vector2, tries: int) -> Rect2:
	for t in tries:
		var p := center + Vector2.from_angle(rng.randf_range(0, TAU)) * rng.randf_range(min_dist, max_dist)
		var r := Rect2(p - size / 2.0, size)
		if _is_free(r):
			return r
	return Rect2()


## Places a fixed building at the wanted spot, nudging it if a road runs through it.
func _place_near(wanted: Vector2, size: Vector2) -> Rect2:
	for t in 200:
		var jitter := Vector2.ZERO if t == 0 else Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * (20.0 + t * 2.0)
		var r := Rect2(wanted + jitter - size / 2.0, size)
		if _is_free(r):
			return r
	return Rect2(wanted - size / 2.0, size)


func _is_free(r: Rect2) -> bool:
	var c := r.get_center()
	if not Rect2(Vector2.ZERO, MAP_SIZE).encloses(r):
		return false
	if _dist_to_line(c, river) < 45.0 + r.size.length() / 2.0:
		return false
	if _near_roads(c, 12.0 + r.size.length() / 2.0):
		return false
	var d := c.distance_to(CITY_CENTER)
	if absf(d - WALL_RADIUS) < 14.0 + r.size.length() / 2.0:
		return false
	return not _overlaps(r.grow(7)) and not _overlaps_field(r.grow(7))


func _overlaps(r: Rect2) -> bool:
	for b in buildings:
		if (b["rect"] as Rect2).intersects(r):
			return true
	return false


func _overlaps_field(r: Rect2) -> bool:
	for f in fields:
		if f.intersects(r):
			return true
	return false


func _near_roads(p: Vector2, dist: float) -> bool:
	for road in roads:
		if _dist_to_line(p, road) < dist:
			return true
	return false


func _dist_to_line(p: Vector2, line: PackedVector2Array) -> float:
	var best := INF
	for i in range(line.size() - 1):
		var c := Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1])
		best = minf(best, p.distance_to(c))
	return best


func _rand_point(r: Rect2) -> Vector2:
	return Vector2(rng.randf_range(r.position.x, r.end.x), rng.randf_range(r.position.y, r.end.y))


## A random point inside a rectangle, for people walking to a place.
func point_in(r: Rect2, margin: float = 6.0) -> Vector2:
	var inner := r.grow(-margin)
	if not inner.has_area():
		inner = r
	return _rand_point(inner)


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, MAP_SIZE), Color("a3a861"))
	for b in blobs:
		draw_circle(b[0], b[1], b[2])

	# Sandy ground inside the city.
	draw_circle(CITY_CENTER, WALL_RADIUS, Color("cdb88a"))
	draw_circle(CITY_CENTER, WALL_RADIUS - 40.0, Color(0.85, 0.76, 0.58, 0.5))

	for f in fields:
		_draw_field(f)

	for road in roads:
		draw_polyline(road, Color("8a7350"), 24.0, true)
		draw_polyline(road, Color("c9ad7c"), 17.0, true)

	draw_polyline(river, Color("4b6f7c"), 46.0, true)
	draw_polyline(river, Color("6f9fad"), 36.0, true)
	draw_polyline(river, Color(0.75, 0.88, 0.9, 0.35), 10.0, true)

	# City wall with gates.
	draw_arc(CITY_CENTER, WALL_RADIUS, 0.0, TAU, 160, Color("6e5a3a"), 14.0, true)
	draw_arc(CITY_CENTER, WALL_RADIUS, 0.0, TAU, 160, Color("b39a6c"), 9.0, true)
	for g in gates:
		draw_rect(Rect2(g - Vector2(18, 18), Vector2(36, 36)), Color("6e5a3a"))
		draw_rect(Rect2(g - Vector2(13, 13), Vector2(26, 26)), Color("c9ad7c"))

	for b in buildings:
		_draw_building(b)


func _draw_field(f: Rect2) -> void:
	var base := Color("b9a85a") if int(f.position.x) % 2 == 0 else Color("8fa04a")
	draw_rect(f, base)
	var y := f.position.y + 6.0
	while y < f.end.y - 3.0:
		draw_line(Vector2(f.position.x + 4, y), Vector2(f.end.x - 4, y), base.darkened(0.18), 2.0)
		y += 9.0
	draw_rect(f, base.darkened(0.35), false, 2.0)


func _draw_building(b: Dictionary) -> void:
	var r: Rect2 = b["rect"]
	var col: Color = b["color"]
	var c := r.get_center()
	draw_rect(Rect2(r.position + Vector2(5, 6), r.size), Color(0, 0, 0, 0.22))  # shadow
	draw_rect(r, col)
	match b["type"]:
		"house":
			draw_rect(r.grow(-minf(r.size.x, r.size.y) * 0.3), col.darkened(0.12))
		"palace":
			draw_rect(r.grow(-22), Color("7f9a55"))           # garden courtyard
			draw_circle(c, 12.0, Color("6f9fad"))              # fountain
			for corner in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
				draw_circle(corner, 11.0, col.darkened(0.2))   # towers
		"mosque":
			var court := Rect2(r.position + Vector2(8, 8), Vector2(r.size.x * 0.45, r.size.y - 16))
			draw_rect(court, Color("e0d2ad"))
			var hall_center := Vector2(r.position.x + r.size.x * 0.72, c.y)
			draw_circle(hall_center, r.size.y * 0.24, Color("4f7f74"))
			draw_circle(hall_center - Vector2(6, 6), r.size.y * 0.1, Color(1, 1, 1, 0.25))
			draw_circle(r.position + Vector2(10, 10), 9.0, Color("f6f0df"))  # minaret
			draw_arc(r.position + Vector2(10, 10), 9.0, 0.0, TAU, 20, col.darkened(0.35), 2.0)
		"market":
			var cols := 6
			var w := (r.size.x - 14.0) / cols
			for row in 2:
				for i in cols:
					var stall := Rect2(r.position + Vector2(7 + i * w, 10 + row * (r.size.y * 0.5)), Vector2(w - 5, r.size.y * 0.32))
					draw_rect(stall, _awning_colors[(i + row * 2) % _awning_colors.size()])
		"barracks":
			var y := r.position.y + 14.0
			while y < r.end.y - 8.0:
				draw_line(Vector2(r.position.x + 8, y), Vector2(r.end.x - 8, y), col.darkened(0.25), 3.0)
				y += 14.0
		"workshop":
			draw_circle(c + Vector2(r.size.x * 0.2, 0), 7.0, Color("3d3128"))  # forge / kiln
	draw_rect(r, col.darkened(0.4), false, 2.0)
