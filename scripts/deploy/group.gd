extends RefCounted
## One group of soldiers. Every man has a place on the ground.
## The men only move when the player orders it (a new formation, facing or
## position): after a short delay they walk to their new places at a real walking pace.

const Rules = preload("res://scripts/rules/rules.gd")

var kind := "infantry"
var men := 0
var ranks := 1            # the formation they have been ordered into
var center := Vector2.ZERO
var rot := 0.0            # 0 = front faces up the map
var pos := PackedVector2Array()    # where each man stands right now
var dest := PackedVector2Array()   # the place he has been ordered to take
var wait := 0.0           # seconds until the men start moving on the last order
var moving := false
var ground := 1.0          # how much the ground slows the group right now (1 = open level grass)
var poly := PackedVector2Array()   # outline of the formation being formed
var halo := PackedVector2Array()   # that outline grown by the keep-clear gap


## Puts the group on the ground already standing in formation (deployed that way).
func setup(k: String, n: int, r: int, c: Vector2, angle: float, gap: float) -> void:
	kind = k
	men = n
	ranks = clampi(r, 1, n)
	center = c
	rot = angle
	_set_outline(gap)
	dest = _slots()
	pos = dest.duplicate()
	wait = 0.0
	moving = false


## The player orders a new formation, facing and/or position.
## Each man is given the nearest sensible new place, keeping files in order from
## left to right, so nobody crosses the whole group.
func order(r: int, c: Vector2, angle: float, gap: float) -> void:
	ranks = clampi(r, 1, men)
	center = c
	rot = angle
	_set_outline(gap)
	dest = _assign(_slots())
	wait = Rules.ORDER_DELAY
	moving = true


## Moves the men on by dt seconds. With a field, the ground slows them by the rules: the
## group keeps together, so it goes at the pace of the slowest of its first, middle and
## last man.
func update(dt: float, field = null) -> void:
	if not moving:
		return
	if wait > 0.0:
		wait -= dt
		if wait > 0.0:
			return
		dt = -wait   # the part of this step after the men started
		wait = 0.0
	ground = 1.0
	if field != null:
		for i in [0, men / 2, men - 1]:
			var to := dest[i] - pos[i]
			if to.length() > 0.01:
				ground = minf(ground, field.ground_mult(pos[i], to.normalized(), Rules.KINDS[kind]["cav"]))
	var step := Rules.walk_speed(kind) * ground * dt
	var all_there := true
	for i in men:
		var p := pos[i]
		var d := dest[i]
		if p != d:
			p = p.move_toward(d, step)
			pos[i] = p
			if p != d:
				all_there = false
	moving = not all_there


## Seconds until the group is fully formed: the order delay plus the time for the man
## with the furthest to go.
func time_left() -> float:
	if not moving:
		return 0.0
	var far := 0.0
	for i in men:
		far = maxf(far, pos[i].distance_to(dest[i]))
	return wait + far / (Rules.walk_speed(kind) * ground)


## Where the men are on average (for the badge).
func middle() -> Vector2:
	if not moving:
		return center
	var sum := Vector2.ZERO
	for p in pos:
		sum += p
	return sum / maxi(men, 1)


func contains(p: Vector2) -> bool:
	return Geometry2D.is_point_in_polygon(p, poly)


func _set_outline(gap: float) -> void:
	poly = Rules.poly_of(kind, men, ranks, center, rot)
	halo = Geometry2D.offset_polygon(poly, gap, Geometry2D.JOIN_MITER)[0]


## Every place in the formation, in slot order (front rank left to right, then the next).
func _slots() -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(men)
	for i in men:
		out[i] = center + Rules.slot_local(kind, men, ranks, i).rotated(rot)
	return out


## Gives each man a place in the new formation. Men are taken left to right (as seen
## facing the new front) and fill the new files left to right; within a file the man
## further forward takes the place further forward. Cheap, and nobody crosses the group.
func _assign(slots: PackedVector2Array) -> PackedVector2Array:
	var files := Rules.files_of(men, ranks)
	var inv := -rot
	var local_x := PackedFloat32Array()
	var local_y := PackedFloat32Array()
	local_x.resize(men)
	local_y.resize(men)
	for i in men:
		var l := (pos[i] - center).rotated(inv)
		local_x[i] = l.x
		local_y[i] = l.y
	var order_x: Array = range(men)
	order_x.sort_custom(func(a: int, b: int) -> bool: return local_x[a] < local_x[b])

	# slots of each file, front to back
	var file_slots: Array = []
	file_slots.resize(files)
	for f in files:
		file_slots[f] = []
	for i in men:
		file_slots[i % files].append(i)

	var out := PackedVector2Array()
	out.resize(men)
	var taken := 0
	for f in files:
		var slot_ids: Array = file_slots[f]
		var n := slot_ids.size()
		var chosen: Array = order_x.slice(taken, taken + n)
		taken += n
		chosen.sort_custom(func(a: int, b: int) -> bool: return local_y[a] < local_y[b])
		for j in n:
			out[chosen[j]] = slots[slot_ids[j]]
	return out
