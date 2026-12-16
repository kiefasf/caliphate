extends SceneTree
## Every foot shape seen zoomed out (17 Dec 2026: "making arrangements causes the zoomed out to look like this", and the
## blocks' shadows to fit every case), each group set straight into its shape, side by side; then the same zoomed in,
## and a Wedge that has lost 500 of its 1,200 men.
## Run: --path . --resolution 1600x900 --script res://tests/map_shape_shots.gd -- <folder>
var out := ""
var cam: Camera2D
var b = null


func _initialize() -> void:
	_run.call_deferred()
	create_timer(300.0).timeout.connect(quit)


func _shot(name: String) -> void:
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("shot ", name)


func _fresh() -> void:
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 30:
		await process_frame
	for n in current_scene.get_children():
		if n is Camera2D:
			cam = n
		if "units" in n:
			b = n
	b.messengers = false
	b.paused = true
	b.ais = []
	b.victory_rules = false


func _scene(shapes: Array, lost := {}) -> Vector2:
	await _fresh()
	var foot: Array = []
	for x in b.units:
		if x.side == b.me and x.type == "infantry":
			foot.append(x)
	var base: Vector2 = foot[0].pos
	for i in foot.size():
		var x = foot[i]
		if i >= shapes.size():
			x.state = "gone"
			x.pos = Vector2(-90000 - x.id * 500, -90000)
			continue
		x.pos = base + Vector2(170.0 * i, 0.0)
		x.has_move = false
		b.form_now(x, shapes[i])
		if lost.has(i):
			x.men = x.max_men - lost[i]
	b.bodies.place_all()
	for k in 20:
		b._step()
	b._update_visibility(true)
	return base + Vector2(170.0 * (shapes.size() - 1) * 0.5, 0.0)


func _run() -> void:
	out = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	var mid := await _scene(["wedge", "square", "circle", "column", "lbend", "echelon"])
	cam.position = mid
	cam._set_zoom(1.1)
	await _shot("m1_far_shapes_a")
	cam._set_zoom(2.2)
	cam.position = mid - Vector2(170.0 * 1.5, 0)
	await _shot("m2_near_map_wedge_square_circle")
	cam.position = mid - Vector2(170.0 * 2.5, 0)
	for zz in [3.3, 5.0]:
		if zz > 4.0:
			cam.position = mid - Vector2(170.0 * 1.5, 0)
		cam._set_zoom(zz)
		await _shot("m3_men_wedge_z%d" % roundi(zz * 10))
	mid = await _scene(["bowl", "line", "wedge", "column"], {2: 500.0})
	cam.position = mid
	cam._set_zoom(1.6)
	await _shot("m4_far_shapes_b_wedge_lost_500")
	quit()
