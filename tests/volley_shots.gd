extends SceneTree
## The arrows you see (7.5, Part 5): our archers shooting at enemy foot 100 m off (the front three rows straight, the
## rest lobbed), and at 250 m (all lobbed); the arrows stuck in the ground, fading; seen from above and tilted.
## Run: --path . --script res://tests/volley_shots.gd -- <folder>


func _initialize() -> void:
	_run.call_deferred()
	create_timer(200.0).timeout.connect(quit)


func _shot(out: String, name: String) -> void:
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))


## The camera tilted (0.6) or straight down (1.0), without touching your settings file (set_tilted saves it).
func _tilt(cam, t: float) -> void:
	cam.tilt = t
	cam._set_zoom(cam.zoom.x)
	cam.view_changed.emit()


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
	var a = null
	var e = null
	for x in b.units:
		if x.side == 0 and x.type == "archers" and a == null:
			a = x
		if x.side == 1 and x.type == "infantry" and e == null:
			e = x
	for x in b.units:
		if x != a and x != e:
			x.state = "gone"
			x.pos = Vector2(-90000 - x.id * 500, -90000)
	a.men = 300.0
	a.max_men = 300.0
	e.men = 600.0
	e.max_men = 600.0
	e.angle = a.angle + PI
	e.pos = a.pos + a.facing() * 100.0
	e.spotted = true
	e.identified = true
	for k in 5:
		b.advance(50.0)   # (each block forms up at its new size)
	e.pos = a.pos + a.facing() * 100.0
	b.advance(30.0)
	b.command({"kind": "fire_box", "unit": a.id, "pos": e.pos, "angle": e.angle, "w": e.width(), "d": e.depth()})
	var t_o: float = b.time
	while not a.shooting and b.time - t_o < 30.0:
		b.advance(0.1)   # (the general says it first)
	for k in 40:
		b.advance(0.1)
	print("100 m: shooting ", a.shooting, ", arrows ", b.flights.size(), ", ", b.events.slice(-1))
	cam.position = (a.pos + e.pos) * 0.5
	cam._set_zoom(9.0)
	_tilt(cam, 1.0)
	await _shot(out, "v1_100m_above")
	_tilt(cam, 0.6)
	for i in 60:
		await process_frame
	await _shot(out, "v2_100m_tilted")
	b.command({"kind": "stop_fire", "unit": a.id})
	while a.shooting:
		b.advance(0.1)
	for k in 50:
		b.advance(0.1)   # (all landed: stuck in the ground and the shields, the first fading)
	await _shot(out, "v3_stuck_fading")
	_tilt(cam, 1.0)
	e.pos = a.pos + a.facing() * 250.0
	b.advance(1.0)
	b.flights = []
	a.shooting = false
	b.command({"kind": "fire_box", "unit": a.id, "pos": e.pos, "angle": e.angle, "w": e.width(), "d": e.depth()})
	t_o = b.time
	while not a.shooting and b.time - t_o < 30.0:
		b.advance(0.1)
	for k in 150:
		b.advance(0.1)
	print("250 m: arrows ", b.flights.size())
	cam.position = (a.pos + e.pos) * 0.5
	cam._set_zoom(3.4)
	_tilt(cam, 0.6)
	for i in 60:
		await process_frame
	await _shot(out, "v4_250m_tilted")
	quit()
