extends SceneTree
## The danger bar (Game Design 8.5) in pictures: over the groups, in the sidebar and in the
## pop-up. A quiet front fight; then his riders held on our rear (the running rules off for the
## picture, so the bar can be seen past its mark); then the same with the rules on: they fall back.
## Run: --path . --script res://tests/bar_shots.gd -- <folder>

const Rules = preload("res://scripts/rules/rules.gd")


func _initialize() -> void:
	_run.call_deferred()
	create_timer(150.0).timeout.connect(quit)


func _shot(out: String, name: String) -> void:
	for i in 20:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))


func _open(b, u) -> void:
	for i in 3:
		await process_frame
	var ct: Transform2D = b.get_viewport().get_canvas_transform()
	b.popup.open(u, ct * u.pos, b._screen_rect(u))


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
	b.ais.clear()
	b.victory_rules = false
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
	# the rest of the enemy far away; ours stay where they are (the sidebar lists them)
	for x in b.units:
		if x.side == 1 and x != e and x != r:
			x.state = "gone"
			x.pos = Vector2(-90000 - x.id * 500, -90000)
	e.angle = u.angle + PI
	e.pos = u.pos + u.facing() * (u.depth() * 0.5 + e.depth() * 0.5 + 0.3)
	e.spotted = true
	r.spotted = true
	r.pos = u.pos + u.facing().orthogonal() * 400.0
	b.advance(120.0)
	cam.position = u.pos + Vector2(0, -30)
	cam._set_zoom(2.5)
	await _shot(out, "d1_front")
	print("front: bar %.1f%%" % [100.0 * u.bar])

	# his riders on our rear, held there; the running rules off for this picture
	b.running_rules = false
	r.angle = u.angle
	r.pos = u.pos - u.facing() * (u.depth() * 0.5 + r.depth() * 0.5 + 0.3)
	r.engage = "hold"
	b.advance(1.0)
	await _open(b, u)
	await _shot(out, "d2_past_mark_popup")
	print("rear, held: bar %.1f%%  %s" % [100.0 * u.bar, u.state])
	b.popup.close()

	# the rules on: they fall back
	b.running_rules = true
	b.advance(3.0)
	cam.position = u.pos + Vector2(0, -30)
	await _shot(out, "d3_falls_back")
	print("rules on: bar %.1f%%  %s" % [100.0 * u.bar, u.state])
	quit()
