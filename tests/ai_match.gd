extends SceneTree
## The enemy general against a player who stands still, against the old AI, or against himself.
## Prints when each group runs. Run: --headless --path . --script res://tests/ai_match.gd -- <still|old|smart> [nolure] [old]

const OldAI = preload("res://tests/old_ai.gd")
const SmartAI = preload("res://scripts/battle/enemy_ai.gd")


func _initialize() -> void:
	_run.call_deferred()
	create_timer(600.0).timeout.connect(quit)


func _run() -> void:
	var args: Array = OS.get_cmdline_user_args()
	var mode: String = args[0] if args.size() > 0 else "still"
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 30:
		await process_frame
	var b = null
	for n in current_scene.get_children():
		if "units" in n:
			b = n
	for a in args:
		if a.begins_with("seed="):
			b.start(int(a.substr(5)))
			print("seed %s" % a.substr(5))
	b.paused = true
	b.ais.clear()
	var enemy = OldAI.new() if "old" in args.slice(1) else SmartAI.new()
	enemy.battle = b
	enemy.side = 1
	if "nolure" in args and "lure" in enemy:
		enemy.lure = false
	if "debug" in args:
		enemy.debug = true
	b.ais.append(enemy)
	if mode == "old":
		var p = OldAI.new()
		p.battle = b
		p.side = 0
		b.ais.append(p)
	elif mode == "smart":
		var p = SmartAI.new()
		p.battle = b
		p.side = 0
		b.ais.append(p)
	var was := {}
	var first_contact := -1.0
	while b.winner < 0 and b.time < 3600.0:
		b._step()
		if first_contact < 0.0:
			for u in b.units:
				if not u.engaged.is_empty():
					first_contact = b.time
					print("%5.0f s  first contact" % b.time)
					break
		if "trace" in args and posmod(b.step_count, 300) == 0 and b.time > first_contact - 30.0 and first_contact > 0.0:
			print("---- %.0f s" % b.time)
			for u in b.units:
				if u.state == "gone":
					continue
				var at = u.attack_target
				print("   %s %-14s %-8s (%4.0f,%4.0f) men %4d tgt %s%s col %s both %s near %.0f" % ["Y" if u.side == 0 else "H", u.name, u.state, u.pos.x, u.pos.y, int(u.men), at.name if at != null else "-", " chasing" if u.chasing else "", u.col, u.both, b._nearest_enemy_dist(u)])
		for u in b.units:
			var st: String = u.state
			if was.get(u.id, "") != st and (st == "routing" or st == "gone" or (was.get(u.id, "") == "routing" and st != "gone")):
				print("%5.0f s  %s %-14s %s  (%d men)" % [b.time, "yours" if u.side == 0 else "his  ", u.name, st, int(u.men)])
			was[u.id] = st
	print("end at %.0f s, winner %d" % [b.time, b.winner])
	for s in 2:
		var lost: Vector2 = b.dead_wounded(s)
		print("  side %d: %d of %d men put out" % [s, int(lost.x + lost.y), b.men_start(s)])
	quit()
