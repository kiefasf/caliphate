extends SceneTree
## Where your groups are going (6.3, 16 Dec 2026) in pictures: three groups of ours ordered forward, each its place a soft
## glowing outline on the ground and a fainter way to it (one still waiting for its messenger, fainter); a fourth being
## placed beside them with the Move rectangle; then near, as they walk.
## Run: --resolution 1600x900 --path . --script res://tests/mark_shots.gd -- <folder>


func _initialize() -> void:
	_run.call_deferred()
	create_timer(180.0).timeout.connect(quit)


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
	b.ais = []
	var mine: Array = []
	for x in b.units:
		if x.side == b.me and x.type == "infantry":
			mine.append(x)
	var f: Vector2 = mine[0].facing()
	var side := Vector2.from_angle(mine[0].angle + PI / 2.0)
	mine.sort_custom(func(p, q): return p.pos.dot(side) < q.pos.dot(side))
	print("ours: ", mine.size(), " ", mine.map(func(x): return [x.name, x.pos]))
	# three ordered 90 m forward, the middle one 15 m further and a little across
	var ordered: Array = mine.slice(0, 3)
	var tgt: Array = []
	for i in 3:
		var p: Vector2 = ordered[i].pos + f * (90.0 + (15.0 if i == 1 else 0.0)) + side * (12.0 if i == 1 else 0.0)
		tgt.append(p)
		b.command({"kind": "move", "unit": ordered[i].id, "pos": p, "angle": ordered[i].angle, "fast": false})
		if i == 1:
			b.advance(30.0)   # (the first two delivered; the third still on its way)
	b.advance(2.0)
	for x in ordered:
		print(x.name, " has_move ", x.has_move, " on way ", b.order_on_way(x, "move") != null)
	var u = mine[3] if mine.size() > 3 else mine[0]
	var mid: Vector2 = (tgt[0] + tgt[2]) * 0.5
	cam.position = mid - f * 30.0
	cam._set_zoom(2.2)
	await _shot(out, "m1_ordered")
	b.order_mode = {"kind": "move", "unit": u}
	b.dbg_mouse = tgt[2] + side * (ordered[2].width() * 0.5 + u.width() * 0.5 + 10.0) + (u.pos - ordered[2].pos).dot(f) * f
	cam.position = (tgt[1] + b.dbg_mouse) * 0.5 - f * 30.0
	await _shot(out, "m2_placing_the_next")
	cam.position = tgt[2] - f * 10.0
	cam._set_zoom(6.0)
	await _shot(out, "m2b_close")
	b.order_mode = {}
	b.dbg_mouse = Vector2.INF
	b.advance(40.0)
	cam.position = tgt[0] - f * 25.0
	cam._set_zoom(0.9)
	await _shot(out, "m3_near")
	quit()
