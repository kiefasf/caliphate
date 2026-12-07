extends SceneTree
## The engagement tab (Game Design 7.3) in pictures: not touching anyone, then face to face
## at 1.5 to 1 (Push), at even numbers (Hold), outnumbered (Give ground only), and in shield wall.
## Run: --path . --script res://tests/engage_shots.gd -- <folder>

func _initialize() -> void:
	_run.call_deferred()
	create_timer(150.0).timeout.connect(quit)


func _shot(out: String, name: String) -> void:
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))


func _open(b, u, cam) -> void:
	for i in 3:
		await process_frame
	var ct: Transform2D = b.get_viewport().get_canvas_transform()
	b.popup.open(u, ct * u.pos, b._screen_rect(u))
	b.popup._tab = 3
	b.popup._fill()
	b.popup._place()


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
	var u = b.units[2]
	cam.position = u.pos + Vector2(0, -40)
	cam._set_zoom(5.0)
	await _open(b, u, cam)
	await _shot(out, "e0_not_touching")
	b.popup.close()

	var e = null
	for x in b.units:
		if x.side == 1 and x.type == "infantry":
			e = x
			break
	for x in b.units:
		if x != u and x != e and x.side == 0 and x.type == "infantry":
			x.state = "gone"   # (only these two in the fight, so the numbers are theirs alone)
			x.pos = Vector2(-90000 - x.id * 500, -90000)
	e.angle = u.angle + PI
	e.pos = u.pos + u.facing() * (u.depth() * 0.5 + e.depth() * 0.5 + 0.3)
	e.spotted = true
	u.men = 1200.0
	e.men = 800.0
	b.advance(0.3)
	cam.position = u.pos + u.facing() * u.depth()
	await _open(b, u, cam)
	await _shot(out, "e1_push")
	print("push: ", u.engage, " ", snappedf(u.ratio, 0.01))
	b.popup._eng_slider.value = 1   # the player drags it to Hold
	await _shot(out, "e2_hold_sent")
	b.popup.close()

	e.men = u.men
	b.advance(Rules_delay(b))
	await _open(b, u, cam)
	await _shot(out, "e3_even")
	b.popup.close()

	e.men = u.men * 1.5
	b.advance(0.3)
	await _open(b, u, cam)
	await _shot(out, "e4_outnumbered")
	b.popup._eng_slider.value = 2   # tries to push: refused, back to Give ground
	await _shot(out, "e5_push_refused")
	b.popup.close()

	e.men = 800.0
	b.advance(0.3)
	u.shield = true
	await _open(b, u, cam)
	await _shot(out, "e6_shield_wall")
	quit()


func Rules_delay(b) -> float:
	return b.Rules.ORDER_DELAY + 0.3
