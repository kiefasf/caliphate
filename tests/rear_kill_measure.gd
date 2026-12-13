extends SceneTree
## Riders charging a foot group's back (found 13 Dec 2026: "multiple horses hitting the back line
## only kills one man in total each 1.5 seconds"): each second, the riders whose fronts touch its
## back, the men put out (by the rules: each striker 40 a minute), the men's bodies actually gone.
## Run: --headless --path . --script res://tests/rear_kill_measure.gd

const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Unit = preload("res://scripts/battle/unit.gd")
const UnitTypes = preload("res://scripts/battle/unit_types.gd")

const AT := Vector2(4000, 2600)


func _initialize() -> void:
	_run.call_deferred()


func _unit(b, side: int, type: String, men: int, ranks: int, pos: Vector2, angle: float):
	var u = Unit.new()
	u.setup(b.units.size(), side, type, "%s %d" % [type, b.units.size()], UnitTypes.TYPES, float(men) / float(UnitTypes.TYPES[type]["men"]))
	u.ranks = ranks
	u.pos = pos
	u.angle = angle
	b.units.append(u)
	return u


func _run() -> void:
	var field = BattlefieldScript.new()
	root.add_child(field)
	var b = BattleScript.new()
	b.field = field
	b.messengers = false
	root.add_child(b)
	await process_frame
	b.set_process(false)
	b.start(4242)
	b.units.clear()
	b.ais.clear()
	b.pairs.clear()
	b.victory_rules = false
	var mode: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "charge"
	var foot = _unit(b, 1, "mobile" if mode == "riders" else "infantry", 1200 if mode != "riders" else 600, 8 if mode != "riders" else 4, AT, PI / 2.0)   # facing down (south); its back is north
	var riders = _unit(b, 0, "mobile", int(OS.get_cmdline_user_args()[1]) if OS.get_cmdline_user_args().size() > 1 else 400, 4, AT + Vector2(0, -foot.depth() * 0.5 - 150.0), PI / 2.0)
	if mode == "pinned":
		# our infantry already at grips with its front
		var ours = _unit(b, 0, "infantry", 1200, 8, AT + Vector2(0, foot.depth() + 0.6), -PI / 2.0)
		b.bodies = BattleScript.Bodies.new(b)
		b._step()
		b.command({"kind": "attack", "unit": ours.id, "target": foot.id, "fast": false})
		for i in 600:
			b._step()
		print("pinned: %s against %s, %d touches" % [foot.state, ours.state, foot.touches.size()])
	if b.bodies == null:
		b.bodies = BattleScript.Bodies.new(b)
	b._step()
	if mode == "route" or mode == "pinroute":
		b.command({"kind": "route", "unit": riders.id, "path": [riders.pos, foot.pos + Vector2(0, -foot.depth() * 0.5 + 1.0)]})
	else:
		b.command({"kind": "attack", "unit": riders.id, "target": foot.id, "fast": true})
	var t0: float = b.time
	var last_men: float = foot.men
	var last_bodies: int = b.bodies.crowd.bodies(foot.id).size() / 3
	var started := -1.0
	while b.time - t0 < 350.0:
		for i in 5:
			var was_at: PackedFloat32Array = b.bodies.crowd.bodies(riders.id)
			b._step()
			var now_at: PackedFloat32Array = b.bodies.crowd.bodies(riders.id)
			if was_at.size() == now_at.size():
				var jump := 0.0
				var who := 0
				var many := 0
				for j in now_at.size() / 3:
					var dd := INF
					for k in was_at.size() / 3:
						dd = minf(dd, Vector2(now_at[j * 3], now_at[j * 3 + 1]).distance_to(Vector2(was_at[k * 3], was_at[k * 3 + 1])))
					if dd > 2.0:
						many += 1
					if dd > jump:
						jump = dd
						who = j
				if jump > 2.0:
					print("JUMP t=%.1f  %d bodies appeared more than 2 m from any body a step before, most %.1f m (man %d)  col %s" % [b.time - t0, many, jump, who, riders.col])
		var strikers := 0.0
		var edge := ""
		for t in foot.touches:
			if t["foe"] == riders and t["foe_men"] > 0.0:
				strikers += t["foe_men"]
				edge += "%s:%.0f " % [b._edge_for(foot, t["edge"]), t["foe_men"]]
		var bodies_n: int = b.bodies.crowd.bodies(foot.id).size() / 3
		if strikers > 0.0 and started < 0.0:
			started = b.time
		if started >= 0.0:
			print("%5.1f s  riders striking %3.0f (%s)  put out this half second %6.2f (rules: %6.2f)  bodies gone this half second %3d  foot %s, bar %.0f%%" % [b.time - started, strikers, edge.strip_edges(), last_men - foot.men, strikers * 40.0 / 120.0, last_bodies - bodies_n, foot.state, foot.bar * 100.0])
		last_men = foot.men
		last_bodies = bodies_n
		if mode == "route" and int(b.time * 2.0) % 4 == 0:
			var at: PackedFloat32Array = b.bodies.crowd.bodies(riders.id)
			var pl = BattleScript.Ride.line_men(riders.type, riders.count(), riders.shape(), riders.pos, riders.angle)
			var s := ""
			for i in [0, 100, 200, 390]:
				s += " man %d at (%.0f,%.0f) place (%.0f,%.0f);" % [i, at[i * 3], at[i * 3 + 1], pl[i].x, pl[i].y]
			var ys := 0.0
			var ymax := -INF
			for i in at.size() / 3:
				ys += at[i * 3 + 1]
				ymax = maxf(ymax, at[i * 3 + 1])
			print("   head y %.0f, front rider y %.0f, riders mean y %.0f, speed %.1f m/s, pace %s, state %s" % [riders.pos.y + riders.d * 0.5 * sin(riders.angle), ymax, ys / (at.size() / 3), riders.speed_now, riders.pace, riders.state])
			var near := 0
			var front_far := 0.0
			var fs: int = BattleScript.Rules.files_of(riders.count(), riders.shape())
			for i in at.size() / 3:
				if at[i * 3 + 1] > foot.pos.y - foot.depth() * 0.5 - 2.0:
					near += 1
			for i in mini(fs, at.size() / 3):
				front_far = maxf(front_far, Vector2(at[i * 3], at[i * 3 + 1]).distance_to(Vector2(pl[i].x, pl[i].y)))
			var within := [0, 0, 0]
			var hd: float = riders.pos.y + riders.d * 0.5
			for i in at.size() / 3:
				var dy: float = hd - at[i * 3 + 1]
				if dy < 25.0: within[0] += 1
				if dy < 75.0: within[1] += 1
				if dy < 150.0: within[2] += 1
			var tl := 0.0
			for i in range(1, riders.trail.size()):
				tl += riders.trail[i].distance_to(riders.trail[i - 1])
			var cp := BattleScript.Ride.column_flat(riders.type, riders.count(), riders.trail, b.time, riders.id * 1.618)
			var gone_rows: int = int(b.bodies._col_wait[riders.id][1]) if b.bodies._col_wait.has(riders.id) else 100
			var off_s := ""
			if riders.col and cp.size() >= at.size():
				for i in [0, 5, 50, 150, 300, 500]:
					if i < at.size() / 3:
						off_s += " %d at (%.0f,%.0f) place (%.0f,%.0f) %.0fm%s" % [i, at[i * 3], at[i * 3 + 1], cp[i * 3], cp[i * 3 + 1], Vector2(at[i * 3], at[i * 3 + 1]).distance_to(Vector2(cp[i * 3], cp[i * 3 + 1])), "" if i / 10 < gone_rows else "(waits)"]
			print("   rider to his column place:%s" % off_s)
			print("   trail points %d, length %.0f m, rows let go %s, col_len %.0f" % [riders.trail.size(), tl, str(b.bodies._col_wait[riders.id][1]) if b.bodies._col_wait.has(riders.id) else "all", riders.col_len])
			print("   riders within 25 / 75 / 150 m behind the head: %d / %d / %d of %d" % [within[0], within[1], within[2], at.size() / 3])
			print("   files %d, riders within 2 m of his back %d, front rank furthest from his place %.0f m, shifting %s, steps up %s, mode %s" % [fs, near, front_far, b.bodies._shifting(riders), b.bodies._steps_up(riders), riders.shift_mode])
			print("   foot pos (%.0f,%.0f) depth %.1f back edge y %.0f" % [foot.pos.x, foot.pos.y, foot.depth(), foot.pos.y - foot.depth() * 0.5])
			print("   riders pos (%.0f,%.0f) angle %.0f col %s ranks %d wide %d depth %.1f shift %s t %.1f |%s" % [riders.pos.x, riders.pos.y, rad_to_deg(riders.angle), riders.col, riders.ranks, riders.wide, riders.depth(), riders.shift_mode, b.time - riders.shift_start, s])
		if started >= 0.0 and b.time - started > 30.0 and not "reform" in OS.get_cmdline_user_args():
			break
		if started >= 0.0 and "reform" in OS.get_cmdline_user_args() and int(b.time * 2.0) % 20 == 0:
			# every man of the foot against his own place in its grid (found 13 Dec 2026: after falling back
			# some stayed out of their ranks, two in one place and a gap beside them)
			var fa: PackedFloat32Array = b.bodies.crowd.bodies(foot.id)
			var fn: int = fa.size() / 3
			var lp: PackedFloat32Array = b.bodies.local_places(foot, fn, foot.reform_t < 1.0 and foot.reform_from > 0)
			var rot: float = foot.angle + PI / 2.0
			var off := 0
			var worst := 0.0
			var wi := -1
			for i in fn:
				var pl2: Vector2 = foot.pos + Vector2(lp[i * 3], lp[i * 3 + 1]).rotated(rot)
				var dd := Vector2(fa[i * 3], fa[i * 3 + 1]).distance_to(pl2)
				if dd > 0.5:
					off += 1
				if dd > worst:
					worst = dd
					wi = i
			if b.time - started > 290.0:
				for i in fn:
					var pi: Vector2 = foot.pos + Vector2(lp[i * 3], lp[i * 3 + 1]).rotated(rot)
					var bi := Vector2(fa[i * 3], fa[i * 3 + 1])
					if bi.distance_to(pi) <= 0.5:
						continue
					var loc: Vector2 = (bi - foot.pos).rotated(-rot)
					var s2 := "STUCK man %d (rank %d file %d) at local (%.2f,%.2f) place local (%.2f,%.2f), %.2f m off;" % [i, i / BattleScript.Rules.files_of(fn, foot.shape()), i % BattleScript.Rules.files_of(fn, foot.shape()), loc.x, loc.y, lp[i * 3], lp[i * 3 + 1], bi.distance_to(pi)]
					for j in fn:
						if j != i and Vector2(fa[j * 3], fa[j * 3 + 1]).distance_to(pi) < 0.6:
							var pj: Vector2 = foot.pos + Vector2(lp[j * 3], lp[j * 3 + 1]).rotated(rot)
							s2 += " on his place: man %d (%.2f m from his own place)" % [j, Vector2(fa[j * 3], fa[j * 3 + 1]).distance_to(pj)]
					print(s2)
			print("REFORM t=%.0f foot %s, %d men, %d more than 0.5 m off their place, worst %.1f m (man %d), speed %.1f, ranks %d, reform_t %.2f, shifting %s, loose %s" % [b.time - started, foot.state, fn, off, worst, wi, foot.speed_now, foot.ranks, foot.reform_t, b.bodies._shifting(foot), foot.loose])
		if started >= 0.0 and b.time - started > 300.0:
			break
	quit()
