extends SceneTree
## Fighting in a shape in pictures (0.6, step 4): a block 20 files across, 20 deep, pushing into a Hollow Square's front side
## and into a U's bottom: a rank shoved back, then pushed through and broken apart; and a Wedge's tip in a Line.
## (Pushes are put straight in, a rank at a time, as the test does.)
## Run: --resolution 1600x900 --path . --script res://tests/shape_fight_shots.gd -- <folder>

const Rules = preload("res://scripts/rules/rules.gd")
const SHAPES := ["column", "wedge", "bowl", "square", "circle", "lbend", "echelon"]


func _initialize() -> void:
	_run.call_deferred()
	create_timer(1500.0).timeout.connect(quit)


func _shot(out: String, name: String) -> void:
	root.warp_mouse(Vector2(1560, 620))   # (the mouse off the groups: no card over the fight)
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))


var _seq := 100000


func _scene() -> Array:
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
	b.ais = []
	b.victory_rules = false
	b.running_rules = false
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
		x.men = 1200.0
		x.max_men = 1200.0
		x.wide = 0
		x.ranks = 8
		x.has_move = false
		x.attack_target = null
		x.spotted = true
		x.identified = true
	e.pos = u.pos + Vector2(0, 90000)
	b.form_now(u, "line")
	b.advance(2.0)
	return [b, cam, u, e]


func _push(b, u, e) -> void:
	var heads := maxi(roundi(e.w / float(Rules.KINDS["infantry"]["frontage"])), 1)
	e.stance = "push"
	e.force = 1.0
	b._clearing(u, e, float(heads) * 1.5 * b.CLEAR_SHARE)   # (one rank of the files before him, however many of them there are: 1 to 1.5 times his own files)
	e.cleared[u.id] = 0.0


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	for f in ["square", "bowl"]:
		var s: Array = await _scene()
		var b = s[0]
		var cam: Camera2D = s[1]
		var u = s[2]
		var e = s[3]
		b.form_now(u, f)
		b.advance(1.0)
		e.men = 400.0
		e.max_men = 400.0
		e.wide = 20
		e.ranks = 20
		e.w = e.width()
		e.d = e.depth()
		e.angle = u.angle + PI
		e.pos = u.pos + u.facing() * (u.depth() * 0.5 + e.d * 0.5 + 0.3)
		b.command({"kind": "attack", "unit": e.id, "target": u.id, "fast": false})
		var t0: float = b.time
		while not b.in_contact(u) and b.time - t0 < 30.0:
			b.advance(0.1)
		b.advance(3.0)
		cam.position = u.pos + u.facing() * u.depth() * (0.25 if f == "square" else 0.3)   # (the hollow under the mouse: no group's card over the fight)
		cam._set_zoom(clampf((1100.0 if f == "square" else 800.0) / maxf(u.width(), u.depth()), 1.0, 8.0))
		_push(b, u, e)
		b.advance(4.0)
		await _shot(out, "%s_1_a_rank_shoved_back" % f)
		var n := 0
		while b.units.filter(func(x): return x.side == u.side and x.state != "gone").size() < 2 and n < 12:
			_push(b, u, e)
			b.advance(4.0)
			n += 1
		b.advance(2.0)
		await _shot(out, "%s_2_pushed_through_broken_apart" % f)
		var was_zoom: Vector2 = cam.zoom
		var was_at: Vector2 = cam.position
		cam.position = u.pos + u.facing() * u.depth() * 0.5 if f == "square" else e.pos
		cam._set_zoom(clampf(800.0 / 40.0, 1.0, 8.0))
		await _shot(out, "%s_2b_close_up" % f)
		cam.position = was_at
		cam._set_zoom(was_zoom.x)
		b.advance(15.0)
		await _shot(out, "%s_3_15s_later" % f)
	var s: Array = await _scene()
	var b = s[0]
	var cam: Camera2D = s[1]
	var u = s[2]
	var e = s[3]
	b.form_now(u, "wedge")
	b.advance(1.0)
	e.angle = u.angle + PI
	e.pos = u.pos + u.facing() * (u.depth() * 0.5 + e.d * 0.5 + 0.3)
	b.command({"kind": "attack", "unit": e.id, "target": u.id, "fast": false})
	cam.position = u.pos + u.facing() * u.depth() * 0.5
	cam._set_zoom(clampf(800.0 / 120.0, 1.0, 8.0))
	b.advance(20.0)
	await _shot(out, "wedge_tip_in_a_line_20s")
	quit()
