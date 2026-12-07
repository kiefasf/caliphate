extends Node2D
## Before the battle: the player places their troops on their side of the field.
##
## New groups: pick a troop type (or a saved formation) in the sidebar, set the exact
## number of men and ranks; the cursor becomes the formation with every man as a dot.
## Click empty ground in your area to place it: the men stand there already formed.
##
## Placed groups: click one to select it. It can then be ordered to change the
## formation (ranks), turn (Q/E), or move (right-click the ground). The men walk to their
## new places at a real pace, after a short delay while the order reaches them.
## Time runs during deployment; the speed buttons in the sidebar change how fast.
## 1 unit = 1 metre.

const Rules = preload("res://scripts/rules/rules.gd")
const Group = preload("res://scripts/deploy/group.gd")
const Symbols = preload("res://scripts/deploy/symbols.gd")
const Parchment = preload("res://scripts/ui/parchment.gd")

const KINDS := Rules.KINDS
const ORDER := Rules.ORDER
const GAP := 10.0                              # metres that must stay empty between groups
const ZONE := Rect2(400, 3200, 7200, 1500)     # where the player may deploy
const TURN_STEP := PI / 12.0                   # Q/E turn by 15 degrees
const SPEEDS := [0.0, 1.0, 4.0, 10.0, 30.0]    # time speed choices (0 = paused)
const FORMATIONS_FILE := "user://formations.json"

var field
var camera: Camera2D
var show_markers := true   # group symbols on the map (M); off shows only what is really there
var ui_width := 320.0          # the sidebar covers this much of the right side

var groups: Array = []         # placed groups (group.gd)
var selected = null            # the selected placed group, or null
var formations: Array = []     # saved shapes: {kind, men, ranks}

# the new group on the cursor
var active := ""               # troop type on the cursor, "" when not placing
var count := 0
var ranks := 1
var rot := 0.0                 # 0 = front faces up the map, toward the enemy
var problem := ""              # why the cursor's group or move can't go here ("" = it can)
var message := ""              # last refusal, shown in the sidebar
var over_ui := false
var mouse_world := Vector2.ZERO
var test_mouse = null          # tests set a world position here instead of the real mouse

var time := 0.0                # seconds since deployment began
var speed := 1.0

var side_color := Color("2f7d3a")


func _ready() -> void:
	load_formations()


# ================================================================ new groups

func remaining(kind: String) -> int:
	var used := 0
	for g in groups:
		if g.kind == kind:
			used += g.men
	return int(KINDS[kind]["total"]) - used


func placed_men() -> int:
	var n := 0
	for g in groups:
		n += g.men
	return n


func begin(kind: String) -> void:
	var left := remaining(kind)
	if left <= 0:
		return
	select(null)
	if active != kind:
		active = kind
		ranks = KINDS[kind]["ranks"]
		count = mini(left, 1000)
	set_count(count)


## Starts placing a saved formation, exactly as saved.
func begin_formation(f: Dictionary) -> void:
	if remaining(f["kind"]) < int(f["men"]):
		message = "Not enough %s left for that formation" % String(KINDS[f["kind"]]["label"]).to_lower()
		return
	select(null)
	active = f["kind"]
	count = f["men"]
	ranks = f["ranks"]


func cancel() -> void:
	active = ""


func set_count(n: int) -> void:
	if active == "":
		return
	count = clampi(n, 1, remaining(active))
	ranks = clampi(ranks, 1, count)


func set_ranks(n: int) -> void:
	if active == "":
		return
	ranks = clampi(n, 1, count)


func clear_all() -> void:
	groups.clear()
	selected = null


func _place() -> void:
	var g = Group.new()
	g.setup(active, count, ranks, mouse_world, rot, GAP)
	groups.append(g)
	var left := remaining(active)
	if left <= 0:
		cancel()
	else:
		set_count(mini(count, left))


# ================================================================ placed groups: orders

func select(g) -> void:
	selected = g
	message = ""


## Orders the selected group into a new depth (and so width).
func order_ranks(n: int) -> void:
	if selected == null:
		return
	n = clampi(n, 1, selected.men)
	if n == selected.ranks:
		return
	_order(selected, n, selected.center, selected.rot)


func order_turn(by: float) -> void:
	if selected != null:
		_order(selected, selected.ranks, selected.center, selected.rot + by)


func order_move(to: Vector2) -> void:
	if selected != null:
		_order(selected, selected.ranks, to, selected.rot)


func _order(g, r: int, c: Vector2, angle: float) -> void:
	var why := _check(g.kind, g.men, r, c, angle, g)
	if why != "":
		message = why
		return
	message = ""
	g.order(r, c, angle, GAP)


## Sends the selected group back to the reserve (before battle only).
func withdraw_selected() -> void:
	if selected != null:
		groups.erase(selected)
		selected = null


func _group_at(p: Vector2):
	for i in range(groups.size() - 1, -1, -1):
		if groups[i].contains(p):
			return groups[i]
	return null


# ================================================================ saved formations

func save_formation(kind: String, men: int, r: int) -> void:
	for f in formations:
		if f["kind"] == kind and int(f["men"]) == men and int(f["ranks"]) == r:
			return   # already saved
	formations.append({"kind": kind, "men": men, "ranks": r})
	_write_formations()


func delete_formation(i: int) -> void:
	formations.remove_at(i)
	_write_formations()


func load_formations() -> void:
	formations.clear()
	if not FileAccess.file_exists(FORMATIONS_FILE):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(FORMATIONS_FILE))
	if data is Array:
		for f in data:
			if f is Dictionary and KINDS.has(f.get("kind", "")):
				formations.append({"kind": f["kind"], "men": int(f["men"]), "ranks": int(f["ranks"])})


func _write_formations() -> void:
	var file := FileAccess.open(FORMATIONS_FILE, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(formations, "  "))


static func formation_text(f: Dictionary) -> String:
	var s := Rules.size_of(f["kind"], f["men"], f["ranks"])
	return "%d %s, %d deep\n%s wide, %s deep" % [f["men"], String(KINDS[f["kind"]]["label"]).to_lower(),
		f["ranks"], Rules.metres_text(s.x), Rules.metres_text(s.y)]


# ================================================================ checks

## Can a formation stand here? "" if yes, otherwise the reason.
## `moving` is the group being ordered, which may overlap where it stands now.
func _check(kind: String, men: int, r: int, center: Vector2, angle: float, moving = null) -> String:
	var poly := Rules.poly_of(kind, men, r, center, angle)
	for p in poly:
		if not ZONE.has_point(p):
			return "Outside your deployment area"
	for g in groups:
		if g != moving and not Geometry2D.intersect_polygons(g.halo, poly).is_empty():
			return "Too close to another group (keep %d m clear)" % int(GAP)
	# sample the ground under the formation every ~20 m for water
	var s := Rules.size_of(kind, men, r)
	var nx := maxi(2, ceili(s.x / 20.0))
	var ny := maxi(2, ceili(s.y / 20.0))
	for i in nx + 1:
		for j in ny + 1:
			var local := Vector2(-s.x / 2.0 + s.x * i / nx, -s.y / 2.0 + s.y * j / ny)
			var p := center + local.rotated(angle)
			if field.in_river(p) and not field.at_ford(p):
				return "Men can't stand in the river"
	return ""


## Text for the label that follows the cursor.
func info_text() -> String:
	if over_ui:
		return ""
	if active != "":
		var s := Rules.size_of(active, count, ranks)
		var t := "%d %s\n%d men wide, %d ranks deep\n%s wide, %s deep" % [
			count, String(KINDS[active]["label"]).to_lower(), Rules.files_of(count, ranks), ranks,
			Rules.metres_text(s.x), Rules.metres_text(s.y)]
		if problem != "":
			t += "\n" + problem
		return t
	if selected != null:
		var d: float = selected.center.distance_to(mouse_world)
		var t := "Right-click: march here (%s, about %s)" % [Rules.metres_text(d),
			Rules.time_text(Rules.ORDER_DELAY + d / Rules.walk_speed(selected.kind))]
		if problem != "":
			t += "\n" + problem
		return t
	return ""


# ================================================================ time and input

func _process(delta: float) -> void:
	var dt := delta * speed
	time += dt
	for g in groups:
		g.update(dt, field)

	mouse_world = get_global_mouse_position() if test_mouse == null else test_mouse
	var vp := get_viewport().get_visible_rect().size
	over_ui = test_mouse == null and get_viewport().get_mouse_position().x > vp.x - ui_width
	if active != "":
		problem = _check(active, count, ranks, mouse_world, rot)
	elif selected != null:
		problem = _check(selected.kind, selected.men, selected.ranks, mouse_world, selected.rot, selected)
	else:
		problem = ""
	queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	# Left button: press and drag moves the map (the camera does that); a click without
	# dragging places a new group or selects one, on release.
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if not over_ui:
				get_viewport().gui_release_focus()
			return
		var dragged: bool = camera != null and bool(camera.get("left_dragged"))
		if over_ui or dragged:
			return
		if active != "":
			if problem == "":
				_place()
			else:
				message = problem
		else:
			select(_group_at(mouse_world))
		return

	if event is InputEventMouseButton and event.pressed and not over_ui:
		if (event as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT:
			if active != "":
				cancel()
			elif selected != null:
				order_move(mouse_world)
		return

	if event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_Q:
				if active != "":
					rot -= TURN_STEP
				else:
					order_turn(-TURN_STEP)
			KEY_E:
				if active != "":
					rot += TURN_STEP
				else:
					order_turn(TURN_STEP)
			KEY_ESCAPE:
				cancel()
				select(null)
			KEY_SPACE:
				speed = 1.0 if speed == 0.0 else 0.0
			KEY_F:
				focus_army()
			KEY_M:
				show_markers = not show_markers


## Glides the camera back to the army: every group placed, or the deployment area if none.
func focus_army() -> void:
	if camera == null:
		return
	var area := ZONE
	if not groups.is_empty():
		area = Rect2(groups[0].poly[0], Vector2.ZERO)
		for g in groups:
			for p in g.poly:
				area = area.expand(p)
	camera.focus_on(area)


# ================================================================ drawing

func _zoom() -> float:
	return get_viewport().get_canvas_transform().get_scale().x


func _view_rect() -> Rect2:
	var inv := get_viewport().get_canvas_transform().affine_inverse()
	var vp := get_viewport().get_visible_rect().size
	return Rect2(inv * Vector2.ZERO, Vector2.ZERO).expand(inv * vp).grow(10.0)


func _draw() -> void:
	var z := _zoom()
	var px := 1.0 / z   # one screen pixel in metres
	var view := _view_rect()

	# deployment area
	draw_rect(ZONE, Color(1, 1, 0.85, 0.08))
	var c := [ZONE.position, Vector2(ZONE.end.x, ZONE.position.y), ZONE.end, Vector2(ZONE.position.x, ZONE.end.y)]
	for i in 4:
		draw_dashed_line(c[i], c[(i + 1) % 4], Color(0.23, 0.15, 0.07, 0.8), 2.0 * px, 14.0 * px)
	draw_set_transform(ZONE.position + Vector2(8, -10) * px, 0.0, Vector2(px, px))
	draw_string(Parchment.TITLE_FONT, Vector2.ZERO, "Your deployment area", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color("3b2611"))
	draw_set_transform(Vector2.ZERO)

	# keep-clear halos, while placing or ordering
	if active != "" or selected != null:
		for g in groups:
			if g != selected:
				_draw_closed(g.halo, Color(0.23, 0.15, 0.07, 0.35), px)

	for g in groups:
		_draw_group(g, z, view)

	_draw_scale_bar(z, view)

	if over_ui:
		return
	if active != "":
		var col := Color(0.25, 0.6, 0.25) if problem == "" else Color(0.8, 0.15, 0.15)
		_draw_preview(active, count, ranks, mouse_world, rot, col, z, view)
	elif selected != null:
		# where the selected group would stand if ordered to march here
		var col := Color(0.25, 0.6, 0.25, 0.6) if problem == "" else Color(0.8, 0.15, 0.15, 0.6)
		_draw_closed(Rules.poly_of(selected.kind, selected.men, selected.ranks, mouse_world, selected.rot), col, 2.0 * px)


func _draw_closed(poly: PackedVector2Array, col: Color, width: float) -> void:
	var closed := poly.duplicate()
	closed.append(poly[0])
	draw_polyline(closed, col, width)


func _draw_group(g, z: float, view: Rect2) -> void:
	var px := 1.0 / z
	var col := side_color
	# the place they have been ordered to: solid once formed, dashed while forming
	var fill := col
	fill.a = 0.18
	draw_colored_polygon(g.poly, fill)
	if g.moving:
		for i in 4:
			draw_dashed_line(g.poly[i], g.poly[(i + 1) % 4], col.darkened(0.4), 1.5 * px, 6.0 * px)
	else:
		_draw_closed(g.poly, col.darkened(0.5), 1.5 * px)
		draw_line(g.poly[0], g.poly[1], col.lightened(0.5), 3.0 * px)   # the front
	if g == selected:
		_draw_closed(Geometry2D.offset_polygon(g.poly, 4.0 * px, Geometry2D.JOIN_MITER)[0], Color(1.0, 0.93, 0.6), 2.5 * px)

	var k: Dictionary = KINDS[g.kind]
	if not g.moving and float(k["frontage"]) < 1.5 * px:
		# men closer together than a pixel and a half: shade the block by how much of the
		# ground they cover, which is what all their faint pixels would add up to
		var dot := minf(float(k["frontage"]), float(k["rank_depth"])) * 0.55
		var c := col.darkened(0.35)
		c.a *= (dot * dot) / (float(k["frontage"]) * float(k["rank_depth"]))
		draw_colored_polygon(g.poly, c)
	else:
		_draw_men(g.kind, g.pos, g.rot, col.darkened(0.35), z, view)

	var mid: Vector2 = g.middle()
	_draw_badge(mid, g.kind, g.men, col, z, _marker_alpha(g.poly, z))
	if g.moving:
		var label := "Order received: %s" % Rules.time_text(g.time_left()) if g.wait > 0.0 else "Forming up: %s" % Rules.time_text(g.time_left())
		_draw_note(mid, label, z)


## Every man: a dot from afar; up close a man (round) or a horse with its rider.
func _draw_men(kind: String, points: PackedVector2Array, angle: float, col: Color, z: float, view: Rect2) -> void:
	var px := 1.0 / z
	var cav: bool = KINDS[kind]["cav"]
	if z < 6.0:
		# True size: a man takes about 0.55 m (a horse and rider about 1 m) seen from above.
		# Once a man is smaller than a pixel he is drawn as a pixel made fainter by how much
		# of it he really covers, so a far-off army looks as big and as dense as it really is.
		var k: Dictionary = KINDS[kind]
		var dot := minf(float(k["frontage"]), float(k["rank_depth"])) * 0.55
		var c := col
		if dot < px:
			c.a *= maxf((dot / px) * (dot / px), 0.02)
			dot = px
		var half := Vector2(dot, dot) / 2.0
		for p in points:
			if view.has_point(p):
				draw_rect(Rect2(p - half, Vector2(dot, dot)), c)
		return
	var outline := Color(0.96, 0.92, 0.78)   # light rim so men stand out on grass
	var fwd := Vector2(0, -1).rotated(angle)
	var side := Vector2(1, 0).rotated(angle)
	for p in points:
		if not view.has_point(p):
			continue
		if cav:
			# the horse seen from above: a long body along the facing, the rider on it
			var body := PackedVector2Array([p + fwd * 1.1 + side * 0.25, p + fwd * 1.1 - side * 0.25,
				p - fwd * 1.0 - side * 0.33, p - fwd * 1.0 + side * 0.33])
			draw_colored_polygon(body, Color(0.42, 0.3, 0.2))
			draw_circle(p + fwd * 0.1, 0.28, col)
			draw_arc(p + fwd * 0.1, 0.28, 0.0, TAU, 12, outline, 1.5 * px)
		else:
			draw_circle(p, 0.3, col)
			draw_arc(p, 0.3, 0.0, TAU, 12, outline, 1.5 * px)



func _draw_preview(kind: String, men: int, r: int, center: Vector2, angle: float, col: Color, z: float, view: Rect2) -> void:
	var px := 1.0 / z
	var poly := Rules.poly_of(kind, men, r, center, angle)
	var fill := col
	fill.a = 0.22
	draw_colored_polygon(poly, fill)
	var pts := PackedVector2Array()
	pts.resize(men)
	for i in men:
		pts[i] = center + Rules.slot_local(kind, men, r, i).rotated(angle)
	_draw_men(kind, pts, angle, col.darkened(0.35), z, view)
	_draw_closed(poly, col.darkened(0.5), 1.5 * px)
	draw_line(poly[0], poly[1], col.lightened(0.5), 3.0 * px)
	_draw_badge(center, kind, men, col, z, _marker_alpha(poly, z))


## Map markers are for finding groups when they are too small to see. They fade out as the
## formation grows on screen (the men themselves are then the picture), and M hides them all.
func _marker_alpha(poly: PackedVector2Array, z: float) -> float:
	if not show_markers:
		return 0.0
	var r := Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		r = r.expand(p)
	var on_screen := maxf(r.size.x, r.size.y) * z   # pixels
	return 1.0 - smoothstep(70.0, 160.0, on_screen)


func _draw_badge(at: Vector2, kind: String, men: int, col: Color, z: float, alpha := 1.0) -> void:
	if alpha <= 0.01:
		return
	var k := clampf(z * 3.0, 0.6, 1.0) / z
	draw_set_transform(at, 0.0, Vector2(k, k))
	var box := Rect2(-18, -12, 36, 24)
	var ink := col.darkened(0.3)
	ink.a = alpha
	var sym := col.darkened(0.45)
	sym.a = alpha
	draw_rect(box, Color(0.94, 0.89, 0.75, 0.95 * alpha))
	draw_rect(box, ink, false, 2.0)
	Symbols.draw(self, kind, box.grow(-4), sym, 2.0)
	if z >= 0.3:   # numbers only once close enough to read them apart
		draw_string(Parchment.BOLD_FONT, Vector2(-40, 30), str(men), HORIZONTAL_ALIGNMENT_CENTER, 80, 14, Color(0.23, 0.15, 0.07, alpha))
	draw_set_transform(Vector2.ZERO)


## A scale bar in the bottom-left corner of the view: a round number of metres.
func _draw_scale_bar(z: float, view: Rect2) -> void:
	var px := 1.0 / z
	var want := 140.0 * px   # about 140 pixels long
	var mag := pow(10.0, floor(log(want) / log(10.0)))
	var metres := mag
	for m in [1.0, 2.0, 5.0, 10.0]:
		if m * mag <= want:
			metres = m * mag
	var start := Vector2(view.position.x + 30.0 * px, view.end.y - 34.0 * px)
	var ink := Color(0.23, 0.15, 0.07, 0.9)
	var paper := Color(0.94, 0.89, 0.75, 0.85)
	draw_rect(Rect2(start - Vector2(12, 26) * px, Vector2(metres + 24.0 * px, 38.0 * px)), paper)
	draw_line(start, start + Vector2(metres, 0), ink, 3.0 * px)
	draw_line(start - Vector2(0, 5) * px, start + Vector2(0, 5) * px, ink, 2.0 * px)
	draw_line(start + Vector2(metres, -5 * px), start + Vector2(metres, 5 * px), ink, 2.0 * px)
	var text := "%d km" % int(metres / 1000.0) if metres >= 1000.0 else "%s m" % (str(int(metres)) if metres >= 1.0 else str(metres))
	draw_set_transform(start + Vector2(0, -8) * px, 0.0, Vector2(px, px))
	draw_string(Parchment.BODY_FONT, Vector2.ZERO, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, ink)
	draw_set_transform(Vector2.ZERO)


## A small parchment note under a group (e.g. how long until it is formed).
func _draw_note(at: Vector2, text: String, z: float) -> void:
	var px := 1.0 / z
	draw_set_transform(at + Vector2(0, 44) * px, 0.0, Vector2(px, px))
	var w := Parchment.BODY_FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 16
	draw_rect(Rect2(-w / 2.0, -14, w, 24), Color(0.94, 0.89, 0.75, 0.92))
	draw_rect(Rect2(-w / 2.0, -14, w, 24), Color(0.29, 0.17, 0.06, 0.7), false, 1.0)
	draw_string(Parchment.BODY_FONT, Vector2(-w / 2.0 + 8, 4), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color("3b2611"))
	draw_set_transform(Vector2.ZERO)
