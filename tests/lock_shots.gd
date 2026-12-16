extends SceneTree
## The first attacker's facing lock in pictures (16 Dec 2026): our line, 40 wide and 10 deep, stands; an enemy group is
## sent at its left side. Before he strikes; as he strikes and every man turns on his spot; settled, the left side now
## its front; then a second enemy strikes its old front and it does not turn.
## Run: --resolution 1600x900 --path . --script res://tests/lock_shots.gd -- <folder>


func _initialize() -> void:
	_run.call_deferred()
	create_timer(300.0).timeout.connect(quit)


func _shot(out: String, name: String) -> void:
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 30:
		await process_frame
	var cam: Camera2D = null
	var b = null
	for n in current_scene.get_children():
		if n is Camera2D:
			cam = n
		if "units" in n:
			b = n
	b.messengers = false
	b.paused = true
	b.ais = []
	var u = b.units[2]
	var e = null
	var e2 = null
	for x in b.units:
		if x.side == 1 and x.type == "infantry":
			if e == null:
				e = x
			elif e2 == null:
				e2 = x
	for x in b.units:
		if x != u and x != e and x != e2:
			x.state = "gone"
			x.pos = Vector2(-90000 - x.id * 500, -90000)
	u.men = 400.0
	u.max_men = 400.0
	u.wide = 40
	u.ranks = 10
	u.w = u.width()
	u.d = u.depth()
	var left: Vector2 = Vector2.from_angle(u.angle - PI / 2.0)
	for x in [e, e2]:
		x.men = 300.0
		x.max_men = 300.0
		x.wide = 30
		x.ranks = 10
		x.w = x.width()
		x.d = x.depth()
		x.spotted = true
		x.identified = true
		x.has_move = false
		x.attack_target = null
	e.angle = (-left).angle()
	e.pos = u.pos + left * (u.w * 0.5 + e.d * 0.5 + 150.0)
	e2.pos = u.pos + Vector2(0, 90000)
	var ep0: Vector2 = e.pos
	print("start gap ", u.pos.distance_to(e.pos) - u.w * 0.5 - e.d * 0.5, " e pending ", e.pending.size(), " q ", e.msg_queue.size(), " state ", e.state)
	for k in 250:
		b.advance(1.0)
		if u.face_lock >= 0:
			print("locked while forming at ", k, " s: e moved ", e.pos.distance_to(ep0), " engaged ", u.engaged.size(), " e state ", e.state, " has_move ", e.has_move)
			break
	print("formed: lock ", u.face_lock, " files ", u.wide, " ranks ", u.ranks, " gap ", u.pos.distance_to(e.pos) - u.w * 0.5 - e.d * 0.5)
	cam.position = u.pos + left * 25.0
	cam._set_zoom(5.5)
	_at0 = u.pos
	b.command({"kind": "attack", "unit": e.id, "target": u.id, "fast": false})
	var t0: float = b.time
	while b.time - t0 < 400.0 and u.pos.distance_to(e.pos) - u.w * 0.5 - e.d * 0.5 > 20.0:
		b.advance(0.5)
	await _shot(out, "l0_before")
	while b.time - t0 < 400.0 and u.face_lock < 0:
		b.advance(0.1)
	print("locked on ", u.face_lock, " at ", b.time - t0, " s; files ", u.wide, " ranks ", u.ranks, " quarter ", u.face_q, "; ", b.events.slice(-2))
	b.advance(0.6)
	await _shot(out, "l1_turning")
	for w in [0.0, 2.0, 6.0, 20.0]:
		b.advance(w)
		_off(b, u)
	b.advance(8.0)
	await _shot(out, "l2_turned")
	cam._set_zoom(18.0)
	cam.position = u.pos
	await _shot(out, "l2b_close")
	cam._set_zoom(5.5)
	cam.position = u.pos + left * 25.0
	# a second enemy at its old front: it stays facing the first
	var fr: Vector2 = Vector2.from_angle(u.angle + PI / 2.0)   # (its old front: now its right)
	e2.angle = (-fr).angle()
	e2.pos = u.pos + fr * (u.w * 0.5 + e2.d * 0.5 + 20.0)
	b.command({"kind": "attack", "unit": e2.id, "target": u.id, "fast": false})
	var a0: float = u.angle
	b.advance(40.0)
	print("after the second: angle moved ", rad_to_deg(absf(angle_difference(a0, u.angle))), "; lock ", u.face_lock, " (first ", e.id, ")")
	cam.position = u.pos
	cam._set_zoom(4.5)
	await _shot(out, "l3_second_enemy")
	quit()


var _at0 := Vector2.ZERO


func _off(b, u) -> void:
	var pl: PackedFloat32Array = b.bodies.local_places(u, u.count(), false)
	var mm: PackedFloat32Array = b.bodies.crowd.bodies(u.id)
	var worst := 0.0
	var far := 0
	var sum := 0.0
	for i in mini(u.count(), mm.size() / 3):
		var at: Vector2 = u.pos + Vector2(pl[i * 3], pl[i * 3 + 1]).rotated(u.angle + PI / 2.0)
		var d: float = at.distance_to(Vector2(mm[i * 3], mm[i * 3 + 1]))
		worst = maxf(worst, d)
		sum += d
		if d > 1.0:
			far += 1
	var turned := 0
	for i in mini(u.count(), mm.size() / 3):
		if absf(angle_difference(mm[i * 3 + 2], b.fight_angle(u))) < 0.35:
			turned += 1
	print("t+%.1f: men off their places: mean %.2f m, worst %.2f m, %d over 1 m; %d of %d face the enemy; u moved %.2f m" % [b.time, sum / u.count(), worst, far, turned, u.count(), u.pos.distance_to(_at0)])
