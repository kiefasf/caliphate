extends SceneTree
## Your horse can be clicked while it rides (your words: "I should be able to select them always
## just like every other group"): on a fast move and along a route, on the map (tilted and flat)
## and close in. Also how fast they go against a messenger.
## Run: --path . --script res://tests/select_running.gd -- <folder>

var b
var cam: Camera2D


func _initialize() -> void:
	_run.call_deferred()
	create_timer(120.0).timeout.connect(quit)


func _check(u, what: String) -> void:
	for tilted in [true, false]:
		cam.set_tilted(tilted)
		for z in [1.0, 4.0]:
			cam._set_zoom(z)
			cam.position = u.pos
			for i in 4:
				await process_frame
			var pts: Array = [u.pos]
			if z < b.MEN_ZOOM and b.map_off.has(u.id) or (z < b.MEN_ZOOM and b._tilt() < 0.999):
				var bx: Dictionary = b._boxes(u, z)
				var lift: float = float(bx["s"]) * 0.45 / b._tilt() if b._tilt() < 0.999 else 0.0
				pts.append(u.pos + b.map_off.get(u.id, Vector2.ZERO) - Vector2(0, lift * b._flip()))
			var ok := true
			for p in pts:
				if b._unit_at(p, b.me) != u:
					ok = false
			print("%s  %s, %s, zoom %.1f: clicked at %d spot(s)" % ["PASS" if ok else "FAIL", what, "tilted" if tilted else "flat", z, pts.size()])


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 30:
		await process_frame
	for n in current_scene.get_children():
		if n is Camera2D:
			cam = n
		if "units" in n:
			b = n
	b.ais.clear()
	b.paused = true
	b.messengers = false
	var m = null
	for u in b.units:
		if u.side == b.me and u.type == "mobile":
			m = u
	var p0: Vector2 = m.pos
	b.command({"kind": "move", "unit": m.id, "pos": p0 + m.facing() * 600.0, "angle": m.angle, "fast": true})
	for i in int(20.0 / b.Rules.STEP):
		b._step()
	var a: Vector2 = m.pos
	for i in int(5.0 / b.Rules.STEP):
		b._step()
	print("horse on a fast move: %.1f m/s (a messenger: %.1f m/s)" % [m.pos.distance_to(a) / 5.0, b.Rules.MESSENGER_SPEED])
	await _check(m, "fast move")
	var q: Vector2 = m.pos
	var right: Vector2 = m.facing().orthogonal()
	b.command({"kind": "route", "unit": m.id, "path": [q, q + right * 300.0, q + right * 300.0 + m.facing() * 300.0]})
	for i in int(25.0 / b.Rules.STEP):
		b._step()
	a = m.pos
	for i in int(5.0 / b.Rules.STEP):
		b._step()
	print("horse on a route, col %s: %.1f m/s" % [str(m.col), m.pos.distance_to(a) / 5.0])
	await _check(m, "route")
	quit()
