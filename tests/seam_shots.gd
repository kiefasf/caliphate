extends SceneTree
## The stair-step seam in pictures (7.3, Part 3), your drawing: a block 7 rows deep pushing the left part of a
## block 4 rows deep. Before, one row pushed, two rows, then pushed through.
## Run: --path . --script res://tests/seam_shots.gd -- <folder>

const Rules = preload("res://scripts/rules/rules.gd")


func _initialize() -> void:
	_run.call_deferred()
	create_timer(200.0).timeout.connect(quit)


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
	var g = b.units[2]   # ours: green, 4 deep
	var r = null
	for x in b.units:
		if x.side == 1 and x.type == "infantry":
			r = x
			break
	var keep = null
	for x in b.units:
		if x != g and x != r:
			if x.side == 1 and keep == null:
				keep = x
				x.pos = g.pos + Vector2(0, 3000)
				continue
			x.state = "gone"
			x.pos = Vector2(-90000 - x.id * 500, -90000)
	g.men = 160.0
	g.max_men = 160.0
	g.wide = 40
	g.ranks = 4
	r.men = 140.0
	r.max_men = 140.0
	r.wide = 20
	r.ranks = 7
	g.w = g.width()
	g.d = g.depth()
	r.w = r.width()
	r.d = r.depth()
	r.pos = g.pos + Vector2(0, 2500)
	b.advance(200.0)   # (each block forms up at its new size first: the men left over walk in from the old line)
	r.angle = g.angle + PI
	var left: Vector2 = Vector2.from_angle(g.angle - PI / 2.0)
	r.pos = g.pos + g.facing() * (g.d * 0.5 + r.d * 0.5 + 0.3) + left * (g.w * 0.25)
	r.spotted = true
	b.begin_fight(g, r)
	b.advance(0.3)
	var t_meet: float = b.time
	while not b.in_contact(g) and b.time - t_meet < 30.0:
		b.advance(0.1)
	r.stance = "push"
	cam.position = g.pos + left * g.w * 0.1 + g.facing() * 4.0
	cam._set_zoom(14.0)
	for n in current_scene.find_children("*", "", true, false):
		if n.get_script() != null and String(n.get_script().resource_path).ends_with("dust.gd"):
			n.visible = false   # (the fight's dust off for the picture, to see the men)
	b.advance(2.0)
	await _shot(out, "s0_before")
	for k in 3:
		var span: Vector2 = b._front_span(g, r)
		b._clearing(g, r, 40.0 * (span.y - span.x) / g.w + 0.001)
		r.cleared[g.id] = 0.0
		b.advance(5.0)
		await _shot(out, "s%d_%d_rows" % [k + 1, k + 1])
	var span2: Vector2 = b._front_span(g, r)
	b._clearing(g, r, 40.0 * (span2.y - span2.x) / g.w + 0.001)
	b.advance(6.0)
	await _shot(out, "s4_through")
	print(b.events.slice(-2))
	quit()
