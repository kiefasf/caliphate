extends SceneTree
## Frame rate with the screen's refresh cap off, at x1, while 1,000 riders ride a route onto an enemy
## group's back as a column and fight there (Game Design 3.6: above 250 fps, changed 13 Dec 2026).
## Each real second: frames drawn, the time the game's own work took a frame (process), the longest
## frame, and what the riders are doing. Every other second the battle is held still for half a
## second, so drawing alone can be told from the battle's steps.
## Run: --path . --resolution 1600x900 --script res://tests/fps_column.gd -- <zoom> [secs]

var b
var cam: Camera2D


func _initialize() -> void:
	_run.call_deferred()
	create_timer(120.0).timeout.connect(quit)


func _run() -> void:
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var args := OS.get_cmdline_user_args()
	var zoom: float = float(args[0]) if args.size() > 0 else 1.2
	var secs: int = int(args[1]) if args.size() > 1 else 30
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
	var back: Vector2 = -foe.facing()
	riders.pos = foe.pos + back * (foe.depth() * 0.5 + 150.0 + riders.depth() * 0.5)
	riders.angle = (-back).angle()
	riders.move_target = riders.pos
	riders.has_move = false
	b.bodies.crowd.reset(riders.id)
	cam.position = foe.pos + back * 60.0
	cam._set_zoom(zoom)
	b.speed = 1.0
	b.paused = false
	for i in 60:
		await process_frame
	b.paused = true
	b.command({"kind": "route", "unit": riders.id, "path": [riders.pos, foe.pos + back * (foe.depth() * 0.5 - 1.0)]})
	b.paused = false
	var start := Time.get_ticks_usec()
	var prof := {}
	var vp_rid: RID = current_scene.get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp_rid, true)
	Engine.set_meta("prof", prof)
	var slow := 0
	var log_lines: Array = []
	for s in secs:
		var still := s % 2 == 1
		var t0 := Time.get_ticks_usec()
		var f0 := Engine.get_frames_drawn()
		var proc := 0.0
		var worst := 0.0
		var n := 0
		var last := t0
		var held := false
		while Time.get_ticks_usec() - t0 < 1000000:
			if still and not held and Time.get_ticks_usec() - t0 > 500000:
				b.paused = true
				held = true
			await process_frame
			var now := Time.get_ticks_usec()
			if (now - last) / 1000.0 > 6.0 and slow < 400 and s >= 14 and "slow" in OS.get_cmdline_user_args():
				slow += 1
				var keys := prof.keys()
				keys.sort()
				var line := "  slow frame %.1f ms (game %.1f, %s):" % [(now - last) / 1000.0, b.time, riders.state]
				line += " render cpu %.1f gpu %.1f;" % [RenderingServer.viewport_get_measured_render_time_cpu(vp_rid) + RenderingServer.get_frame_setup_time_cpu(), RenderingServer.viewport_get_measured_render_time_gpu(vp_rid)]
				for k in keys:
					if prof[k] > 200:
						line += " %s %.1f" % [k, prof[k] / 1000.0]
				log_lines.append(line)
			prof.clear()
			worst = maxf(worst, (now - last) / 1000.0)
			last = now
			proc += Performance.get_monitor(Performance.TIME_PROCESS)
			n += 1
		b.paused = false
		var fps := (Engine.get_frames_drawn() - f0) * 1e6 / (Time.get_ticks_usec() - t0)
		print("real %2d s  game %.1f  fps %4.0f  process %.2f ms  worst frame %.1f ms  riders %s col %s  %s" % [s, b.time, fps, proc / n * 1000.0, worst, riders.state, riders.col, "(held still the second half)" if still else ""])
	for l in log_lines:
		print(l)
	quit()
