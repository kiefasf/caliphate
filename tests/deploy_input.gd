extends SceneTree
## Simulated mouse input on the deployment screen: drag pans, click places, Tab hides the sidebar.

func _initialize() -> void:
	change_scene_to_file("res://scenes/deploy.tscn")
	_run.call_deferred()

func _press(pos: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.position = pos
	e.global_position = pos
	root.push_input(e)

func _move(from: Vector2, to: Vector2) -> void:
	for i in 10:
		var e := InputEventMouseMotion.new()
		var a := from.lerp(to, i / 10.0)
		var b := from.lerp(to, (i + 1) / 10.0)
		e.position = b
		e.global_position = b
		e.relative = b - a
		e.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(e)

func _run() -> void:
	for i in 5:
		await process_frame
	var scene = current_scene
	var deploy
	var cam: Camera2D
	var sidebar
	for c in scene.get_children():
		if "groups" in c: deploy = c
		if c is Camera2D: cam = c
		if c is CanvasLayer: sidebar = c
	deploy.begin("infantry")
	deploy.set_count(500)
	deploy.set_ranks(5)
	deploy.test_mouse = Vector2(4000, 3900)
	await process_frame

	var before := cam.position
	_press(Vector2(400, 500), true)
	_move(Vector2(400, 500), Vector2(600, 450))
	_press(Vector2(600, 450), false)
	await process_frame
	print("drag: camera moved %s, groups placed %d  (expect moved (-1000, 250) at zoom 0.2, 0 placed)" % [cam.position - before, deploy.groups.size()])

	_press(Vector2(400, 500), true)
	_press(Vector2(400, 500), false)
	await process_frame
	print("click: groups placed %d  (expect 1)" % deploy.groups.size())

	var ranks_before: int = deploy.ranks
	var zoom_before := cam.zoom.x
	var w := InputEventMouseButton.new()
	w.button_index = MOUSE_BUTTON_WHEEL_UP
	w.pressed = true
	w.position = Vector2(400, 500)
	root.push_input(w)
	await process_frame
	print("wheel while placing: zoom %.3f -> %.3f, ranks %d -> %d  (expect zoom up, ranks same)" % [zoom_before, cam.zoom.x, ranks_before, deploy.ranks])

	var k := InputEventKey.new()
	k.keycode = KEY_TAB
	k.pressed = true
	root.push_input(k)
	for i in 40:
		await process_frame
	print("after Tab: sidebar offset_left %d, deploy ui_width %d  (expect 0, 0)" % [sidebar._panel_node.offset_left, deploy.ui_width])
	var out: String = OS.get_cmdline_user_args()[0]
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out + "/deploy_collapsed.png")
	root.push_input(k)
	for i in 40:
		await process_frame
	print("after Tab again: sidebar offset_left %d  (expect -320)" % sidebar._panel_node.offset_left)

	# the wheel over the sidebar scrolls the sidebar, not the map
	var scroll: ScrollContainer = sidebar._panel_node.get_child(0)
	var z0 := cam.zoom.x
	var s0 := scroll.scroll_vertical
	for i in 4:
		for down in [true, false]:
			var e := InputEventMouseButton.new()
			e.button_index = MOUSE_BUTTON_WHEEL_DOWN
			e.pressed = down
			e.position = Vector2(1450, 600)
			e.global_position = e.position
			root.push_input(e)
		await process_frame
	print("wheel over sidebar: zoom %.3f -> %.3f, sidebar scrolled %d -> %d  (expect zoom same, scrolled down)" % [z0, cam.zoom.x, s0, scroll.scroll_vertical])
	# a drag starting on the sidebar doesn't move the map
	var p0 := cam.position
	_press(Vector2(1450, 850), true)
	_move(Vector2(1450, 850), Vector2(900, 700))
	_press(Vector2(900, 700), false)
	await process_frame
	print("drag from sidebar: camera moved %s  (expect (0, 0))" % (cam.position - p0))
	quit()
