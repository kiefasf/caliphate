extends SceneTree
## The guidebook's pictures (Game Design 13.1), taken from the game itself: the armies drawn
## up, a front fight close in, riders on a group's rear with its danger bar past the mark, a
## group's orders, and a messenger riding. Saved whole; the book crops them.
## Run: --path . --script res://tests/guide_plates.gd -- <folder>


func _initialize() -> void:
	_run.call_deferred()
	create_timer(150.0).timeout.connect(quit)


func _shot(out: String, name: String) -> void:
	for i in 20:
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
	b.paused = true
	b.ais.clear()
	b.victory_rules = false
	for n in current_scene.get_children():   # the interface off: the pictures show the field
		if n is CanvasLayer:
			n.visible = false
	# the armies drawn up
	var mid := Vector2.ZERO
	for x in b.units:
		mid += x.pos
		x.spotted = true
	mid /= b.units.size()
	cam.position = mid
	cam._set_zoom(0.62)
	await _shot(out, "p_armies")

	var u = null
	var e = null
	var r = null
	for x in b.units:
		if u == null and x.side == 0 and x.type == "infantry":
			u = x
		elif e == null and x.side == 1 and x.type == "infantry":
			e = x
		elif r == null and x.side == 1 and x.type == "mobile":
			r = x
	# a messenger riding with an order
	b.messengers = true
	b.paused = false
	b.command({"kind": "move", "unit": u.id, "pos": u.pos + u.facing() * 40.0, "angle": u.angle, "fast": false})
	b.advance(9.0)
	b.paused = true
	cam.position = u.pos - u.facing() * 60.0
	cam._set_zoom(2.2)
	await _shot(out, "p_messenger")
	b.messengers = false

	for x in b.units:
		if x.side == 1 and x != e and x != r:
			x.state = "gone"
			x.pos = Vector2(-90000 - x.id * 500, -90000)
	e.angle = u.angle + PI
	e.pos = u.pos + u.facing() * (u.depth() * 0.5 + e.depth() * 0.5 + 0.3)
	r.pos = u.pos + u.facing().orthogonal() * 400.0
	b.advance(120.0)
	cam.position = u.pos + Vector2(0, -20)
	cam._set_zoom(2.6)
	await _shot(out, "p_front")

	b.running_rules = false
	r.angle = u.angle
	r.pos = u.pos - u.facing() * (u.depth() * 0.5 + r.depth() * 0.5 + 0.3)
	r.engage = "hold"
	b.advance(1.0)
	for x in b.units:   # (no group picked out in the picture)
		x.selected = false
	cam.position = u.pos + Vector2(0, 4)
	cam._set_zoom(2.6)
	await _shot(out, "p_rear")
	# the same in the other group look, to compare (the look is put back as it was)
	var was: bool = b.worn
	b.worn = not was
	await _shot(out, "p_rear_other_look")
	b.worn = was
	for n in current_scene.get_children():
		if n is CanvasLayer:
			n.visible = true
	for i in 3:
		await process_frame
	var ct: Transform2D = b.get_viewport().get_canvas_transform()
	b.popup.open(u, ct * u.pos, b._screen_rect(u))
	await _shot(out, "p_popup")
	quit()
