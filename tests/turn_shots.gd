extends SceneTree
## The friend's view, turned round (Game Design 14a), at every distance.
## Run: --path . --script res://tests/turn_shots.gd -- <folder>

func _initialize() -> void:
	_run.call_deferred()
	create_timer(120.0).timeout.connect(quit)

func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 30:
		await process_frame
	var cam: Camera2D = null
	var battle = null
	var mini = null
	for n in current_scene.get_children():
		if n is Camera2D:
			cam = n
		if "units" in n:
			battle = n
		if n.has_method("flip"):
			mini = n
	battle.me = 1
	cam.turned = true
	for u in battle.units:
		u.spotted = true
		u.identified = true
	var line := Vector2.ZERO
	var gen := Vector2.ZERO
	var n := 0
	for u in battle.units:
		if u.side == 1 and u.type == "infantry":
			line += u.pos
			n += 1
			gen = u.gen_pos
	line /= n
	# the friend's line marching south, so arrows show
	for u in battle.units:
		if u.side == 1 and u.type == "infantry":
			battle.command({"kind": "move", "unit": u.id, "pos": u.pos + Vector2(0, 300), "angle": u.angle, "fast": false})
	var camp: Rect2 = mini.camps[1]
	var shots := [["t0_men", line + Vector2(0, 4), 50.0], ["t1_general", gen, 30.0], ["t2_open", line + Vector2(0, 9), 24.0],
		["t3_close", line, 8.0], ["t4_mid", line + Vector2(0, 300), 1.8], ["t5_far", line + Vector2(0, 900), cam.min_zoom],
		["t6_camp", camp.get_center(), 4.0], ["t7_river", battle.field.river[battle.field.river.size() / 2], 6.0]]
	for s in shots:
		cam.position = s[1]
		cam._set_zoom(s[2])
		cam._clamp()
		for i in 25:
			await process_frame
		root.get_texture().get_image().save_png(out.path_join("%s.png" % s[0]))
	# straight down too
	cam.set_tilted(false)
	cam.position = line
	cam._set_zoom(8.0)
	for i in 25:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join("t8_flat.png"))
	quit()
