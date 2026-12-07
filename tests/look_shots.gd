extends SceneTree
## For judging the look by eye (Game Design 4.8): the opening view, then closer and further.
## Run: --path . --script res://tests/look_shots.gd -- <folder>


func _initialize() -> void:
	_run.call_deferred()
	create_timer(220.0).timeout.connect(quit)   # never left hanging if a step fails


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 30:
		await process_frame
	var cam: Camera2D = null
	var battle = null
	for n in current_scene.get_children():
		if n is Camera2D:
			cam = n
		if "units" in n:
			battle = n
	var start := Vector2(cam.position)
	for u in battle.units:
		u.spotted = true   # (for the pictures: the sight rules may hide some at the start)
	var cav := Vector2.ZERO
	var arch := Vector2.ZERO
	for u in battle.units:
		if u.side == 0 and u.type == "mobile":
			cav = u.pos
		if u.side == 0 and u.type == "archers":
			arch = u.pos
	var gen: Vector2 = battle.units[0].gen_pos
	var foe := Vector2.ZERO
	for u in battle.units:
		if u.side == 1 and u.type == "infantry":
			foe = u.pos
			break
	var shots := [["0_general", gen + Vector2(0, -3), 50.0], ["0_enemy", foe, 30.0], ["1_open", start, cam.zoom.x],  ["2_close", start, 20.0], ["3_archers", arch, 50.0], ["4_riders", cav, 50.0], ["4b_infantry", start + Vector2(0, 25), 50.0], ["5_mid", start, 2.6], ["5b_mid", start, 1.8], ["6_far", start + Vector2(0, -900), cam.min_zoom]]
	for s in shots:
		cam.position = s[1]
		cam._set_zoom(s[2])
		for i in 20:
			await process_frame
		var mv = battle.get_child(0)
		var vis := []
		for l in mv.get_children():
			if l is MultiMeshInstance2D:
				vis.append(l.multimesh.visible_instance_count)
		print(s[0], " pieces ", vis, " view ", battle._view_rect(), " pos ", cam.position, " gpos ", cam.global_position, " target ", cam.get_target_position(), " centre ", cam.get_screen_center_position(), " drag ", cam.drag_horizontal_enabled, " smooth ", cam.position_smoothing_enabled, " limits ", [cam.limit_left, cam.limit_right], " ct ", battle.get_viewport().get_canvas_transform(), " vp ", battle.get_viewport().get_visible_rect(), " spotted enemies ", battle.units.filter(func(u): return u.side == 1 and u.spotted).size())
		root.get_texture().get_image().save_png(out.path_join("%s.png" % s[0]))

	# the ground from a little further: clumps and tracks
	cam.position = start + Vector2(0, -150)
	cam._set_zoom(8.0)
	for i in 20:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join("7_ground.png"))
	cam._set_zoom(3.4)
	for i in 20:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join("7b_ground.png"))
	# the next-group button, twice, from the opening view
	var mini = null
	for n in current_scene.get_children():
		if n.has_method("flip"):
			mini = n
	for k in 2:
		mini.flip(1)
		for i in 20:
			await process_frame
		root.get_texture().get_image().save_png(out.path_join("8_flip%d.png" % k))
	# dust under moving riders and foot
	for u in battle.units:
		if u.side == 0 and u.is_active():
			battle.command({"kind": "move", "unit": u.id, "pos": u.pos + u.facing() * 300.0, "angle": u.angle, "fast": true})
	battle.advance(20.0)
	for s in [["9_dust_riders", cav + Vector2(0, -60), 6.0], ["9b_dust_foot", start + Vector2(0, -40), 6.0]]:
		cam.position = s[1]
		cam._set_zoom(s[2])
		for i in 20:
			await process_frame
		root.get_texture().get_image().save_png(out.path_join("%s.png" % s[0]))
	# your camp, close and wide
	var camp: Rect2 = mini.camps[0]
	for s in [["11_camp_close", camp.get_center(), 12.0], ["11b_camp", camp.get_center(), 4.0], ["11c_camp_wide", camp.get_center(), 1.5]]:
		cam.position = s[1]
		cam._set_zoom(s[2])
		for i in 20:
			await process_frame
		root.get_texture().get_image().save_png(out.path_join("%s.png" % s[0]))
	# the river: its stony banks, and a ford
	var field = battle.field
	var bank: Vector2 = field.river[field.river.size() / 2]
	var shots2 := [["14_river_close", bank, 12.0], ["14b_river", bank, 4.0], ["14c_river_mid", bank, 1.5]]
	if not field.fords.is_empty():
		shots2.append(["14d_ford", field.fords[0], 6.0])
	for s in shots2:
		cam.position = s[1]
		cam._set_zoom(s[2])
		for i in 20:
			await process_frame
		root.get_texture().get_image().save_png(out.path_join("%s.png" % s[0]))
	# the sky: clouds from far, their shade from closer
	for s in [["15_clouds_far", start + Vector2(0, -900), cam.min_zoom], ["15b_clouds_mid", start, 1.0], ["15c_shade_close", start, 4.0]]:
		cam.position = s[1]
		cam._set_zoom(s[2])
		for i in 30:
			await process_frame
		root.get_texture().get_image().save_png(out.path_join("%s.png" % s[0]))
	quit()
