extends SceneTree
## The Manoeuvres tab (0.6 framework) in a picture: foot walking into a new arrangement, its manoeuvres greyed, each
## saying what it needs. Run: --resolution 1600x900 --path . --script res://tests/manoeuvre_shots.gd -- <folder>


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
	var b = null
	for n in current_scene.get_children():
		if n is Camera2D:
			cam = n
		if "units" in n:
			b = n
	b.ais = []
	var u = null
	for x in b.units:
		if x.side == b.me and x.type == "infantry" and u == null:
			u = x
	b.command({"kind": "arrange", "unit": u.id, "ranks": 12})
	var t0: float = b.time
	while u.reform_t >= 1.0 and b.time - t0 < 30.0:
		b.advance(0.2)
	b.advance(1.0)
	cam.position = u.pos
	cam._set_zoom(3.0)
	b.popup.open(u, b.get_viewport().get_canvas_transform() * u.pos, b._screen_rect(u))
	b.popup._tab = 1
	b.popup._fill()
	b.popup._place()
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join("t1_forming_up.png"))
	quit()
