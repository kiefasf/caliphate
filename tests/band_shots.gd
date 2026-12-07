extends SceneTree
## The mobile unit in its irregular bands (Game Design 6.5): standing, close in and on the map,
## then forming its bands at the end of a route.
## Run: --path . --script res://tests/band_shots.gd -- <folder>

func _initialize() -> void:
	_run.call_deferred()
	create_timer(200.0).timeout.connect(quit)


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
	var cam: Camera2D = null
	var b = null
	for n in current_scene.get_children():
		if n is Camera2D:
			cam = n
		if "units" in n:
			b = n
	b.ais.clear()
	b.paused = true
	b.messengers = false
	var m = null
	for x in b.units:
		if x.side == 0 and x.type == "mobile":
			m = x
	print("mobile unit: %d riders, %.0f m wide, %.1f m deep, %d bands" % [m.count(), m.width(), m.depth(), b.Rules.bands_of(b.Rules.files_of(m.count(), m.ranks)).size()])
	cam.position = m.pos
	for t in [false, true]:
		cam.set_tilted(t)
		var tag := "tilted" if t else "flat"
		cam._set_zoom(4.0)
		await _shot(out, "close_%s" % tag)
		cam._set_zoom(9.0)
		await _shot(out, "closer_%s" % tag)
		cam._set_zoom(1.2)
		await _shot(out, "map_%s" % tag)
	# a route, then forming its bands at the end
	var right := Vector2.from_angle(m.angle + PI / 2.0)
	var p0: Vector2 = m.pos + right * (m.width() * 0.5 + 20.0)
	b.command({"kind": "route", "unit": m.id, "path": [p0, p0 + right * 300.0, p0 + right * 300.0 + m.facing() * 400.0]})
	var t0: float = b.time
	while (m.col or b.time - t0 < 20.0) and b.time - t0 < 400.0:
		b._step()
	var formed_at: float = b.time
	cam.set_tilted(true)
	cam._set_zoom(3.4)
	for k in [2.0, 10.0, 40.0]:
		while b.time - formed_at < k:
			b._step()
		cam.position = m.pos
		await _shot(out, "forming_%02ds" % int(k))
	quit()
