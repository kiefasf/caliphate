extends SceneTree
## Pictures of the explorer's views, as a player would see them: the game's tilted and straight-down cameras at
## several zooms, third person, first person, the free camera. Run: --path . --resolution 1500x844 --script
## res://tests/explore_shots.gd -- <folder>
func _init() -> void:
	_run.call_deferred()
func _shot(ex, out: String, name: String) -> void:
	for i in 90:
		await process_frame
	var t0 := Time.get_ticks_usec()
	for i in 60:
		await process_frame
	var ms := (Time.get_ticks_usec() - t0) / 60000.0
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("%s: %.0f fps, zoom %.1f, cam %s" % [name, 1000.0 / ms, ex.zoom, ex.cam.global_position])
func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	var ex = load("res://scenes/explore.tscn").instantiate()
	root.add_child(ex)
	while not ex.ready_to_move:
		await process_frame
	ex.help.visible = false
	var g: Vector2 = Vector2(ex.robot.position.x, ex.robot.position.z)
	# the tilted view as a battle opens, then out, then over the grove
	await _shot(ex, out, "1_tilted_24")
	ex.zoom = 6.0; ex._clamp(); ex._apply_projection(true)
	await _shot(ex, out, "2_tilted_6")
	ex.zoom = 1.0; ex._clamp(); ex._apply_projection(true)
	await _shot(ex, out, "3_tilted_1")
	ex.focus = g; ex.zoom = 8.0; ex._clamp(); ex._apply_projection(true)
	await _shot(ex, out, "4_tilted_grove_8")
	ex._set_view(0)
	await _shot(ex, out, "5_down_grove_8")
	ex.zoom = 30.0; ex._clamp(); ex._apply_projection(true)
	await _shot(ex, out, "6_down_grove_30")
	ex.zoom = 1.0; ex._clamp(); ex._apply_projection(true)
	await _shot(ex, out, "7_down_1")
	ex.focus = g; ex.zoom = 8.0; ex._clamp(); ex._apply_projection(true)
	ex._set_view(2)
	ex.yaw = 2.6; ex.behind = 3.5; ex.pitch = -0.12
	await _shot(ex, out, "8_third_person")
	ex._set_view(3)
	ex.yaw = 0.3; ex.pitch = -0.05
	await _shot(ex, out, "9_first_person")
	ex._set_view(4)
	ex.free_pos = ex.robot.position + Vector3(-40, 25, 60); ex.yaw = -0.6; ex.pitch = -0.3
	await _shot(ex, out, "10_free")
	# the hours, tilted over the grove
	ex._set_view(1)
	ex.focus = g; ex.zoom = 8.0; ex._clamp(); ex._apply_projection(true)
	for h in [6.4, 7.5, 12.0, 17.0, 18.3, 23.0]:
		ex.hour = h; ex.land.set_hour(h)
		await _shot(ex, out, "11_tilted_%02d%02d" % [int(h), int(fmod(h, 1.0) * 60)])
	ex._set_view(0)
	for h in [12.0, 23.0]:
		ex.hour = h; ex.land.set_hour(h)
		await _shot(ex, out, "12_down_%02d" % int(h))
	quit()
