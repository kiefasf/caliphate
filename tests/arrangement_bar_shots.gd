extends SceneTree
## The Arrangement tab's shapes as long bars (17 Dec 2026), each with Details (the shape with this group's men, and the
## damage section, empty for now) and Apply. Pictures: the tab closed, then Wedge's details open, then Hollow Square's
## and Circle's, then the Line's (the shape they stand in).
## Run: --path . --resolution 1600x900 --script res://tests/arrangement_bar_shots.gd -- <folder>


func _initialize() -> void:
	_run.call_deferred()
	create_timer(120.0).timeout.connect(quit)


func _shot(out: String, name: String) -> void:
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("shot ", name)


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
	var u = null
	for x in b.units:
		if x.side == 0 and x.type == "infantry" and u == null:
			u = x
	cam.position = u.pos + Vector2(-500, 150)
	cam._set_zoom(1.0)
	for i in 10:
		await process_frame
	var ct: Transform2D = b.get_viewport().get_canvas_transform()
	b.popup.open(u, ct * u.pos, b._screen_rect(u))
	b.popup._tab = 4
	b.popup._fill()
	b.popup.reset_size()
	await _shot(out, "a1_arrangement_tab")
	for f in [["wedge"], ["square"], ["circle"], ["line"], ["lbend"], ["echelon"], ["bowl"], ["column"]]:
		b.popup._shape_open = {}
		for k in f:
			b.popup._shape_open[k] = true
			b.popup._shape_seen = k
		b.popup._fill()
		b.popup.reset_size()
		await _shot(out, "a2_details_" + "_".join(f))
	quit()
