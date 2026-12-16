extends SceneTree
## Apply to Whole Group in pictures (0.6, step 3): 1,200 foot in a Line 8 deep ordered into each shape: a third of the way,
## two thirds, and formed; then a Line ordered into a Square with an enemy line 70 m off coming at it: stopped where they
## stood when it touched, and 15 s into the fight.
## Run: --resolution 1600x900 --path . --script res://tests/shape_walk_shots.gd -- <folder> [shape]

const Rules = preload("res://scripts/rules/rules.gd")
const SHAPES := ["column", "wedge", "bowl", "square", "circle", "lbend", "echelon"]


func _initialize() -> void:
	_run.call_deferred()
	create_timer(1500.0).timeout.connect(quit)


func _shot(out: String, name: String) -> void:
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


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	var list: Array = SHAPES if args.size() < 2 else ([] if args[1] == "struck" else [args[1]])
	for f in list:
		var s: Array = await _scene()
		var b = s[0]
		var cam: Camera2D = s[1]
		var u = s[2]
		_seq += 1
		b._apply_order(u, {"kind": "shape", "unit": u.id, "formation": f, "seq": _seq})
		var len: float = u.reform_len
		var big: float = maxf(maxf(u.width(), u.depth()), Rules.size_of(u.type, 1200, 8).x)
		cam.position = u.pos
		cam._set_zoom(clampf(800.0 / big, 1.0, 8.0))
		b.advance(len / 3.0)
		await _shot(out, "%s_1_a_third_of_the_way" % f)
		b.advance(len / 3.0)
		await _shot(out, "%s_2_two_thirds" % f)
		b.advance(len / 3.0 + 3.0)
		await _shot(out, "%s_3_formed" % f)
	if args.size() < 2 or args[1] == "struck":
		var s: Array = await _scene()
		var b = s[0]
		var cam: Camera2D = s[1]
		var u = s[2]
		var e = s[3]
		e.angle = u.angle + PI
		e.w = e.width()
		e.d = e.depth()
		e.pos = u.pos + Vector2.from_angle(u.angle) * 70.0
		b.advance(0.5)
		_seq += 1
		b._apply_order(u, {"kind": "shape", "unit": u.id, "formation": "square", "seq": _seq})
		b.command({"kind": "attack", "unit": e.id, "target": u.id, "fast": false})
		cam.position = u.pos + Vector2.from_angle(u.angle) * 20.0
		cam._set_zoom(clampf(700.0 / 120.0, 1.0, 8.0))
		var t0: float = b.time
		while u.formation == "square" and b.time - t0 < 90.0:
			b.advance(0.2)
		await _shot(out, "struck_1_stopped_where_they_stood")
		b.advance(15.0)
		await _shot(out, "struck_2_15s_into_the_fight")
	quit()
