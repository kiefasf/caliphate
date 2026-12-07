extends SceneTree
## For reviewing a build by eye: an AI-vs-AI battle, with pictures at set battle times, far
## and close, centred on where the armies are. Prints what each group is doing.
## Run: --path . --script res://tests/review_shots.gd -- <folder>

const TIMES := [0.0, 600.0, 1500.0, 2400.0, 3600.0, 7200.0]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	# optional second argument: stop after this many minutes of battle
	var until := float(OS.get_cmdline_user_args()[1]) * 60.0 if OS.get_cmdline_user_args().size() > 1 else INF
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 10:
		await process_frame
	var battle = null
	var cam: Camera2D = null
	for n in current_scene.get_children():
		if "units" in n:
			battle = n
		if n is Camera2D:
			cam = n
	battle.add_ai(0)
	battle.paused = true
	var worst := 0.0
	var worst_text := ""
	for t in TIMES:
		if t > until:
			break
		while battle.time < t and battle.winner == -1:
			battle._step()
			if posmod(roundi(battle.time / 0.1), 100) == 0:   # every 10 s: how deep do any two groups overlap?
				for i in battle.units.size():
					for j in range(i + 1, battle.units.size()):
						var a = battle.units[i]
						var b = battle.units[j]
						if a.is_active() and b.is_active():
							var dd: float = battle._depth(a, b)
							if dd > worst:
								worst = dd
								worst_text = "%s %s and %s %s at %s" % [a.side, a.name, b.side, b.name, battle.time_text()]
		var c := Vector2.ZERO
		var n := 0
		for u in battle.units:
			if u.state != "gone":
				c += u.pos
				n += 1
		c /= maxf(n, 1)
		for zoom in [0.25, 1.2]:
			cam.position = c
			cam.zoom = Vector2(zoom, zoom)
			for i in 4:
				await process_frame
			root.get_texture().get_image().save_png(out.path_join("t%04d_z%s.png" % [int(t / 60.0), str(zoom)]))
		print("--- %s winner %d   deepest overlap so far %.2f m (%s)" % [battle.time_text(), battle.winner, worst, worst_text])
		for u in battle.units:
			print("  side %d %-16s %-8s men %4d  pos (%5d,%5d)  angle %.2f  touches %d" % [u.side, u.name, u.state, int(u.men), int(u.pos.x), int(u.pos.y), u.angle, u.touches.size()])
		if battle.winner != -1:
			break
	quit()
