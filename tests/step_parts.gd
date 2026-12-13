extends SceneTree
## Where a battle step's time goes while 1,000 riders ride a route onto an enemy group's back and
## fight there (Game Design 3.6): each part of the step timed over every step, by phase.
## Run headless: --path . --script res://tests/step_parts.gd

var b


func _initialize() -> void:
	_run.call_deferred()


func _t(f: Callable) -> float:
	var t0 := Time.get_ticks_usec()
	f.call()
	return (Time.get_ticks_usec() - t0) / 1000.0


func _run() -> void:
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 5:
		await process_frame
	for n in current_scene.get_children():
		if "units" in n:
			b = n
	b.start(777)   # (one battle every run: the same seed)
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
	var back: Vector2 = -foe.facing()
	riders.pos = foe.pos + back * (foe.depth() * 0.5 + 150.0 + riders.depth() * 0.5)
	riders.angle = (-back).angle()
	riders.move_target = riders.pos
	riders.has_move = false
	b._step()
	b.bodies.crowd.reset(riders.id)
	for i in 20:
		b._step()
	b.command({"kind": "route", "unit": riders.id, "path": [riders.pos, foe.pos + back * (foe.depth() * 0.5 - 1.0)]})
	var parts := ["end", "first", "bodies", "second"]
	var sums := {}
	var worst := {}
	var count := {}
	var sub_sum := {}
	for s in 400:
		var phase: String = "column" if riders.col else ("fight" if riders.state == "fighting" else riders.state)
		if phase == "fight":
			var dd: bool = riders.deep_col
			if s % 10 == 0:
				print("  step %d deep_col %s" % [s, dd])
		var tt := [0.0, 0.0, 0.0, 0.0]
		if phase == "fight" or phase == "column":
			var dt := 0.1
			var sub := [
				_t(func():
					b.step_count += 1
					b.time += dt
					b._update_couriers(dt)
					b._update_generals(dt)
					b._update_orders(dt)
					b._update_reform(dt)
					b._update_bends(dt)
					for u in b.units:
						u.w = u.width()
						u.d = u.depth()),
				_t(b._find_contacts),
				_t(b._update_push),
				_t(func():
					for u in b.units:
						b._update_unit_solid(u, dt)),
				_t(func(): b._spread_columns(dt)),
				_t(func():
					if floori(b.time / b.REGRID_EVERY) != floori((b.time - dt) / b.REGRID_EVERY):
						b._mend_ranks()),
				_t(func(): b.bodies.begin(dt, true)),
				_t(b.bodies.finish),
				_t(b._step_second)]
			if not sub_sum.has(phase):
				sub_sum[phase] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
			for k in sub.size():
				sub_sum[phase][k] += sub[k]
			tt = [0.0, sub[0] + sub[1] + sub[2] + sub[3] + sub[4] + sub[5], sub[6] + sub[7], sub[8]]
		else:
			tt = [_t(b._end_step), _t(b._step_first), _t(func(): b.bodies.step(0.1)), _t(b._step_second)]
		if not sums.has(phase):
			sums[phase] = [0.0, 0.0, 0.0, 0.0]
			worst[phase] = 0.0
			count[phase] = 0
		var tot := 0.0
		for k in 4:
			sums[phase][k] += tt[k]
			tot += tt[k]
		worst[phase] = maxf(worst[phase], tot)
		count[phase] += 1
	var h := 0
	for x in b.units:
		h = hash([h, b.bodies.crowd.bodies(x.id), x.men, x.pos, x.state])
	print("battle hash %d at %.1f s" % [h, b.time])

	for ph in sums:
		var line := "%-8s %3d steps:" % [ph, count[ph]]
		for k in 4:
			line += "  %s %.2f ms" % [parts[k], sums[ph][k] / count[ph]]
		line += "  worst step %.1f ms" % worst[ph]
		print(line)
		if sub_sum.has(ph):
			var nm := ["orders etc", "contacts", "push", "unit_solid", "spread", "mend", "bodies.begin (script)", "bodies.finish (wait+script)", "second"]
			var l2 := "    "
			for k in nm.size():
				l2 += "%s %.2f  " % [nm[k], sub_sum[ph][k] / count[ph]]
			print(l2)
	quit()
