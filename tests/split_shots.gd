extends SceneTree
## Splitting foot by hand (Game Design 6.6b) in pictures: the Split box, a band being dragged, let
## go with Finalize selection beside it, the parts finalized in their colours, and the groups
## standing apart once the order arrives.
## Run: --path . --script res://tests/split_shots.gd -- <folder>

const FootSplit = preload("res://scripts/battle/foot_split.gd")

var b
var cam: Camera2D


func _initialize() -> void:
	_run.call_deferred()
	create_timer(150.0).timeout.connect(quit)


func _shot(out: String, name: String) -> void:
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))


func _press(at: Vector2, down: bool) -> void:
	b.dbg_mouse = at
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = down
	ev.position = b.get_viewport().get_canvas_transform() * at
	b._split_input(ev)


func _drag(from: Vector2, to: Vector2) -> void:
	_press(from, true)
	b.dbg_mouse = to
	b._split_input(InputEventMouseMotion.new())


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
	b.paused = true
	var u = null
	for x in b.units:
		if x.side == b.me and x.type == "infantry" and (u == null or x.count() > u.count()):
			u = x
	print("group: %s, %d men, %s" % [u.name, u.count(), str(FootSplit.grid(u))])
	cam.position = u.pos + Vector2(0, 10)
	cam._set_zoom(1400.0 / maxf(u.width(), 60.0))
	if OS.get_cmdline_user_args().size() > 1:
		cam.set_tilted(true)
	for i in 10:
		await process_frame
	var ct: Transform2D = b.get_viewport().get_canvas_transform()
	b.popup.open(u, ct * u.pos, b._screen_rect(u))
	b.popup._tab = 2
	b.popup._fill()
	b.popup._place()
	await _shot(out, "s0_split_box")
	b.popup.close()
	b.begin_split(u, 3)
	var s: Dictionary = b.order_mode["snap"]
	var g: Vector3i = s["g"]
	var cell := func(f: int, r: int) -> Vector2:
		var c := FootSplit.corners(s, [f, f + 1, r, r + 1])
		return (c[0] + c[2]) * 0.5
	var third: int = g.x / 3
	_drag(cell.call(1, 3), cell.call(third - 1, 4))
	await _shot(out, "s1_dragging_columns")
	_press(cell.call(third - 1, 4), false)
	await _shot(out, "s2_let_go_finalize")
	b.finalize_split()
	_drag(cell.call(g.x - 2, 1), cell.call(g.x - 3, 0))
	b.dbg_mouse = cell.call(g.x - 2, 0)
	b._split_input(InputEventMouseMotion.new())
	await _shot(out, "s3_rows_after_one_part")
	# a band that leaves too few men: drawn red, with the reason
	b.dbg_mouse = cell.call(g.x - 2, g.y - 1)
	b._split_input(InputEventMouseMotion.new())
	_press(cell.call(g.x - 2, g.y - 1), false)
	await _shot(out, "s4_too_few_left_red")
	b.reselect_split()
	_drag(cell.call(g.x - 2, 0), cell.call(g.x - 2, 2))
	_press(cell.call(g.x - 2, 2), false)
	await _shot(out, "s5_second_part")
	b.finalize_split()
	print("order sent: ", b.order_on_way(u, "split") != null)
	b.paused = false
	b.advance(12.0)
	b.paused = true
	for x in b.units:
		if x.side == u.side and x.type == "infantry" and x.pos.distance_to(u.pos) < 200.0:
			print("  %s: %d men, %s, at %s" % [x.name, x.count(), str(FootSplit.grid(x)), str(x.pos)])
	await _shot(out, "s6_three_groups")
	cam._set_zoom(cam.zoom.x * 0.35)
	await _shot(out, "s7_three_groups_map")
	quit()
