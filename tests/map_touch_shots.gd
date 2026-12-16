extends SceneTree
## Shapes packed close (17 Dec 2026: "make sure they're drawn in a way that don't fuse into enemy groups, and not even
## each other. Check the top down view as well"): a Wedge with an enemy Line against its tip and its own Line close
## behind it, a Hollow Square beside it with an enemy Line pressed on its far side, a Circle on its other side. Pictures
## tilted and straight down; and every pair of symbols measured for overlap on the screen.
var out := ""
var cam = null
var b = null


func _initialize() -> void:
	_run.call_deferred()
	create_timer(300.0).timeout.connect(quit)


func _shot(name: String) -> void:
	for i in 10:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("shot ", name)


func _run() -> void:
	out = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 30:
		await process_frame
	for n in current_scene.get_children():
		if n is Camera2D:
			cam = n
		if "units" in n:
			b = n
	b.messengers = false
	b.paused = true
	b.ais = []
	b.victory_rules = false
	var mine: Array = []
	var foes: Array = []
	for x in b.units:
		if x.type == "infantry":
			(mine if x.side == b.me else foes).append(x)
	var keep: Array = [mine[0], mine[1], mine[2], mine[3], foes[0], foes[1]]
	for x in b.units:
		if not x in keep:
			x.state = "gone"
			x.pos = Vector2(-90000 - x.id * 500, -90000)
	var W = mine[0]
	var S = mine[1]
	var C = mine[2]
	var L = mine[3]
	var E1 = foes[0]
	var E2 = foes[1]
	var at := Vector2(4000, 3000)
	for x in [W, S, C, L]:
		x.angle = -PI / 2.0
		x.has_move = false
	b.form_now(W, "wedge")
	b.form_now(S, "square")
	b.form_now(C, "circle")
	b.form_now(L, "line")
	var up := Vector2(0, -1)
	var right := Vector2(1, 0)
	W.pos = at
	S.pos = W.pos + right * (W.width() * 0.5 + S.width() * 0.5 + 3.0) + up * (W.depth() * 0.5 - S.depth() * 0.5)   # (its front level with the Wedge's tip)
	C.pos = W.pos - right * (W.width() * 0.5 + C.width() * 0.5 + 3.0)
	L.pos = W.pos - up * (maxf(W.depth() * 0.5, maxf(S.depth() - W.depth() * 0.5, C.depth() * 0.5)) + L.depth() * 0.5 + 3.0)
	E1.angle = PI / 2.0
	E1.has_move = false
	E1.pos = W.pos + up * (W.depth() * 0.5 + E1.depth() * 0.5 + 0.5)
	E2.angle = PI
	E2.has_move = false
	E2.pos = S.pos + right * (S.width() * 0.5 + E2.depth() * 0.5 + 0.5)
	b.bodies.place_all()
	b.dbg_mouse = Vector2(1590, 890)
	Input.warp_mouse(Vector2(1590, 890))
	b._update_visibility(true)
	for tilted in [true, false]:
		cam.set_tilted(tilted)
		for zz in [0.9, 1.8]:
			cam.position = at + Vector2(60, -20)
			cam._set_zoom(zz)
			await _shot("t_%s_z%d" % ["tilted" if tilted else "topdown", roundi(zz * 10)])
			_check(zz, keep)
	quit()


## Every pair of drawn symbols, as the drawing nudges them: do they overlap on the screen?
func _check(z: float, keep: Array) -> void:
	var tilt: float = b._tilt()
	var shapes := {}
	for x in keep:
		var lift := 0.0
		if tilt < 0.999:
			lift = float(b._boxes(x, z)["bs"]) * 0.45 / tilt
		var sh: PackedVector2Array = b._symbol_shape(x, z, lift)
		var off: Vector2 = b.map_off.get(x.id, Vector2.ZERO)
		for i in sh.size():
			sh[i] += off
		shapes[x] = sh
	var worst := 0.0
	for i in keep.size():
		for j in range(i + 1, keep.size()):
			for p in Geometry2D.intersect_polygons(shapes[keep[i]], shapes[keep[j]]):
				var a := 0.0
				for k in p.size():
					a += p[k].x * p[(k + 1) % p.size()].y - p[(k + 1) % p.size()].x * p[k].y
				a = absf(a) * 0.5
				if a > 0.5:
					print("  OVERLAP %s and %s: %.1f m2" % [keep[i].name, keep[j].name, a])
				worst = maxf(worst, a)
	print("z %.1f tilt %.2f: worst overlap %.2f m2" % [z, tilt, worst])
