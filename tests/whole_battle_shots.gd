extends SceneTree
## A whole AI-against-AI battle, to check a build by eye: pictures every few minutes, far and close,
## and for every group its men, what it is doing, men strayed outside its block, and enemy men
## standing inside its block (the grid law: none may be).
## Run: --path . --script res://tests/whole_battle_shots.gd -- <folder> <seed> [every minutes]

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0]
	var sd := int(args[1])
	var every := float(args[2]) * 60.0 if args.size() > 2 else 180.0
	seed(sd)
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 10:
		await process_frame
	var b = null
	var cam: Camera2D = null
	for n in current_scene.get_children():
		if "units" in n:
			b = n
		if n is Camera2D:
			cam = n
	b.start(sd)
	b.add_ai(0)
	b.paused = true
	var next := 0.0
	var worst_in := 0
	while true:
		while b.time < next and b.winner == -1 and b.time < 7200.0:
			b._step()
		var c := Vector2.ZERO
		var n := 0
		for u in b.units:
			if u.is_active():
				c += u.pos
				n += 1
		c /= maxf(n, 1)
		for zoom in [0.3, 1.0]:
			cam.position = c
			cam.zoom = Vector2(zoom, zoom)
			for i in 4:
				await process_frame
			root.get_texture().get_image().save_png(out.path_join("s%d_t%03d_z%s.png" % [sd, int(b.time / 60.0), str(zoom)]))
		print("--- seed %d  %s  winner %d" % [sd, b.time_text(), b.winner])
		for u in b.units:
			if u.state == "gone":
				continue
			var bm: PackedFloat32Array = b.bodies.crowd.bodies(u.id)
			var f: Vector2 = u.facing()
			var s := Vector2(-f.y, f.x)
			var strayed := 0
			if u.is_active() and u.state != "routing" and not u.col and not u.loose:
				var reach: float = 0.5 * Vector2(u.width(), u.depth()).length() + 10.0
				for i in range(0, bm.size(), 3):
					if Vector2(bm[i], bm[i + 1]).distance_to(u.pos) > reach:
						strayed += 1
			var inside := 0
			if u.is_active() and u.state != "routing" and not u.col:
				for e in b.units:
					if e.side == u.side or not e.is_active():
						continue
					var em: PackedFloat32Array = b.bodies.crowd.bodies(e.id)
					for i in range(0, em.size(), 3):
						var d: Vector2 = Vector2(em[i], em[i + 1]) - u.pos
						if absf(d.dot(s)) < u.width() * 0.5 - 1.5 and absf(d.dot(f)) < u.depth() * 0.5 - 1.5:
							inside += 1
			worst_in = maxi(worst_in, inside)
			print("  side %d %-16s %-9s men %4d  %s  strayed %3d  enemy inside %3d" % [u.side, u.name, u.state, int(u.men), "column" if u.col else "%2d deep" % u.ranks, strayed, inside])
		if b.winner != -1 or b.time >= 7200.0:
			break
		next += every
	print("=== seed %d ended %s, winner %d; most enemy men inside any block at one look: %d" % [sd, b.time_text(), b.winner, worst_in])
	quit()
