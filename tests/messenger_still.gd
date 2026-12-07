extends SceneTree
## The messenger's token frame by frame as he reaches the group, shouts, turns and rides back
## (your words: "when touching the group, they glitch around a little... Why can't it stay
## still"): the most it moves on the screen from one frame to the next, beyond his own riding.
## Run: --path . --script res://tests/messenger_still.gd -- <folder> [zoom] [tilted 1/0]

func _initialize() -> void:
	_run.call_deferred()
	create_timer(200.0).timeout.connect(quit)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0]
	var zoom := float(args[1]) if args.size() > 1 else 1.6
	var tilted := args[2] != "0" if args.size() > 2 else true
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
	for u in b.units:
		if u.side == 0 and u.name == "Infantry 3":
			inf = u
	b.command({"kind": "move", "unit": inf.id, "pos": inf.pos + Vector2.from_angle(inf.angle) * 200.0, "angle": inf.angle, "fast": false})
	var c: Dictionary = b.couriers[0]
	while c["wait"] > 0.0 or b._dist_to_block(c["pos"], inf) > 50.0:
		b._step()
	cam.set_tilted(tilted)
	cam._set_zoom(zoom)
	cam.position = c["pos"]
	for i in 6:
		await process_frame
	var last := Vector2.INF
	var worst := 0.0
	var worst_at := 0
	var k := 0
	var shot := 0
	# a step a frame: 30 game seconds at 10 steps a second, drawn every step
	while b.couriers.has(c) and k < 300:
		var before: Vector2 = c["pos"]
		b._step()
		await process_frame
		var drawn: Vector2 = c["pos"] + c.get("draw_off", Vector2.ZERO)
		if last != Vector2.INF:
			var ride: Vector2 = c["pos"] - before
			var jump: float = ((drawn - last) - ride).length() * zoom
			if jump > worst:
				worst = jump
				worst_at = k
		last = drawn
		if k % 15 == 0 and shot < 20:
			root.get_texture().get_image().get_region(Rect2i(640, 330, 320, 200)).save_png(out.path_join("f%02d.png" % shot))
			shot += 1
		k += 1
	print("zoom %.1f %s: most the token moved in a frame beyond his riding: %.1f px (frame %d of %d)" % [zoom, "tilted" if tilted else "flat", worst, worst_at, k])
	quit()
