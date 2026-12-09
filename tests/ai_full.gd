extends SceneTree
## A whole battle, the AI commanding both armies, to its end (or 60 minutes of battle). Prints
## the winner, how long it took, the men left on each side, and a fingerprint of where every man
## stands at minute 10: the same seed gives the same battle however many helpers the crowd module
## has (run it with CROWD_HELPERS=0 and without, and compare).
## Run: --headless --path . --script res://tests/ai_full.gd -- [seed]
func _initialize() -> void:
	_run.call_deferred()
	create_timer(900.0).timeout.connect(func():
		print("FAIL: gave up")
		quit(1))

func _men(b, side: int) -> int:
	var n := 0
	for u in b.units:
		if u.side == side and u.state != "gone":
			n += u.count()
	return n

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var sd := int(args[0]) if args.size() > 0 else 11
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 20:
		await process_frame
	var b
	for c in current_scene.get_children():
		if "units" in c: b = c
	seed(sd)
	b.start(sd)
	b.add_ai(0)
	b.paused = true
	print("seed %d: start %d v %d men" % [sd, _men(b, 0), _men(b, 1)])
	var t0 := Time.get_ticks_msec()
	var printed := false
	var cap := float(args[1]) * 60.0 if args.size() > 1 else 3600.0
	while b.winner == -1 and b.time < cap:
		b.advance(6.0)
		if not printed and b.time >= 600.0:
			printed = true
			var h := 0
			for u in b.units:
				var m: PackedFloat32Array = b.bodies.crowd.bodies(u.id)
				h = hash([h, u.id, u.count(), m])
			print("at 10:00 fingerprint %d; men %d v %d" % [h, _men(b, 0), _men(b, 1)])
		await process_frame
	var states := {}
	for u in b.units:
		states[u.state] = states.get(u.state, 0) + 1
	print("ended %s, winner %d, men left %d v %d, groups %s; ran in %d s" % [b.time_text(), b.winner, _men(b, 0), _men(b, 1), str(states), (Time.get_ticks_msec() - t0) / 1000])
	print("PASS" if b.winner != -1 else "FAIL: no winner by the cap")
	quit()
