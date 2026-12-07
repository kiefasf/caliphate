extends SceneTree
## Map symbols touching, never on top of each other (Game Design 4.7.2), in the cases of your
## picture: enemy horse pushed half into an infantry line, close behind it, and standing at a slant.
## Run: --path . --script res://tests/touch_shots.gd -- <folder>

func _initialize() -> void:
	_run.call_deferred()
	create_timer(120.0).timeout.connect(quit)


func _shot(out: String, name: String) -> void:
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 30:
		await process_frame
	var cam: Camera2D = null
	var b = null
	for n in current_scene.get_children():
		if n is Camera2D:
			cam = n
		if "units" in n:
			b = n
	b.ais.clear()
	b.paused = true
	var inf = null
	var cav = null
	for u in b.units:
		u.spotted = true
		u.identified = true
		if u.side == 1 and u.type == "infantry" and inf == null:
			inf = u
		if u.side == 1 and u.type != "infantry" and u.type != "archers" and cav == null:
			cav = u
	print("inf ", inf.name, " ", inf.type, "  cav ", cav.name, " ", cav.type)
	var fw := Vector2.from_angle(inf.angle)
	var sd := fw.orthogonal()
	cam.position = inf.pos
	var cases := {
		"a_side_by_side": [inf.pos + sd * inf.width() * 0.55, inf.angle],
		"b_close_behind": [inf.pos - fw * 8.0, inf.angle],
		"c_slanted": [inf.pos + sd * inf.width() * 0.5 - fw * 5.0, inf.angle + 0.6],
		"d_facing_across": [inf.pos + sd * inf.width() * 0.55, inf.angle + PI * 0.5],
	}
	for key in cases:
		cav.pos = cases[key][0]
		cav.angle = cases[key][1]
		for z in [0.75, 0.5]:
			cam._set_zoom(z)
			await _shot(out, "%s_%s" % [key, str(z)])
			print(key, " z", z, " amount ", b._map_amount(null, z), " off ", b.map_off, " cav ", cav.id, " inf ", inf.id, " st ", cav.state, " col ", cav.col)
	quit()
