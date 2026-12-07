extends SceneTree
## A clip of the mobile unit riding a route close up, to judge whether it moves as a loose stream.
## Frames every 0.2 s of battle time. Run: --path . --script res://tests/route_clip.gd -- <folder> <zoom>

func _initialize() -> void:
	_run.call_deferred()
	create_timer(400.0).timeout.connect(quit)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0]
	var zoom := float(args[1]) if args.size() > 1 else 3.0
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
	b.victory_rules = false
	b.ais.clear()
	b.paused = true
	var m = null
	for x in b.units:
		if x.side == 0 and x.type == "mobile":
			m = x
	var right := Vector2.from_angle(m.angle + PI / 2.0)
	var fwd: Vector2 = m.facing()
	# out to the right, then a long sweeping bend forward round the end of the line
	var p0: Vector2 = m.pos + right * (m.width() * 0.5 + 20.0)
	var path: Array = []
	for i in 21:
		path.append(p0 + right * (i * 15.0))
	var c: Vector2 = path.back()
	for i in range(1, 60):
		var a := i / 59.0 * PI / 2.0
		path.append(c + right * sin(a) * 200.0 + fwd * (1.0 - cos(a)) * 200.0)
	var e: Vector2 = path.back()
	for i in range(1, 40):
		path.append(e + fwd * (i * 15.0))
	b.command({"kind": "route", "unit": m.id, "path": path})
	var left: float = b.Rules.ORDER_DELAY + 140.0
	while left > 0.0:
		b.advance(minf(left, 10.0))
		left -= 10.0
	cam._set_zoom(zoom)
	for f in 120:
		cam.position = m.pos - m.facing() * 50.0
		b.advance(0.2)
		for k in 3:
			await process_frame
		root.get_texture().get_image().save_png(out.path_join("f%03d.png" % f))
	quit()
