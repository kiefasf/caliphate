extends SceneTree
## The harshest motion (your words, 17 Dec 2026: "Add the most craziest tests and make sure they reach above 250").
## Every test moves: rolling through the densest wood, spinning among trees, flying low, the wheel spun in and out,
## fast pans, the views cycled, the time of day swept. Each is judged by its slow frames, not its average:
## the median, the 1% low (the frame slower than 99 of 100) and the worst. The goal: all above 250 fps.
## godot --path . --resolution 1920x1080 --script res://tests/stress_250.gd [-- only_this_test]

var ex
var times: Array = []
var last := 0
var gpu: Array = []
var vp: RID
var _name := ""


func _init() -> void:
	_run.call_deferred()


func _key(k: Key, on: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = k
	e.physical_keycode = k
	e.pressed = on
	Input.parse_input_event(e)


func _frame() -> void:
	await process_frame
	var now := Time.get_ticks_usec()
	times.append((now - last) / 1000.0)
	if OS.get_environment("PROF") != "" and (now - last) > 12000:
		print("PROF slow frame %.1f ms at %d" % [(now - last) / 1000.0, times.size()])
	gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
	if OS.get_environment("SHOTS") != "" and times.size() % 200 == 100:
		root.get_texture().get_image().save_jpg(OS.get_environment("SHOTS") % [_name, times.size()])
	last = now


func _begin() -> void:
	for i in 20:
		await process_frame
	times = []
	gpu = []
	last = Time.get_ticks_usec()


func _report(name: String) -> bool:
	var s := times.duplicate()
	s.sort()
	var med: float = s[s.size() / 2]
	var low: float = s[int(s.size() * 0.99)]
	var worst: float = s[-1]
	var ok := 1000.0 / low >= 250.0
	var g := gpu.duplicate()
	g.sort()
	print("%-14s %s  median %4.0f fps   1%% low %4.0f fps   worst %5.1f ms   gpu median %.2f ms, 1%% %.2f ms" % [name, "PASS" if ok else "FAIL", 1000.0 / med, 1000.0 / low, worst, g[g.size() / 2], g[int(g.size() * 0.99)]])
	return ok


func _set_view(v: int) -> void:
	ex._set_view(v)
	ex.glide_t = 1.0
	if ex._is_above(v):
		ex._apply_projection(true)


func _run() -> void:
	var only: String = OS.get_cmdline_user_args()[0] if not OS.get_cmdline_user_args().is_empty() else ""
	# your world (seed 24477, where you stood among the giant trees at 74 fps), or the SEED given
	root.get_node("World").world_seed = int(OS.get_environment("SEED")) if OS.get_environment("SEED") != "" else 24477
	ex = load("res://scenes/explore.tscn").instantiate()
	root.add_child(ex)
	while not ex.ready_to_move:
		await process_frame
	ex.help.visible = false
	vp = root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	# the densest wood near the middle: the grove with the most woods round it
	var grove: Vector2 = ex.groves[0]
	for g in ex.groves:
		if g.length() < grove.length():
			grove = g
	var land = ex.land
	var start := Vector3(grove.x, land.height_at(grove), grove.y)
	var passed := 0
	# the thickest woods (not a clearing beside them): every tree counted, and the spot with the most trees
	# within 30 m; the thickest of all, and the thickest 2 km or more from it (the forest in the distance).
	# SPOTS="x,z,x,z" gives them (for runs with the trees turned off, to measure the same places).
	var far := grove
	var spots := OS.get_environment("SPOTS").split(",")
	if spots.size() == 4:
		grove = Vector2(float(spots[0]), float(spots[1]))
		far = Vector2(float(spots[2]), float(spots[3]))
	else:
		var trees: Array[Vector2] = []
		for tile in land.shadow_tiles:
			var mm: MultiMesh = tile[0].multimesh
			for k in mm.instance_count:
				var o := mm.get_instance_transform(k).origin
				trees.append(Vector2(o.x, o.z))
		var grid := {}
		for p in trees:
			var key := Vector2i(floori(p.x / 30.0), floori(p.y / 30.0))
			grid[key] = grid.get(key, 0) + 1
		var best := -1
		var best_far := -1
		var count := func(p: Vector2) -> int:
			var n := 0
			var c := Vector2i(floori(p.x / 30.0), floori(p.y / 30.0))
			for i in range(-1, 2):
				for j in range(-1, 2):
					n += grid.get(c + Vector2i(i, j), 0)
			return n
		for p in trees:
			var n: int = count.call(p)
			if n > best:
				best = n
				grove = p
		for p in trees:
			var n: int = count.call(p)
			if p.distance_to(grove) > 2000.0 and n > best_far:
				best_far = n
				far = p
		print("thickest: %d trees round %s; far: %d trees round %s   (SPOTS=%.0f,%.0f,%.0f,%.0f)" % [best, grove, best_far, far, grove.x, grove.y, far.x, far.y])
	start = Vector3(grove.x, land.height_at(grove), grove.y)
	var tests := ["roll_far", "roll_wood", "eyes_spin", "behind_swing", "free_fly", "zoom_tilted", "zoom_down", "pan_fast", "view_cycle", "hour_sweep"]
	for t in tests:
		if only != "" and t != only:
			continue
		ex.robot.position = start
		ex.velocity = Vector3.ZERO
		if t == "roll_far":
			ex.robot.position = Vector3(far.x + 25.0, land.height_at(far + Vector2(25, 0)), far.y)
		elif t == "roll_wood":
			ex.robot.position = Vector3(grove.x + 25.0, land.height_at(grove + Vector2(25, 0)), grove.y)
		_name = t
		match t:
			"roll_far":
				# a dense forest far from the start: rolling through it at full speed, looking all round as it goes
				_set_view(2)
				ex.pitch = -0.2
				await _begin()
				_key(KEY_SHIFT, true)
				_key(KEY_W, true)
				# round and round inside the forest (never out into a clearing), then standing and looking all round
				_key(KEY_W, false)
				for i in 900:
					_roll_round(far, 25.0, i)
					await _frame()
				_keys_off()
				_key(KEY_SHIFT, false)
			"roll_wood":
				# full speed round and round inside the thickest wood (never out into a clearing)
				_set_view(2)
				ex.yaw = 0.0
				ex.pitch = -0.2
				await _begin()
				_key(KEY_SHIFT, true)
				for i in 900:
					_roll_round(grove, 25.0, i)
					await _frame()
				_keys_off()
			"eyes_spin":
				# a full turn every two seconds, looking up and down, in the middle of the wood
				_set_view(3)
				await _begin()
				for i in 600:
					ex.yaw = i * TAU / 480.0
					ex.pitch = sin(i * 0.03) * 0.6
					await _frame()
			"behind_swing":
				_set_view(2)
				ex.behind = 8.0
				await _begin()
				for i in 600:
					ex.yaw = i * TAU / 300.0
					ex.pitch = -0.1 - 0.4 * (0.5 + 0.5 * sin(i * 0.02))
					await _frame()
			"free_fly":
				# low over the treetops at 60 m a second, turning
				_set_view(4)
				ex.free_pos = start + Vector3(0, 30, 0)
				ex.free_speed = 60.0
				ex.pitch = -0.35
				await _begin()
				_key(KEY_W, true)
				for i in 600:
					ex.yaw = sin(i * 0.01) * 1.5
					await _frame()
				_key(KEY_W, false)
			"zoom_tilted", "zoom_down":
				# the wheel spun from closest to farthest and back, a notch every 3 frames
				_set_view(1 if t == "zoom_tilted" else 0)
				ex.focus = grove
				ex.zoom = 3.0
				ex._clamp()
				ex._apply_projection(true)
				await _begin()
				var dir := 1.2
				for i in 600:
					if i % 3 == 0:
						if ex.zoom >= 49.0:
							dir = 1.0 / 1.2
						elif ex.zoom <= ex._fit_zoom() * 1.01:
							dir = 1.2
						ex._zoom_at(dir, Vector2(960, 540) + Vector2(sin(i * 0.1), cos(i * 0.13)) * 300.0)
					await _frame()
			"pan_fast":
				# a fast drag across the field, at zoom 8 and then at zoom 1
				_set_view(1)
				ex.focus = grove
				ex.zoom = 8.0
				ex._clamp()
				ex._apply_projection(true)
				await _begin()
				for i in 600:
					if i == 300:
						ex.zoom = 1.0
						ex._clamp()
						ex._apply_projection(true)
					ex.focus += Vector2(cos(i * 0.01), sin(i * 0.013)) * (2400.0 / ex.zoom) / 60.0
					ex._clamp()
					await _frame()
			"view_cycle":
				# every view in turn, a switch every 20 frames, the glides included
				ex.focus = grove
				ex.zoom = 8.0
				await _begin()
				for i in 600:
					if i % 20 == 0:
						ex._set_view((ex.view + 1) % 5)
					await _frame()
			"hour_sweep":
				# a whole day in ten seconds, standing in the wood
				_set_view(2)
				await _begin()
				for i in 600:
					ex.hour = fposmod(i * 24.0 / 600.0, 24.0)
					land.set_hour(ex.hour)
					ex.yaw = i * 0.01
					await _frame()
		if _report(t):
			passed += 1
	print("passed %d" % passed)
	quit()


## Which way to roll to keep circling a spot at radius r (round it, and back onto the circle if off it).
func _steer(centre: Vector2, r: float) -> float:
	var p := Vector2(ex.robot.position.x, ex.robot.position.z) - centre
	var d := p.length()
	var out := p / maxf(d, 0.01)
	var along := Vector2(-out.y, out.x)
	var dir := along + out * clampf((r - d) / r, -1.0, 1.0) * 1.5
	return atan2(-dir.x, -dir.y)


## Rolling round a spot inside the wood while looking all round: the camera turns a full circle every 4 s and
## looks up into the crowns and down, while the keys (W A S D, as a player would) keep the robot on its circle.
func _roll_round(centre: Vector2, r: float, i: int) -> void:
	ex.yaw = i * TAU / 240.0
	ex.pitch = -0.1 + sin(i * 0.035) * 0.45
	var want := _steer(centre, r)
	var w := Vector3(-sin(want), 0.0, -cos(want))
	var local := Basis(Vector3.UP, -ex.yaw) * w
	for k in [[KEY_W, local.z < -0.38], [KEY_S, local.z > 0.38], [KEY_A, local.x < -0.38], [KEY_D, local.x > 0.38]]:
		_key(k[0], k[1])


func _keys_off() -> void:
	for k in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_SHIFT]:
		_key(k, false)
