extends SceneTree
## The body module loads, keeps bodies apart and counts touches by edge.
func _init() -> void:
	var c = ClassDB.instantiate("Crowd")
	if c == null:
		print("FAIL: no Crowd class"); quit(1); return
	# two lines of 10 foot, facing each other 3 m apart; they walk together
	c.group(1, 0, 0, 10, 0.3, 0.0, 1.0)
	c.group(2, 1, 0, 10, 0.3, 0.0, 1.0)
	var sl := PackedFloat32Array()
	for i in 10:
		sl.append_array([-4.5 + i, 0.0, 0.0])
	c.slots(1, sl)
	c.slots(2, sl)
	for t in 60:
		# each anchor walks to the middle (they would overlap if nothing stopped them)
		var a1 := Vector2(-1.5 + minf(t * 0.13, 2.0), 0.0)
		var a2 := Vector2(1.5 - minf(t * 0.13, 2.0), 0.0)
		c.anchors(PackedFloat32Array([1, a1.x, a1.y, 0.0, 1.3, 0, -1, 0, 0, 0, 0.8, 10,
			2, a2.x, a2.y, PI, 1.3, 0, -1, 0, 0, 0, 0.8, 10]))
		c.step(0.1)
	var b1: PackedFloat32Array = c.bodies(1)
	var b2: PackedFloat32Array = c.bodies(2)
	var minsep := 99.0
	for i in 10:
		for j in 10:
			minsep = minf(minsep, Vector2(b1[i*3], b1[i*3+1]).distance_to(Vector2(b2[j*3], b2[j*3+1])))
	print("closest across: ", minsep, " (bodies 0.6 m: should be ~0.6)")
	print("contacts: ", c.contacts())
	print("report 1: ", c.report(1))
	# speed: 40,000 men in 40 groups of 1,000 in ranks, two sides meeting
	c.clear()
	var g := 0
	for s in 2:
		for k in 20:
			g += 1
			c.group(g, s, 0, 1000, 0.3, 0.0, 1.0)
			var l := PackedFloat32Array()
			for i in 1000:
				l.append_array([-62.5 + (i % 125) * 1.0, -6.0 + (i / 125) * 1.5, 0.0])
			c.slots(g, l)
	var an := PackedFloat32Array()
	for q in 40:
		var s := q / 20
		var y := 18.0 if s == 0 else -18.0
		an.append_array([q + 1, (q % 20) * 130.0, y, -PI / 2 if s == 0 else PI / 2, 1.3, 0, -1, 0, 0, 0, 0.8, 10])
	c.anchors(an)
	c.step(0.1)
	for t in 100:
		for q in 40:
			an[q * 11 + 2] += -0.13 if q < 20 else 0.13
		c.anchors(an)
		c.step(0.1)
	var t0 := Time.get_ticks_usec()
	for t in 50:
		for q in 40:
			an[q * 11 + 2] += -0.13 if q < 20 else 0.13
		c.anchors(an)
		c.step(0.1)
	print("40,000 men: ", (Time.get_ticks_usec() - t0) / 50000.0, " ms a step")
	var touch := 0
	var con: PackedFloat32Array = c.contacts()
	for q in con.size() / 6:
		touch += int(con[q * 6 + 2])
	var r1: PackedFloat32Array = c.report(1)
	print("group 1 men behind their places: ", r1[2], " m on average, ", r1[3], " off by over 0.5 m")
	print("front strikers: ", touch, " in ", con.size() / 6, " records")
	quit(0)
