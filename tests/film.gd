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


# ---- the player's hand: a pointer on screen, moved and clicked as a player would (the game reads the real mouse,
# so the real pointer is moved too; the recording does not show the system's pointer, so one is drawn)
var cur: Node2D = null
var mpos := Vector2(1700, 900)


func _cursor() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 128
	root.add_child(layer)
	cur = Node2D.new()
	layer.add_child(cur)
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(0, 27), Vector2(7, 21), Vector2(12, 32), Vector2(17, 30), Vector2(12, 19), Vector2(20, 19)])
	var fill := Polygon2D.new()
	fill.polygon = pts
	fill.color = Color.WHITE
	cur.add_child(fill)
	var edge := Line2D.new()
	edge.points = pts
	edge.closed = true
	edge.width = 2.0
	edge.default_color = Color.BLACK
	cur.add_child(edge)
	cur.scale = Vector2(1.2, 1.2)
	_put(mpos)


func _put(p: Vector2) -> void:
	mpos = p
	if cur != null:
		cur.position = p
	root.warp_mouse(p)
	var ev := InputEventMouseMotion.new()
	ev.position = p
	ev.global_position = p
	Input.parse_input_event(ev)


func _wait(secs: float) -> void:
	for i in maxi(1, int(secs * 30.0)):
		_put(mpos)
		await process_frame


func _glide(to: Vector2, secs := 0.7) -> void:
	var from := mpos
	var n := maxi(1, int(secs * 30.0))
	for i in n:
		var t := float(i + 1) / n
		t = t * t * (3.0 - 2.0 * t)
		_put(from.lerp(to, t))
		await process_frame


func _click(p: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	await _glide(p)
	await _wait(0.25)
	for down in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = button
		ev.pressed = down
		ev.position = p
		ev.global_position = p
		if down:
			ev.button_mask = MOUSE_BUTTON_MASK_LEFT if button == MOUSE_BUTTON_LEFT else MOUSE_BUTTON_MASK_RIGHT
		Input.parse_input_event(ev)
		cur.scale = Vector2(1.0, 1.0) if down else Vector2(1.2, 1.2)
		await _wait(0.12)
	await _wait(0.4)


func _scr(w: Vector2) -> Vector2:
	return b.get_viewport().get_canvas_transform() * w


func _find(text: String) -> Control:
	for n in current_scene.find_children("*", "", true, false):
		if n is Control and n.is_visible_in_tree() and "text" in n and String(n.text) == text:
			var c: Node = n
			while c != null and not (c is BaseButton):
				c = c.get_parent()
			return c if c is Control else n
	return null


func _press(text: String) -> void:
	var c := _find(text)
	if c == null:
		print("film: no button '%s'" % text)
		return
	await _click(c.get_global_rect().get_center())


func _key(k: Key) -> void:
	for down in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = k
		ev.physical_keycode = k
		ev.pressed = down
		Input.parse_input_event(ev)
		await process_frame


func _pause(on: bool) -> void:
	if b.paused != on:
		await _key(KEY_SPACE)
	await _wait(0.2)


## Right-click the group, then the button in its card (and the tab first, if given).
func _order(u, button: String, tab := "") -> void:
	await _click(_scr(u.pos), MOUSE_BUTTON_RIGHT)
	await _wait(0.6)
	if tab != "":
		await _press(tab)
		await _wait(0.4)
	await _press(button)


## A move as the player gives it: right-click the group, Move, then click where it should stand.
func _move_to(u, dest: Vector2) -> void:
	await _order(u, "Move")
	await _glide(_scr(dest), 1.2)
	await _wait(0.4)
	await _click(_scr(dest))



## A left-button drag as the player makes it: press at a, move to b, let go.
func _drag(a: Vector2, b2: Vector2, secs := 1.5) -> void:
	await _glide(a)
	await _wait(0.25)
	_button(a, true)
	cur.scale = Vector2(1.0, 1.0)
	await _wait(0.15)
	await _glide(b2, secs)
	await _wait(0.2)
	_button(b2, false)
	cur.scale = Vector2(1.2, 1.2)
	await _wait(0.5)


func _button(p: Vector2, down: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = down
	ev.position = p
	ev.global_position = p
	if down:
		ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(ev)


func _mine_active() -> Array:
	var a: Array = []
	for x in b.units:
		if x.side == b.me and x.is_active() and x.state != "gone":
			a.append(x)
	return a


func _run() -> void:
	var what: String = OS.get_cmdline_user_args()[0]
	await _scene()
	match what:
		"p_route":
			# my line holds the enemy; my riders, out on its side, are given a route drawn past his flank, round in a U
			# and into his back: all by the player's hand
			var r = null
			for x in b.units:
				if x.side == b.me and x.type in ["cavalry", "mobile"] and r == null:
					r = x
			var p := _pair(1200.0, 1200.0)
			var u = p[0]
			var e = p[1]
			var f: Vector2 = u.facing()
			var s: Vector2 = f.rotated(PI / 2)
			r.state = "idle"
			r.men = 1500.0
			r.max_men = 1500.0
			e.angle = u.angle + PI
			e.pos = u.pos + f * (u.depth() * 0.5 + e.depth() * 0.5 + 0.3)
			r.angle = u.angle
			r.pos = u.pos - f * 110.0   # (well behind my line, clear of it)
			r.gen_pos = r.gen_station()
			e.gen_pos = e.gen_station()
			b._update_visibility(true)
			b.command({"kind": "attack", "unit": e.id, "target": u.id, "fast": false})   # (the enemy's own order)
			b.command({"kind": "stance", "unit": e.id, "stance": "hold", "force": 1.0})
			b.paused = true
			_cursor()
			cam.position = u.pos - f * 20.0 + s * 30.0
			cam._set_zoom(clampf(520.0 / u.width(), 1.0, 8.0))
			await _wait(1.0)
			await _pause(false)
			var tc := 0.0
			while not b.in_contact(u) and tc < 20.0:
				await _play(1.0 / 30.0, 10.0)
				tc += 1.0 / 30.0
			await _play(0.5, 10.0)
			await _pause(true)
			await _order(u, "HOLD", "Engagement")
			await _wait(0.5)
			await _press("×")
			await _wait(0.3)
			await _order(r, "Charge along a route", "Manoeuvres")
			await _wait(0.8)
			var flank: float = e.width() * 0.5 + 35.0
			var pts := [r.pos + s * (r.width() * 0.5 + 3.0), u.pos + s * flank - f * 60.0, e.pos + s * flank, e.pos + s * flank + f * 50.0,
				e.pos + s * (flank - 20.0) + f * 75.0, e.pos + s * (e.width() * 0.2) + f * 62.0, e.pos + f * (e.depth() * 0.5 + 6.0)]
			await _glide(_scr(pts[0]))
			await _wait(0.4)
			_button(_scr(pts[0]), true)
			cur.scale = Vector2(1.0, 1.0)
			for i in range(1, pts.size()):
				await _glide(_scr(pts[i]), 0.9)
			await _wait(0.3)
			_button(_scr(pts.back()), false)
			cur.scale = Vector2(1.2, 1.2)
			print("film: route given %s" % str(b.order_on_way(r, "route") != null or r.has_move))
			await _wait(0.6)
			await _glide(Vector2(1750, 1000), 0.8)
			await _pause(false)
			var t := 0.0
			while t < 90.0 and e.state != "routing" and e.state != "gone":
				await _play(1.0 / 30.0, 10.0)
				t += 1.0 / 30.0
			print("route: enemy %s after %.0f s, bar %d%%" % [e.state, t, roundi(e.bar * 100.0)])
			var t2 := 0.0
			while t2 < 12.0 and e.state != "gone":
				cam.position = cam.position.lerp(e.pos, 0.04)
				await _play(1.0 / 30.0, 10.0)
				t2 += 1.0 / 30.0
		"p_split":
			# split a line in two by hand, then join the halves again: all through the card
			var p := _pair()
			var u = p[0]
			b.paused = true
			_cursor()
			cam.position = u.pos
			cam._set_zoom(clampf(900.0 / u.width(), 1.0, 8.0))
			await _wait(1.0)
			await _order(u, "Split")
			await _wait(1.0)
			await _press("Choose the parts")
			await _wait(0.8)
			var side: Vector2 = u.facing().rotated(PI / 2)
			var front: Vector2 = u.pos + u.facing() * (u.depth() * 0.5 - 0.5)
			await _drag(_scr(front - side * (u.width() * 0.5 - 0.6)), _scr(front - side * 0.3), 2.0)
			await _wait(1.0)
			await _press("Finalize selection")
			await _wait(1.0)
			await _press("Confirm split")
			await _wait(0.5)
			await _glide(Vector2(1700, 950), 0.8)
			await _pause(false)
			var t := 0.0
			while t < 40.0 and (_mine_active().size() < 2 or b.order_on_way(u, "split") != null):
				await _play(1.0 / 30.0, 10.0)
				t += 1.0 / 30.0
			print("film: split after %.1f s into %d groups" % [t, _mine_active().size()])
			await _play(3.0, 10.0)
			await _pause(true)
			var other = null
			for x in _mine_active():
				if x != u:
					other = x
			await _order(u, "Join")
			await _wait(1.0)
			await _press("Choose the groups")
			await _wait(0.8)
			await _click(_scr(other.pos))
			await _wait(0.8)
			await _press("Finalize selection")
			await _wait(0.8)
			await _press("Join groups")
			await _wait(0.5)
			await _glide(Vector2(1700, 950), 0.8)
			await _pause(false)
			t = 0.0
			while t < 40.0 and _mine_active().size() > 1:
				await _play(1.0 / 30.0, 10.0)
				t += 1.0 / 30.0
			print("film: joined after %.1f s, %d groups" % [t, _mine_active().size()])
			await _play(4.0, 10.0)
		"p_shield":
			# enemy archers in front, his riders behind: the rear ranks turn to face the riders, then shields up
			var a = null
			var r = null
			for x in b.units:
				if x.side != b.me and x.type == "archers" and a == null:
					a = x
				elif x.side != b.me and x.type in ["cavalry", "mobile"] and r == null:
					r = x
			var p := _pair()
			var u = p[0]
			for x in [a, r]:
				x.state = "idle"
				x.spotted = true
				x.identified = true
				x.has_move = false
				x.attack_target = null
			a.angle = u.angle + PI
			a.pos = u.pos + u.facing() * 120.0
			r.angle = u.angle
			r.pos = u.pos - u.facing() * 80.0
			a.gen_pos = a.gen_station()
			r.gen_pos = r.gen_station()
			b._update_visibility(true)   # (seen from the first frame, as in the game once it has looked)
			b.paused = true
			_cursor()
			cam.position = u.pos + u.facing() * 20.0
			cam._set_zoom(clampf(560.0 / u.width(), 1.0, 8.0))
			await _wait(1.0)
			await _order(u, "Select men", "Shield")
			await _wait(0.8)
			var side: Vector2 = u.facing().rotated(PI / 2)
			var back: Vector2 = u.pos - u.facing() * (u.depth() * 0.5 - 0.5)
			await _drag(_scr(back - side * (u.width() * 0.5 - 0.6)), _scr(back + side * (u.width() * 0.5 - 0.6)), 2.5)
			await _wait(1.0)
			await _click(_scr(r.pos))   # face his riders
			await _wait(1.0)
			await _press("Confirm")
			await _wait(0.5)
			await _glide(Vector2(1700, 950), 0.8)
			b.command({"kind": "fire_box", "unit": a.id, "pos": u.pos, "angle": u.angle, "w": u.width() + 6.0, "d": u.depth() + 6.0})   # (the enemy's own order: arrows on my line)
			await _pause(false)
			var t := 0.0
			var men0: float = u.men
			while t < 40.0 and u.men >= men0 - 1.0:
				await _play(1.0 / 30.0, 10.0)
				t += 1.0 / 30.0
			print("film: arrows hit after %.1f s, sels %d" % [t, u.sels.size()])
			await _play(1.5, 10.0)
			await _pause(true)
			await _order(u, "Shield wall", "Shield")
			await _wait(0.6)
			await _press("×")
			await _wait(0.3)
			await _glide(Vector2(1700, 950), 0.8)
			await _pause(false)
			await _play(25.0, 10.0)
			print("film: shield %s, men %d of %d" % [str(u.shield), roundi(u.men), roundi(men0)])
		"p_move":
			# a move as the player gives it, his general and messenger in view
			var p := _pair()
			var u = p[0]
			b.paused = true
			_cursor()
			cam._set_zoom(clampf(850.0 / u.width(), 1.0, 8.0))
			cam.position = u.pos - u.facing() * 25.0
			await _wait(1.5)
			var side: Vector2 = u.facing().rotated(PI / 2)
			var legs := [u.pos + u.facing() * 35.0, u.pos + u.facing() * 35.0 + side * 20.0, u.pos + side * 20.0]
			for dest in legs:
				await _move_to(u, dest)
				await _pause(false)
				var t := 0.0
				while t < 30.0:
					cam.position = cam.position.lerp(u.pos - u.facing() * 25.0, 0.04)
					await _play(1.0 / 30.0, 10.0)
					t += 1.0 / 30.0
					if t > 4.0 and not u.has_move and b.order_on_way(u, "move") == null:
						break
				await _play(1.0, 10.0)
				await _pause(true)
		"p_shapes":
			var p := _pair()
			var u = p[0]
			b.paused = true
			_cursor()
			cam.position = u.pos
			cam._set_zoom(clampf(900.0 / u.width(), 1.0, 8.0))
			await _wait(1.0)
			for f in ["wedge", "square", "circle"]:
				await _order(u, String(preload("res://scripts/battle/shapes.gd").NAMES[f]), "Arrangement")
				await _pause(false)
				await _play(2.0, 10.0)
				var n := 0
				while (u.formation != f or b.shape_walking(u)) and n < 40:
					await _play(1.0, 10.0)
					n += 1
				await _play(2.0, 10.0)
				await _pause(true)
		"p_rout":
			# my line holds the enemy; my riders, behind him, are sent into his back: all by the player's hand
			var r = null
			for x in b.units:
				if x.side == b.me and x.type in ["cavalry", "mobile"] and r == null:
					r = x
			var keep_r_men: float = r.men
			var p := _pair(1200.0, 1200.0)
			var u = p[0]
			var e = p[1]
			r.state = "idle"
			e.angle = u.angle + PI
			e.pos = u.pos + u.facing() * (u.depth() * 0.5 + e.depth() * 0.5 + 0.3)
			r.men = float(OS.get_cmdline_user_args()[1]) if OS.get_cmdline_user_args().size() > 1 else maxf(keep_r_men, 400.0)
			r.pos = e.pos + u.facing() * 60.0
			r.angle = u.angle + PI
			r.gen_pos = r.gen_station()
			e.gen_pos = e.gen_station()
			b.command({"kind": "attack", "unit": e.id, "target": u.id, "fast": false})   # (the enemy's own order)
			b.command({"kind": "stance", "unit": e.id, "stance": "hold", "force": 1.0})
			b.paused = true
			_cursor()
			cam.position = e.pos + u.facing() * 28.0
			cam._set_zoom(clampf(800.0 / u.width(), 1.0, 8.0))
			await _wait(1.0)
			await _pause(false)
			var tc := 0.0
			while not b.in_contact(u) and tc < 20.0:   # (HOLD can be clicked only once they fight)
				await _play(1.0 / 30.0, 10.0)
				tc += 1.0 / 30.0
			await _play(0.5, 10.0)
			await _pause(true)
			print("film: fighting %s after %.1f s" % [str(b.in_contact(u)), tc])
			await _order(u, "HOLD", "Engagement")
			await _wait(0.5)
			await _press("×")   # close the card
			await _wait(0.3)
			print("film: riders on screen at %s" % str(_scr(r.pos)))
			await _click(_scr(r.pos))   # select the riders
			await _wait(0.4)
			await _click(_scr(e.pos), MOUSE_BUTTON_RIGHT)   # right-click the enemy: attack
			print("film: riders selected %s, attacking %s" % [str(r.selected), str(r.attack_target == e or b.order_on_way(r, "attack") != null)])
			await _wait(0.6)
			await _glide(Vector2(1700, 950), 0.8)
			await _pause(false)
			var t := 0.0
			while t < 60.0 and e.state != "routing" and e.state != "gone":
				cam.position = cam.position.lerp(e.pos + u.facing() * 15.0, 0.08)
				await _play(1.0 / 30.0, 10.0)
				t += 1.0 / 30.0
			print("rout: enemy %s after %.0f s, bar %d%%, riders %s" % [e.state, t, roundi(e.bar * 100.0), r.state])
			var t2 := 0.0
			var done := 0.0
			while t2 < 30.0 and e.state != "gone" and done < 2.0:
				cam.position = cam.position.lerp(e.pos, 0.06)
				await _play(1.0 / 30.0, 10.0)
				t2 += 1.0 / 30.0
				if e.state != "routing":
					done += 1.0 / 30.0
			print("after: %s, %.0f m from where it broke" % [e.state, e.pos.distance_to(u.pos)])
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
