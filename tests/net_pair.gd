extends SceneTree
## Two players on one computer (Game Design 14a): run twice, once to host and once to join.
## Run: --path . --script res://tests/net_pair.gd -- host <folder>
##      --path . --script res://tests/net_pair.gd -- join <folder>
## The friend orders its whole line forward; both copies report what they see and take pictures.

var role := ""
var out := ""


func _initialize() -> void:
	_run.call_deferred()
	create_timer(90.0).timeout.connect(func():
		print(role, " TIMEOUT")
		quit())


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	role = args[0]
	out = args[1]
	DirAccess.make_dir_recursive_absolute(out)
	var net = root.get_node_or_null("Net")
	if net == null:
		print(role, " FAIL no Net autoload")
		quit()
		return
	change_scene_to_file("res://scenes/start.tscn")
	await process_frame
	await process_frame
	var err: String = net.host() if role == "host" else net.join("127.0.0.1")
	print(role, " start: ", "ok" if err == "" else err)
	# wait for the battle
	for i in 600:
		await process_frame
		if net.battle != null:
			break
	if net.battle == null:
		print(role, " FAIL no battle")
		quit()
		return
	var b = net.battle
	for i in 60:
		await process_frame
	print(role, " side ", b.me, " remote ", b.remote, " seed ", net.seed_value, " units ", b.units.size(), " ais ", b.ais.size())
	var cam: Camera2D = null
	for n in current_scene.get_children():
		if n is Camera2D:
			cam = n
	root.get_texture().get_image().save_png(out.path_join("%s_0_open.png" % role))
	if role == "rejoin":
		await create_timer(2.0).timeout
		var g = b.units[b.units.size() / 2 + 1]
		print("rejoin: time ", snappedf(b.time, 0.1), " paused ", b.paused, " my group ", g.name, " at ", g.pos.round(), " (", g.state, ") | ", net.status_text())
		quit()
		return
	if role == "join":
		# the friend's own line forward, quick, then asks to go on (unpause)
		var n := 0
		for u in b.units:
			if u.side == b.me and u.type == "infantry":
				b.command({"kind": "move", "unit": u.id, "pos": u.pos + u.facing() * 250.0, "angle": u.angle, "fast": true})
				n += 1
		# and tries to order an enemy group: must be refused by the host
		b.command({"kind": "move", "unit": 0, "pos": Vector2(0, 0), "angle": 0.0, "fast": true})
		print("join sent ", n, " orders")
		await create_timer(0.5).timeout
		net.set_paused(false)
	var t0 := Time.get_ticks_msec()
	var first: Vector2 = b.units[b.units.size() / 2 + 1].pos
	await create_timer(12.0).timeout
	var u7 = b.units[b.units.size() / 2 + 1]
	print(role, " after 12 s: time ", snappedf(b.time, 0.1), " paused ", b.paused, " step ", b.step_count,
		" friend group ", u7.name, " moved ", snappedf(first.distance_to(u7.pos), 0.1), " m, state ", u7.state,
		" | host group 0 has_move ", b.units[0].has_move, " | couriers ", b.couriers.size(), " | ", net.status_text())
	print(role, " log: ", b.events)
	if role == "host":
		var bytes := var_to_bytes(b.pack_state(1))
		print("host state packet ", bytes.size(), " bytes, compressed ", bytes.compress(FileAccess.COMPRESSION_ZSTD).size())
		var t1 := Time.get_ticks_usec()
		for i in 20:
			b.pack_state(1)
		print("host pack ", (Time.get_ticks_usec() - t1) / 20, " us")
	cam.position = u7.pos
	cam._set_zoom(6.0)
	for i in 20:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join("%s_1_friend_group.png" % role))
	cam._set_zoom(1.2)
	for i in 20:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join("%s_2_wide.png" % role))
	# the friend leaves first; the host should pause and say so
	if role == "join":
		await create_timer(1.0).timeout
		net.stop()
		print("join left")
		quit()
		return
	await create_timer(4.0).timeout
	print("host after friend left: paused ", b.paused, " | ", net.status_text(), " | log end: ", b.events[-1])
	# the friend comes back (a second copy, "rejoin"): the battle goes on where it was
	for i in 60:
		await create_timer(0.5).timeout
		if net.friend_here:
			break
	await create_timer(4.0).timeout
	print("host after rejoin: ", net.status_text(), " time ", snappedf(b.time, 0.1), " ais ", b.ais.size(), " log end: ", b.events[-1])
	quit()
