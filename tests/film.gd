extends SceneTree
## Films one scene for the video: set up in position, then the game plays on its own while Godot's recorder runs.
## Run: --path . --resolution 1920x1080 --write-movie out.avi --fixed-fps 30 --script res://tests/film.gd -- <scene>

var b = null
var cam: Camera2D = null


func _initialize() -> void:
	_run.call_deferred()


func _scene() -> void:
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 30:
		await process_frame
	for n in current_scene.get_children():
		if n is Camera2D:
			cam = n
		if "units" in n:
			b = n
	b.messengers = true   # (orders ride out with a messenger, as in the game)
	b.ais = []
	b.victory_rules = false   # (the other groups are taken off the field for the shot: no "victory" for that)
	b.running_rules = true   # (falling back and fleeing, as in the game)
	preload("res://scripts/settings.gd")._cfg().set_value("battle", "enemy_bars", true)   # (in memory only: the player's saved settings stay as they are)
	root.warp_mouse(Vector2(1900, 1060))
	for n in current_scene.find_children("*", "", true, false):
		if n.get_script() == preload("res://scripts/battle/sky.gd"):
			n.visible = false   # (the drifting clouds hid the fight on film: the camera's view only)
		if "_hover_panel" in n:
			n._hover_panel.modulate.a = 0.0   # (no info box over the men when the mouse passes)


func _pair(men_u := 1200.0, men_e := 1200.0) -> Array:
	var u = null
	var e = null
	for x in b.units:
		if x.side == b.me and x.type == "infantry" and u == null:
			u = x
		elif x.side != b.me and x.type == "infantry" and e == null:
			e = x
	for x in b.units:
		if x != u and x != e:
			x.state = "gone"
			x.pos = Vector2(-90000 - x.id * 500, -90000)
	for x in [u, e]:
		x.wide = 0
		x.ranks = 8
		x.has_move = false
		x.attack_target = null
		x.spotted = true
		x.identified = true
	u.men = men_u
	u.max_men = men_u
	e.men = men_e
	e.max_men = men_e
	e.pos = u.pos + Vector2(0, 90000)
	b.form_now(u, "line")
	b.advance(2.0)
	return [u, e]


func _play(seconds: float, speed := 10.0) -> void:
	b.speed = speed
	b.paused = false
	var t := 0.0
	while t < seconds:
		await process_frame
		t += 1.0 / 30.0


func _run() -> void:
	var what: String = OS.get_cmdline_user_args()[0]
	await _scene()
	match what:
		"shapes":
			var p := _pair()
			var u = p[0]
			cam.position = u.pos
			cam._set_zoom(clampf(900.0 / u.width(), 1.0, 8.0))
			for f in ["wedge", "square", "circle", "bowl"]:
				b.order_shape(u, f)
				await _play(2.0, 10.0)
				var n := 0
				while (u.formation != f or b.shape_walking(u)) and n < 40:
					await _play(1.0, 10.0)
					n += 1
				await _play(3.0, 10.0)
		"move":
			var p := _pair()
			var u = p[0]
			cam._set_zoom(clampf(700.0 / u.width(), 1.0, 8.0))
			var start: Vector2 = u.pos
			var legs := [[start + u.facing() * 35.0, u.angle],
				[start + u.facing() * 35.0 + u.facing().rotated(PI / 2) * 15.0, u.angle],
				[start + u.facing().rotated(PI / 2) * 15.0, u.angle]]
			for leg in legs:
				b.command({"kind": "move", "unit": u.id, "pos": leg[0], "angle": leg[1], "fast": false})
				var t := 0.0
				while t < 25.0:
					cam.position = cam.position.lerp(u.pos, 0.08) if t > 0.0 else u.pos
					await _play(1.0 / 30.0, 10.0)
					t += 1.0 / 30.0
					if t > 4.0 and u.pos.distance_to(leg[0]) < 1.0:
						break
				await _play(1.5, 10.0)
		"rout":
			b.running_rules = true
			var r = null
			for x in b.units:
				if x.side == b.me and x.type in ["cavalry", "mobile"] and r == null:
					r = x
			var keep_r_men: float = r.men
			var p := _pair(1200.0, 1200.0)
			var u = p[0]
			var e = p[1]
			r.state = "idle"
			# the enemy faces my line, close enough to fight at once; my riders wait well behind him
			e.angle = u.angle + PI
			e.pos = u.pos + u.facing() * (u.depth() * 0.5 + e.depth() * 0.5 + 0.3)
			r.men = float(OS.get_cmdline_user_args()[1]) if OS.get_cmdline_user_args().size() > 1 else maxf(keep_r_men, 400.0)   # (fewer riders: they fall back to a spot rather than flee the field)
			r.angle = u.angle
			r.pos = e.pos + u.facing() * 60.0
			r.angle = u.angle + PI
			r.gen_pos = r.gen_station()   # (his general rides with him: orders reach him as fast as in a battle)
			e.gen_pos = e.gen_station()
			b.command({"kind": "attack", "unit": e.id, "target": u.id, "fast": false})
			b.command({"kind": "stance", "unit": u.id, "stance": "hold", "force": 1.0})
			b.command({"kind": "stance", "unit": e.id, "stance": "hold", "force": 1.0})
			cam.position = e.pos + u.facing() * 50.0
			cam._set_zoom(clampf(1100.0 / u.width(), 1.0, 8.0))
			await _play(1.0, 10.0)   # (at x10: ten seconds of the fight before the riders are sent)
			b.command({"kind": "attack", "unit": r.id, "target": e.id, "fast": true})
			var t := 0.0
			while t < 60.0 and e.state != "routing" and e.state != "gone":
				cam.position = cam.position.lerp(e.pos + u.facing() * 30.0, 0.08)
				await _play(1.0 / 30.0, 10.0)
				t += 1.0 / 30.0
			print("rout: enemy %s after %.0f s, bar %d%%, riders %s, touching him %s" % [e.state, t, roundi(e.bar * 100.0), r.state, str(r.engaged.has(e))])
			var t2 := 0.0
			cam._set_zoom(clampf(1000.0 / u.width(), 0.5, 8.0))
			var done := 0.0
			while t2 < 30.0 and e.state != "gone" and done < 2.0:   # (on till they have gathered and re-formed, and two seconds more)
				cam.position = cam.position.lerp(e.pos, 0.08)   # (the camera goes with them as they run)
				await _play(1.0 / 30.0, 10.0)
				t2 += 1.0 / 30.0
				if e.state != "routing":
					done += 1.0 / 30.0
			print("after: %s, %.0f m from where it broke" % [e.state, e.pos.distance_to(u.pos)])
	quit()
