extends SceneTree
## Why a battle lasts as long as it does: the AI on both sides, and every few minutes each
## group's men, losses, danger bar, and how many enemy men strike its front, sides and rear
## (from the men's own bodies, bodies.gd), with the men it lost in the last period.
## Run: --headless --path . --script res://tests/battle_watch.gd -- [seed] [minutes] [every]
var b
func _initialize() -> void:
	_run.call_deferred()
	create_timer(900.0).timeout.connect(func():
		print("FAIL: gave up")
		quit(1))

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var sd := int(args[0]) if args.size() > 0 else 11
	var mins := float(args[1]) if args.size() > 1 else 40.0
	var every := float(args[2]) if args.size() > 2 else 5.0
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 20:
		await process_frame
	for c in current_scene.get_children():
		if "units" in c: b = c
	seed(sd)
	b.start(sd)
	b.add_ai(0)
	b.paused = true
	var last := {}
	var hits := {}   # id -> [front, side, rear] blows summed over the period (men striking, per step)
	var steps := 0
	var next := every * 60.0
	while b.winner == -1 and b.time < mins * 60.0:
		b.advance(Rules_step())
		steps += 1
		for u in b.units:
			var h: Array = hits.get(u.id, [0.0, 0.0, 0.0])
			for foe in b.bodies.hits_of(u):
				var v: Array = b.bodies.hits_of(u)[foe]
				h[0] += v[0]; h[1] += v[1]; h[2] += v[2]
			hits[u.id] = h
		if b.time >= next:
			next += every * 60.0
			print("== %s" % b.time_text())
			for u in b.units:
				var h: Array = hits.get(u.id, [0.0, 0.0, 0.0])
				var lost: float = float(last.get(u.id, u.men)) - u.men
				print("  side %d %-12s %-9s men %5.0f  lost %4.0f  bar %4.1f%%  striking it (mean men): front %5.1f side %5.1f rear %5.1f  engaged %d" % [u.side, u.name, u.state, u.men, lost, u.bar * 100.0, h[0] / steps, h[1] / steps, h[2] / steps, u.engaged.size()])
				last[u.id] = u.men
			hits.clear()
			steps = 0
		if steps % 50 == 0:
			await process_frame
	print("ended %s winner %d" % [b.time_text(), b.winner])
	quit()

func Rules_step() -> float:
	return 0.1
