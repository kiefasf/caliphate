extends SceneTree
## In the real game window at x1 (found 13 Dec 2026: "multiple horses hitting the back line only
## kills one man in total each 1.5 seconds"; "check at x1 speed. It must real first."): our riders
## sent at an enemy group's back from 60 m behind it, the battle running frame by frame as it plays.
## Each real second (by the clock): the game seconds gone by, the riders striking its back and side,
## the men put out, the men's bodies gone.
## Run: --path . --resolution 1600x900 --script res://tests/rear_kill_x1.gd -- <folder>

var b
var cam: Camera2D


func _initialize() -> void:
	_run.call_deferred()
	if not "watch" in OS.get_cmdline_user_args():
		create_timer(240.0).timeout.connect(quit)


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 30:
		await process_frame
	for n in current_scene.get_children():
		if n is Camera2D:
			cam = n
		if "units" in n:
			b = n
	b.paused = true
	b.messengers = false
	b.ais.clear()
	var riders = null
	var foe = null
	for x in b.units:
		if x.side == b.me and x.type == "mobile":
			riders = x
		if x.side != b.me and x.type == "infantry" and foe == null:
			foe = x
	# the riders 60 m behind the enemy group, facing its back
	var back: Vector2 = -foe.facing()
	riders.pos = foe.pos + back * (foe.depth() * 0.5 + 150.0 + riders.depth() * 0.5)
	riders.angle = (-back).angle()
	riders.move_target = riders.pos
	riders.has_move = false
	b.bodies.crowd.reset(riders.id)
	cam.position = foe.pos + back * (110.0 if "far" in OS.get_cmdline_user_args() else (85.0 if "watch" in OS.get_cmdline_user_args() else 30.0))
	cam._set_zoom(1300.0 / 260.0 if not "far" in OS.get_cmdline_user_args() else (0.35 if "map" in OS.get_cmdline_user_args() else 1.2))
	b.speed = 1.0
	# (they stand in their ranks at the new spot first: a body reset puts them there at the next step;
	# found 13 Dec 2026, ordering in the same frame made them jump straight to their column places)
	b.paused = false
	for i in 120:
		await process_frame
	b.paused = true
	var how: String = OS.get_cmdline_user_args()[1] if OS.get_cmdline_user_args().size() > 1 else "attack"
	if how == "route":
		# drawn from the riders straight onto the middle of its back
		b.command({"kind": "route", "unit": riders.id, "path": [riders.pos, foe.pos + back * (foe.depth() * 0.5 - 1.0)]})
	else:
		b.command({"kind": "attack", "unit": riders.id, "target": foe.id, "fast": true})
	b.paused = false
	var t_real := Time.get_ticks_msec()
	var start_real := t_real
	var g_last: float = b.time
	var men_last: float = foe.men
	var bodies_last: int = b.bodies.crowd.bodies(foe.id).size() / 3
	var shot := 0
	var frames := 0
	while Time.get_ticks_msec() - start_real < 45000 or "watch" in OS.get_cmdline_user_args():
		if "map" in OS.get_cmdline_user_args():
			cam.position = foe.pos + back * 60.0   # (map view held still on the enemy's back)
			var zs: Array = [0.25, 0.35, 0.45, 0.6, 0.8, 1.0, 1.3]
			cam._set_zoom(zs[int((Time.get_ticks_msec() - start_real) / 1000) % zs.size()] if "zooms" in OS.get_cmdline_user_args() else 0.6)
		var was_at: PackedFloat32Array = b.bodies.crowd.bodies(riders.id)
		await process_frame
		var now_at: PackedFloat32Array = b.bodies.crowd.bodies(riders.id)
		var most := 0.0
		var many := 0
		for j in range(0, now_at.size() / 3 if not "nojump" in OS.get_cmdline_user_args() else 0, 17):
			var dd := INF
			for k in was_at.size() / 3:
				dd = minf(dd, Vector2(now_at[j * 3], now_at[j * 3 + 1]).distance_to(Vector2(was_at[k * 3], was_at[k * 3 + 1])))
			if dd > 3.0:
				many += 1
			most = maxf(most, dd)
		if most > 3.0:
			print("JUMP real %.1f s  battle %.1f  %d of the riders checked appeared more than 3 m from any rider a frame before, most %.1f m, column %s" % [(Time.get_ticks_msec() - start_real) / 1000.0, b.time, many, most, riders.col])
		frames += 1
		if Time.get_ticks_msec() - t_real >= 1000:
			t_real = Time.get_ticks_msec()
			var rear := 0.0
			var side := 0.0
			for t in foe.touches:
				if t["foe"] == riders:
					if b._edge_for(foe, t["edge"]) == "rear":
						rear += t["foe_men"]
					elif b._edge_for(foe, t["edge"]) == "side":
						side += t["foe_men"]
			var bn: int = b.bodies.crowd.bodies(foe.id).size() / 3
			print("real %2d s  game +%.2f s  frames %d  riders on its back %3.0f, side %3.0f  put out %6.2f  bodies gone %3d  %s, bar %.0f%%, riders %s, column %s" % [(t_real - start_real) / 1000, b.time - g_last, frames, rear, side, men_last - foe.men, bodies_last - bn, foe.state, foe.bar * 100.0, riders.state, riders.col])
			frames = 0
			if "map" in OS.get_cmdline_user_args():
				var ra: PackedFloat32Array = b.bodies.men_now(riders)
				var fz: Vector2 = riders.facing()
				var nn: int = ra.size() / 3
				var lo := INF
				var hi := -INF
				for j in nn:
					var pr: float = Vector2(ra[j * 3], ra[j * 3 + 1]).dot(fz)
					lo = minf(lo, pr)
					hi = maxf(hi, pr)
				var sv := "   riders %d, from head to tail %.0f m; by number, metres behind the foremost:" % [nn, hi - lo]
				for j in [0, 1, 2, 10, 50, 100, 250, 500, 750, nn - 1]:
					if j < nn:
						sv += " %d:%.0f" % [j, hi - Vector2(ra[j * 3], ra[j * 3 + 1]).dot(fz)]
				print(sv)
			if "watch" in OS.get_cmdline_user_args():
				pass
			elif shot < 40 and (t_real - start_real) / 1000 >= ((29 if "zooms" in OS.get_cmdline_user_args() else 14) if "map" in OS.get_cmdline_user_args() else 16) and ((t_real - start_real) / 1000 % 2 == 0 or "map" in OS.get_cmdline_user_args()):
				root.get_texture().get_image().save_png(out.path_join("x1_%d.png" % shot))
				shot += 1
			g_last = b.time
			men_last = foe.men
			bodies_last = bn
	quit()
