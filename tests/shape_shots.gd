extends SceneTree
## The foot shapes in pictures (0.6, step 2): 1,200 men standing in each shape; then an enemy line of 1,200 sent at its
## front, 25 s into the fight, with 5 more of ours falling a second (as tests/shape_rules.gd).
## Run: --resolution 1600x900 --path . --script res://tests/shape_shots.gd -- <folder> [shape]

const Rules = preload("res://scripts/rules/rules.gd")
const SHAPES := ["column", "wedge", "bowl", "square", "circle", "lbend", "echelon"]


func _initialize() -> void:
	_run.call_deferred()
	create_timer(900.0).timeout.connect(quit)


func _shot(out: String, name: String) -> void:
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	var list: Array = SHAPES if args.size() < 2 else [args[1]]
	for f in list:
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
		b.form_now(u, f)
		b.advance(3.0)
		var big: float = maxf(u.width(), u.depth())
		cam.position = u.pos
		cam._set_zoom(clampf(700.0 / big, 1.0, 8.0))
		await _shot(out, "%s_1_standing" % f)
		e.angle = u.angle + PI
		e.w = e.width()
		e.d = e.depth()
		e.pos = u.pos + Vector2.from_angle(u.angle) * (u.depth() / 2.0 + e.depth() / 2.0 + 0.5)
		b.command({"kind": "attack", "unit": e.id, "target": u.id, "fast": false})
		for k in 25:
			b.advance(1.0)
			b._lose(u, 5.0, 1.0)
		cam.position = u.pos + Vector2.from_angle(u.angle) * u.depth() * 0.3
		cam._set_zoom(clampf(600.0 / big, 1.0, 8.0))
		await _shot(out, "%s_2_struck_25s" % f)
		for k in 30:
			b.advance(1.0)
		await _shot(out, "%s_3_30s_after_losses" % f)
	quit()
