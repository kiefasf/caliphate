extends SceneTree
## The wheel over the group pop-up scrolls its orders and nothing else (found 13 Dec 2026: "when
## scrolling down the tab, when reaching the end of the scroll, the tab closes as map zooms out"):
## for infantry, archers and riders, on every tab, the wheel is turned down well past the end and
## back up past the top; the pop-up stays open and the map's zoom never changes.
## Run: --path . --resolution 1600x900 --script res://tests/popup_wheel_shots.gd -- <folder>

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


func _wheel(at: Vector2, down: bool) -> void:
	for pressed in [true, false]:
		var m := InputEventMouseButton.new()
		m.button_index = MOUSE_BUTTON_WHEEL_DOWN if down else MOUSE_BUTTON_WHEEL_UP
		m.pressed = pressed
		m.factor = 1.0
		m.position = at
		m.global_position = at
		root.push_input(m)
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
	for type in ["infantry", "archers", "mobile"]:
		var u = null
		for x in b.units:
			if x.side == b.me and x.type == type:
				u = x
				break
		cam.position = u.pos
		for i in 6:
			await process_frame
		var ct: Transform2D = b.get_viewport().get_canvas_transform()
		for tab in pop.TABS[pop._kind(u)].size():
			pop.open(u, ct * u.pos, b._screen_rect(u))
			pop._tab = tab
			pop._fill()
			for i in 6:
				await process_frame
			var z0: Vector2 = cam.zoom
			var sc: ScrollContainer = pop._scroll
			var r := sc.get_global_rect()
			var at := r.position + Vector2(r.size.x * 0.5, r.size.y * 0.5)
			var name: String = pop.TABS[pop._kind(u)][tab][0]
			var most := 0
			for k in 40:
				await _wheel(at, true)
				most = maxi(most, sc.scroll_vertical)
			var open_down: bool = pop.visible
			for k in 40:
				await _wheel(at, false)
			_check(open_down and pop.visible and cam.zoom == z0, "%s, %s tab: wheel down past the end (scrolled to %d) and up past the top: still open %s, zoom kept %s" % [type, name, most, pop.visible, cam.zoom == z0])
			if type == "infantry" and tab == 1:
				for k in 40:
					await _wheel(at, true)
				for i in 6:
					await process_frame
				root.get_texture().get_image().save_png(out.path_join("wheel_end.png"))
			pop.close()
	print("%d FAILED" % fails if fails else "all passed")
	quit()
