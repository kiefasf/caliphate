extends SceneTree
## Frame rate with the mobile unit riding a route as a column, and forming line (Game Design 6.5).
## Run: --path . --script res://tests/fps_route.gd

func _initialize() -> void:
	_run.call_deferred()
	create_timer(200.0).timeout.connect(quit)


func _fps(label: String) -> void:
	for i in 20:
		await process_frame
	var t0 := Time.get_ticks_usec()
	for i in 120:
		await process_frame
	print("%s: %d fps" % [label, roundi(120.0 / ((Time.get_ticks_usec() - t0) / 1e6))])


func _run() -> void:
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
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
	var m = null
	for x in b.units:
		if x.side == 0 and x.type == "mobile":
			m = x
	var right := Vector2.from_angle(m.angle + PI / 2.0)
	var p0: Vector2 = m.pos + right * (m.width() * 0.5 + 20.0)
	b.command({"kind": "route", "unit": m.id, "path": [p0, p0 + right * 400.0, p0 + right * 400.0 + m.facing() * 300.0]})
	b.paused = false
	b.speed = 4.0
	for i in 60:
		await process_frame
	for z in [0.51, 3.4, 8.0]:
		cam.position = m.pos
		cam._set_zoom(z)
		await _fps("column riding, zoom %.2f" % z)
	b.paused = true
	while m.col:
		b.advance(1.0)
	b.paused = false
	b.speed = 1.0
	cam.position = m.pos
	cam._set_zoom(3.4)
	await _fps("forming line, zoom 3.40")
	quit()
