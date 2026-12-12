extends SceneTree
## Films staged scenes of real orders for the early development trailer (12 Dec 2026). Each shot is
## saved frame by frame (30 a second) as pictures, to be cut together with sound by cut.sh.
## Run: --path . --resolution 1920x1080 --script res://tests/trailer/film.gd -- <folder> <scene>
## Scenes: open (the armies, the advance, the lines meeting), flank (riders round a flank onto a rear),
## u (a backstep U closing round an enemy block; riders on his back; he breaks).

const Unit = preload("res://scripts/battle/unit.gd")
const UnitTypes = preload("res://scripts/battle/unit_types.gd")
const Rules = preload("res://scripts/rules/rules.gd")
const FPS := 30.0

var b
var cam
var out := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	var scene: String = args[1]
	seed(11)
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 30:
		await process_frame
	for n in current_scene.get_children():
		if "units" in n:
			b = n
		if n is Camera2D:
			cam = n
	b.messengers = false
	b.victory_rules = false
	b.ais.clear()
	b.paused = true
	b.film = true
	_hide_screen()
	match scene:
		"open":
			await _open()
		"flank":
			await _flank()
		"u":
			await _u()
	quit()


## Only the field: no bars, panels, map or news on the film.
func _hide_screen() -> void:
	for n in current_scene.find_children("*", "CanvasLayer", true, false):
		n.visible = false
	Rules.set_show_names(false)


func _only(keep: Array) -> void:
	for x in b.units:
		if not keep.has(x):
			x.state = "gone"
			x.pos = Vector2(-90000 - x.id * 500, -90000)


func _first(side: int, type: String):
	for x in b.units:
		if x.side == side and x.type == type and x.state != "gone":
			return x
	return null


## One shot: `secs` long, the battle running `speed` times as fast as life, the camera going from
## [where, zoom] to [where, zoom] (eased). `where` may be a Callable giving the place each frame.
func _film(name: String, secs: float, speed: float, from: Array, to: Array) -> void:
	var dir := out.path_join(name)
	DirAccess.make_dir_recursive_absolute(dir)
	var n := int(secs * FPS)
	for i in n:
		var t := smoothstep(0.0, 1.0, float(i) / maxf(n - 1, 1))
		var p0: Vector2 = from[0].call() if from[0] is Callable else from[0]
		var p1: Vector2 = to[0].call() if to[0] is Callable else to[0]
		cam.position = p0.lerp(p1, t)
		cam._set_zoom(exp(lerpf(log(float(from[1])), log(float(to[1])), t)))
		if speed > 0.0:
			b.advance(speed / FPS)
		for u in b.units:
			u.selected = false
		await process_frame
		await process_frame
		root.get_texture().get_image().save_png(dir.path_join("%05d.png" % i))
	print("filmed %s: %d frames, battle at %s" % [name, n, b.time_text()])


func _mid() -> Vector2:
	var c := Vector2.ZERO
	var k := 0
	for u in b.units:
		if u.is_active():
			c += u.pos
			k += 1
	return c / maxf(k, 1)


# --- the armies: deployed, advancing, the lines meeting (the men seen up close) ---
func _open() -> void:
	b.add_ai(0)
	b.add_ai(1)
	var m := _mid()
	var g = _first(0, "infantry")
	await _film("open_1_armies", 7.0, 0.0, [m + Vector2(0, 120), 0.9], [m, 1.5])
	var along := func() -> Vector2: return g.pos + Vector2(0, -60)
	await _film("open_2_advance", 7.0, 6.0, [along, 2.4], [along, 2.8])
	# on till the first foot meet
	var inf = g
	while b.time < 3600.0:
		b.advance(1.0)
		var met := false
		for u in b.units:
			if u.type == "infantry" and u.state == "fighting":
				met = true
				inf = u
		if met:
			break
	b.advance(6.0)
	var at: Vector2 = inf.pos + inf.facing() * inf.depth() * 0.5
	await _film("open_3_clash", 8.0, 1.0, [at + Vector2(-30, 10), 4.5], [at, 7.0])


# --- riders round a flank, onto the rear of a block fighting head-on; it breaks and runs ---
func _flank() -> void:
	var a = _first(0, "infantry")
	var e = _first(1, "infantry")
	var r = _first(0, "mobile")
	_only([a, e, r])
	a.men = 1000.0; a.max_men = 1000.0
	e.men = 1000.0; e.max_men = 1000.0
	r.men = 500.0; r.max_men = 500.0
	e.angle = a.angle + PI
	e.pos = a.pos + a.facing() * 140.0
	b.command({"kind": "attack", "unit": a.id, "target": e.id, "fast": false})
	b.command({"kind": "attack", "unit": e.id, "target": a.id, "fast": false})
	b.advance(40.0)
	# the riders wait off our left, then ride round his end and in behind him
	var side: Vector2 = Vector2.from_angle(a.angle - PI / 2.0)
	var f: Vector2 = a.facing()
	r.angle = a.angle
	r.pos = a.pos + side * (a.width() * 0.5 + 110.0)
	b.advance(1.0)
	var p0: Vector2 = r.pos + f * 30.0
	var p1: Vector2 = e.pos + side * (e.width() * 0.5 + 80.0)
	var p2: Vector2 = e.pos + side * (e.width() * 0.5 + 60.0) + f * (e.depth() * 0.5 + 110.0)
	var p3: Vector2 = e.pos + f * (e.depth() * 0.5 + 110.0) + side * 20.0
	b.command({"kind": "route", "unit": r.id, "path": [p0, p1, p2, p3]})
	var head := func() -> Vector2: return r.pos + r.facing() * r.d * 0.5
	await _film("flank_1_ride", 9.0, 2.5, [head, 3.6], [head, 3.6])
	while r.col and b.time < 2000.0:
		b.advance(0.2)
	var back := func() -> Vector2: return e.pos - e.facing() * e.depth() * 0.5
	await _film("flank_2_charge", 7.0, 1.0, [back, 4.0], [back, 5.5])
	var t0: float = b.time
	while e.state != "routing" and b.time - t0 < 240.0:
		b.advance(0.5)
	print("flank: enemy %s after %.0f s more, %d men left" % [e.state, b.time - t0, int(e.men)])
	await _film("flank_3_break", 8.0, 2.5, [func() -> Vector2: return e.pos, 3.6], [func() -> Vector2: return e.pos, 2.4])


# --- a backstep U closes round an enemy block; riders charge his back; he breaks ---
func _u() -> void:
	var a = _first(0, "infantry")
	var e = _first(1, "infantry")
	var c = _first(0, "mobile")
	_only([a, e, c])
	a.men = 1200.0; a.max_men = 1200.0
	e.men = 900.0; e.max_men = 900.0
	c.men = 400.0; c.max_men = 400.0
	c.pos = Vector2(-80000, -80000)
	b.command({"kind": "arrange", "unit": a.id, "ranks": a.ranks / 2})
	b.advance(1.0)
	while a.reform_t < 1.0 and b.time < 300.0:
		b.advance(1.0)
	e.angle = a.angle + PI
	e.pos = a.pos + a.facing() * (a.depth() * 0.5 + e.depth() * 0.5 + 0.3)
	b.begin_fight(a, e)
	b.advance(3.0)
	b.command({"kind": "backstep", "unit": a.id, "pos": a.pos - a.facing() * 40.0})
	await _film("u_1_close", 10.0, 4.0, [e.pos, 3.4], [func() -> Vector2: return e.pos, 3.8])
	b.advance(15.0)
	c.state = "idle"
	c.angle = e.angle
	c.pos = e.pos - e.facing() * (e.depth() * 0.5 + c.depth() * 0.5 + 120.0)
	b.advance(0.2)
	b.command({"kind": "attack", "unit": c.id, "target": e.id, "fast": true})
	var mid := func() -> Vector2: return (c.pos + e.pos) * 0.5
	await _film("u_2_riders", 8.0, 1.5, [mid, 3.6], [func() -> Vector2: return e.pos, 4.2])
	var t0: float = b.time
	while e.state != "routing" and b.time - t0 < 120.0:
		b.advance(0.5)
	print("u: enemy %s after %.0f s more" % [e.state, b.time - t0])
	await _film("u_3_break", 8.0, 2.5, [func() -> Vector2: return e.pos, 3.6], [func() -> Vector2: return e.pos, 2.2])
