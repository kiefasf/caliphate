extends SceneTree
## The red Move rectangle (4.5) in pictures: the rectangle behind an enemy (red, the click does nothing), and the
## rectangle ending against his front (an attack: allowed).
## Run: --path . --script res://tests/redmove_shots.gd -- <folder>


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
	b.messengers = false
	b.paused = true
	b.ais = []
	var u = b.units[2]
	var e = null
	for x in b.units:
		if x.side == 1 and x.type == "infantry" and e == null:
			e = x
	e.angle = u.angle + PI
	e.pos = u.pos + u.facing() * 120.0 + Vector2.from_angle(u.angle + PI / 2.0) * 30.0
	e.spotted = true
	e.identified = true
	b.advance(0.2)
	cam.position = u.pos + u.facing() * 90.0
	cam._set_zoom(1.6)
	b.order_mode = {"kind": "move", "unit": u}
	b.dbg_mouse = e.pos + u.facing() * 90.0
	await _shot(out, "r1_behind_red")
	b.dbg_mouse = e.pos - u.facing() * (e.depth() * 0.5 + u.depth() * 0.5 + 0.5)
	await _shot(out, "r2_against_allowed")
	quit()
