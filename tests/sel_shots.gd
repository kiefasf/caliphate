extends SceneTree
## The list of shield selections in pictures (7.4, 16 Dec 2026): two of our groups selected, the one card's Shield tab with
## only its own group's bars, two bars lit (one OFF, fainter) and their men ringed on the field; then a new one drawn
## in the next free colour.
## Run: --resolution 1600x900 --path . --script res://tests/sel_shots.gd -- <folder>

const FootSplit = preload("res://scripts/battle/foot_split.gd")
const Shell = preload("res://scripts/battle/shell.gd")
const Rules = preload("res://scripts/rules/rules.gd")


func _initialize() -> void:
	_run.call_deferred()
	create_timer(240.0).timeout.connect(quit)


func _shot(out: String, name: String) -> void:
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))


func _mouse(b, cell: Vector2i, button := 0, pressed := false) -> void:
	var s: Dictionary = b.order_mode["snap"]
	var c := FootSplit.corners(s, [cell.x, cell.x + 1, cell.y, cell.y + 1])
	b.dbg_mouse = (c[0] + c[2]) * 0.5
	var ev: InputEvent
	if button == 0:
		ev = InputEventMouseMotion.new()
	else:
		ev = InputEventMouseButton.new()
		ev.button_index = button
		ev.pressed = pressed
		ev.position = b.get_viewport().get_canvas_transform() * b.dbg_mouse
	b._order_mode_input(ev)


func _add(b, u, legs: Array, target := -1) -> void:
	var n: int = u.sels.size()
	b.command({"kind": "shell", "unit": u.id, "legs": Shell.to_edges(legs, Shell.grid(u)), "target": target, "colour": Shell.free_colour(u)})
	for k in 40:
		if u.sels.size() > n:
			break
		b.advance(0.5)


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
	var u2 = null
	var e = null
	for x in b.units:
		if x.side == 1 and x.type == "infantry" and e == null:
			e = x
		elif x.side == 0 and x != u and x.type == "infantry" and u2 == null:
			u2 = x
	for x in b.units:
		if x != u and x != u2 and x != e and x.side == 0:
			x.state = "gone"
			x.pos = Vector2(-90000 - x.id * 500, -90000)
	for g in [u, u2]:
		g.men = 400.0
		g.max_men = 400.0
		g.wide = 40
		g.ranks = 10
		g.w = g.width()
		g.d = g.depth()
	var side_dir: Vector2 = Vector2.from_angle(u.angle + PI / 2.0)
	u2.pos = u.pos - side_dir * 60.0
	u2.angle = u.angle
	e.pos = u.pos + side_dir * 70.0 + u.facing() * 30.0
	e.spotted = true
	e.identified = true
	for k in 5:
		b.advance(50.0)
	_add(b, u, [{"line": "file", "at": 39, "a": 0, "b": 9}], e.id)
	_add(b, u, [{"line": "row", "at": 9, "a": 0, "b": 39}])
	_add(b, u, [{"line": "row", "at": 4, "a": 8, "b": 20}, {"line": "file", "at": 20, "a": 4, "b": 1}])
	_add(b, u2, [{"line": "row", "at": 0, "a": 0, "b": 39}])
	b.command({"kind": "shell_on", "unit": u.id, "sel": int(u.sels[1]["id"]), "on": false})
	for k in 40:
		if not u.sels[1]["on"]:
			break
		b.advance(0.5)
	b.pin_toggle(u, int(u.sels[0]["id"]))
	b.pin_toggle(u, int(u.sels[1]["id"]))
	b.pin_toggle(u, int(u.sels[2]["id"]))
	b.pin_toggle(u2, int(u2.sels[0]["id"]))
	print("u: ", u.sels, "\nu2: ", u2.sels)
	u.selected = true
	u2.selected = true
	cam.position = u.pos - side_dir * 30.0
	cam._set_zoom(5.0)
	b.popup.open(u, b.get_viewport().get_canvas_transform() * u.pos, b._screen_rect(u))
	b.popup._tab = 6
	b.popup._fill()
	b.popup._place()
	for i in 4:
		await process_frame
	b.popup._scroll.scroll_vertical = 10000   # (down to the list)
	await _shot(out, "s1_tab_own_group")
	b.popup.close()
	u2.selected = false
	cam.position = u.pos
	cam._set_zoom(16.0)
	await _shot(out, "s2_lit_men")
	b.begin_shell(u)
	_mouse(b, Vector2i(30, 1), MOUSE_BUTTON_LEFT, true)
	for r in range(1, 8):
		_mouse(b, Vector2i(30, r))
	cam._set_zoom(9.0)
	await _shot(out, "s3_next_colour")
	quit()
