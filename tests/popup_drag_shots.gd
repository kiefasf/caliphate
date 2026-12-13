extends SceneTree
## The group pop-up dragged by its frame (your words, 13 Dec 2026: "should be able to drag this
## tab." "for every group."): for infantry, archers and riders, the mouse takes it by its title and
## moves it; it stays there through a change of tab; it stays on the screen; opened again, it is
## beside its group again. Pictures before and after each drag.
## Run: --path . --resolution 1600x900 --script res://tests/popup_drag_shots.gd -- <folder>

var b
var cam: Camera2D
var fails := 0


func _initialize() -> void:
	_run.call_deferred()
	create_timer(200.0).timeout.connect(quit)


func _check(ok: bool, text: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", text])
	if not ok:
		fails += 1


func _shot(out: String, name: String) -> void:
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))


func _mouse(kind: String, at: Vector2) -> void:
	var e: InputEvent
	if kind == "move":
		var m := InputEventMouseMotion.new()
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		e = m
	else:
		var m := InputEventMouseButton.new()
		m.button_index = MOUSE_BUTTON_LEFT
		m.pressed = kind == "down"
		e = m
	e.position = at
	e.global_position = at
	root.push_input(e)
	await process_frame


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
	b.paused = true
	var pop = b.popup
	var vp: Vector2 = root.get_visible_rect().size
	for type in ["infantry", "archers", "mobile"]:
		var u = null
		for x in b.units:
			if x.side == b.me and x.type == type:
				u = x
				break
		if u == null:
			print("no %s group" % type)
			continue
		cam.position = u.pos
		for i in 6:
			await process_frame
		var ct: Transform2D = b.get_viewport().get_canvas_transform()
		pop.open(u, ct * u.pos, b._screen_rect(u))
		for i in 4:
			await process_frame
		var p0: Vector2 = pop.position
		await _shot(out, "%s_0_opened" % type)
		# take it by its title, move it 300 left and 150 up, let go
		var grab: Vector2 = pop.position + Vector2(60, 25)
		await _mouse("down", grab)
		for k in 10:
			await _mouse("move", grab + Vector2(-30, -15) * (k + 1))
		await _mouse("up", grab + Vector2(-300, -150))
		for i in 4:
			await process_frame
		var want: Vector2 = (p0 + Vector2(-300, -150)).clamp(Vector2(8, 70), vp - Vector2(8, 8) - pop.size)
		_check(pop.position.distance_to(want) < 2.0, "%s: dragged by its title from (%.0f, %.0f) to (%.0f, %.0f) (wanted (%.0f, %.0f))" % [type, p0.x, p0.y, pop.position.x, pop.position.y, want.x, want.y])
		var p1: Vector2 = pop.position
		pop._tab = (pop._tab + 1) % pop.TABS[pop._kind(u)].size()
		pop._fill()
		for i in 6:
			await process_frame
		_check(pop.position.distance_to(p1) < 2.0 or pop.position.y + pop.size.y >= vp.y - 9.0, "%s: another tab, it stays where it was put (%.0f, %.0f)" % [type, pop.position.x, pop.position.y])
		await _shot(out, "%s_1_dragged" % type)
		# dragged far off the screen: it stays on it
		grab = pop.position + Vector2(60, 25)
		await _mouse("down", grab)
		await _mouse("move", grab + Vector2(-3000, -3000))
		await _mouse("up", grab + Vector2(-3000, -3000))
		_check(pop.position.x >= 8.0 and pop.position.y >= 70.0, "%s: dragged off the screen, it stops at its edge (%.0f, %.0f)" % [type, pop.position.x, pop.position.y])
		pop.close()
		pop.open(u, ct * u.pos, b._screen_rect(u))
		for i in 4:
			await process_frame
		_check(not pop._moved and absf(pop.position.x - p0.x) < 2.0, "%s: opened again, beside its group again (on the tab last used, so its height may differ) (%.0f, %.0f)" % [type, pop.position.x, pop.position.y])
		pop.close()
	print("%d FAILED" % fails if fails else "all passed")
	quit()
