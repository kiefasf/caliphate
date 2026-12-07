extends SceneTree
## Debug: AI vs AI to a set time, then every touch of every group with its edges and men.
## Run: --headless --path . --script res://tests/debug_touch.gd -- <seconds>

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var until := float(OS.get_cmdline_user_args()[0]) if OS.get_cmdline_user_args().size() > 0 else 1500.0
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 10:
		await process_frame
	var battle = null
	for n in current_scene.get_children():
		if "units" in n:
			battle = n
	battle.add_ai(0)
	battle.paused = true
	while battle.time < until and battle.winner == -1:
		battle._step()
	print("--- ", battle.time_text())
	for u in battle.units:
		print("side %d %-16s %-8s men %4d pos (%d,%d) w %.0f d %.0f withdrawing %s has_move %s target %s" % [u.side, u.name, u.state, int(u.men), int(u.pos.x), int(u.pos.y), u.w, u.d, u.withdrawing, u.has_move, u.move_target])
		for t in u.touches:
			print("    touches %d %s on my %s, its %s, foe men %.1f my men %.1f paused %s" % [t["foe"].side, t["foe"].name, t["edge"], t["foe_edge"], t["foe_men"], t["my_men"], battle._paused(u, t["foe"])])
	quit()
