extends SceneTree
## The archers of 9.2 in pictures: the pop-up with the danger and arrows bars and Fire on an area;
## a fire box being dragged over an enemy group; the box ordered, the arrows falling, the shields
## up, the arrows bar draining; run dry, the fire orders greyed and the bar red.
## Run: --path . --script res://tests/archer_shots.gd -- <folder>

var b
var cam: Camera2D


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
	for n in current_scene.get_children():
		if n is Camera2D:
			cam = n
		if "units" in n:
			b = n
	b.messengers = false
	b.ais.clear()
	b.paused = true
	var arch = null
	for x in b.units:
		if x.side == b.me and x.type == "archers" and (arch == null or x.count() > arch.count()):
			arch = x
	var foe = null
	for x in b.units:
		if x.side != b.me and x.type == "infantry" and (foe == null or x.pos.distance_to(arch.pos) < foe.pos.distance_to(arch.pos)):
			foe = x
	# the archers march up to 170 m before the enemy group and stand
	var toward: Vector2 = (arch.pos - foe.pos).normalized()
	var spot: Vector2 = foe.pos + toward * (foe.depth() * 0.5 + 170.0 + arch.depth() * 0.5)
	print("archers at %s, enemy at %s, sent to %s" % [arch.pos, foe.pos, spot])
	b.command({"kind": "move", "unit": arch.id, "pos": spot, "angle": (-toward).angle(), "fast": true})
	b.paused = false
	var t0: float = b.time
	while arch.pos.distance_to(spot) > 1.0 and b.time < t0 + 2400.0:
		b.advance(5.0)
		if int(b.time) % 100 < 5:
			print("  %.0f s: archers at %s, %s, has_move %s, target %s" % [b.time, arch.pos, arch.state, arch.has_move, arch.move_target])
	b.advance(5.0)
	b.paused = true
	print("archers %s (%d men), enemy %s (%d men) %.0f m off" % [arch.name, arch.count(), foe.name, foe.count(), b._dist_to_block(arch.pos, foe)])
	var mid: Vector2 = (arch.pos + foe.pos) * 0.5
	cam.position = mid
	cam._set_zoom(1300.0 / 260.0)
	for i in 10:
		await process_frame
	var ct: Transform2D = b.get_viewport().get_canvas_transform()
	arch.selected = true
	b.popup.open(arch, ct * arch.pos, b._screen_rect(arch))
	b.popup._tab = 1
	b.popup._fill()
	b.popup._place()
	await _shot(out, "a0_popup_bars_and_area_fire")
	b.popup._tab = 0
	b.popup._fill()
	await _shot(out, "a0b_popup_movement_tab")
	b.popup.close()
	# dragging a box over the front of the enemy group
	b.order_mode = {"kind": "fire_box", "unit": arch, "from": null}
	var f: Vector2 = arch.facing()
	var s: Vector2 = Vector2.from_angle(arch.angle + PI / 2.0)
	var front_mid: Vector2 = foe.pos - f * (foe.depth() * 0.5)
	b.order_mode["from"] = front_mid - s * 55.0 - f * 6.0
	b.dbg_mouse = front_mid + s * 55.0 + f * 14.0
	await _shot(out, "a1_dragging_fire_box")
	var box: Dictionary = b.fit_box(arch, b.order_mode["from"], b.dbg_mouse)
	b.order_mode = {}
	b.dbg_mouse = Vector2.INF
	b.command({"kind": "fire_box", "unit": arch.id, "pos": box["pos"], "angle": box["angle"], "w": box["w"], "d": box["d"]})
	b.paused = false
	b.advance(70.0)
	b.paused = true
	print("box %.0f x %.0f m; arrows %s; enemy %d men, shields %s, bar %.1f%%" % [box["w"], box["d"], ArrowsBarLine(arch), foe.count(), foe.cover, 100.0 * foe.bar])
	await _shot(out, "a2_arrows_falling_in_box")
	# run dry: the fire orders greyed, the bar red
	arch.ammo = 0.02
	b.paused = false
	b.advance(3.0)
	b.paused = true
	ct = b.get_viewport().get_canvas_transform()
	b.popup.open(arch, ct * arch.pos, b._screen_rect(arch))
	b.popup._tab = 1
	b.popup._fill()
	b.popup._place()
	print("after running dry: lock %s, box %s, %s" % [arch.ammo_lock, arch.fire_box, ArrowsBarLine(arch)])
	await _shot(out, "a3_run_dry_greyed")
	quit()


func ArrowsBarLine(u) -> String:
	return preload("res://scripts/ui/arrows_bar.gd").line(u)
