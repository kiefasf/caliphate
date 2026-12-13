extends SceneTree
## Join (6.6c) in pictures, in a real battle: two of our infantry groups brought side by side; the
## pop-up's Join tab; the boxes lit to choose from; two chosen and finalized; the men closing into
## one grid; the one group formed; and from far out, the symbol whole. And a split into four seen
## from far out: no part looks bitten.
## Run: --path . --script res://tests/join_shots.gd -- <folder>

const FootJoin = preload("res://scripts/battle/foot_join.gd")
const FootSplit = preload("res://scripts/battle/foot_split.gd")

var b
var cam: Camera2D


func _initialize() -> void:
	_run.call_deferred()
	create_timer(400.0).timeout.connect(quit)


func _shot(out: String, name: String) -> void:
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))


func _look(at: Vector2, zoom: float) -> void:
	cam.position = at
	cam._set_zoom(zoom)


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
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
	b.ais.clear()
	b.paused = true
	var line: Array = []
	for x in b.units:
		if x.side == b.me and x.type == "infantry":
			line.append(x)
	var s: Vector2 = Vector2.from_angle(line[0].angle + PI / 2.0)
	line.sort_custom(func(p, q): return (p.pos - q.pos).dot(s) < 0.0)
	var a = line[2]
	var c = line[3]
	print("%s at %s, %s at %s, gap %.1f m" % [a.name, a.pos, c.name, c.pos, FootJoin.gap(a, c)])
	# a commander closes the gap first: the right-hand group steps up beside the other, 1 m apart
	var side: Vector2 = (c.pos - a.pos).normalized()
	var spot: Vector2 = a.pos + side * (a.width() * 0.5 + 1.0 + c.width() * 0.5)
	b.command({"kind": "move", "unit": c.id, "pos": spot, "angle": c.angle, "fast": false})
	b.paused = false
	var t0: float = b.time
	while (c.has_move or c.pos.distance_to(spot) > 0.5) and b.time < t0 + 900.0:
		b.advance(5.0)
	b.advance(5.0)
	b.paused = true
	print("closed up: gap %.1f m" % FootJoin.gap(a, c))
	_look((a.pos + c.pos) * 0.5, 1300.0 / 220.0)
	for i in 10:
		await process_frame
	var ct: Transform2D = b.get_viewport().get_canvas_transform()
	a.selected = true
	b.popup.open(a, ct * a.pos, b._screen_rect(a))
	b.popup._tab = 3
	b.popup._fill()
	b.popup._place()
	await _shot(out, "j0_popup_join_tab")
	b.popup.close()
	b.begin_join(a)
	await _shot(out, "j1_lit_boxes")
	b.order_mode["chosen"].append(c)
	b._join_changed()
	await _shot(out, "j2_chosen")
	b.finalize_join()
	await _shot(out, "j3_finalized")
	b.send_join()
	b.paused = false
	var t1: float = b.time
	while c.state != "gone" and b.time < t1 + 60.0:
		b.advance(0.5)
	b.advance(3.0)
	b.paused = true
	print("joined: %s %d men, %d files x %d ranks" % [a.name, a.count(), FootSplit.grid(a).x, FootSplit.grid(a).y])
	await _shot(out, "j4_closing_into_one_grid")
	b.paused = false
	b.advance(40.0)
	b.paused = true
	a.selected = false
	await _shot(out, "j5_one_group")
	_look(a.pos, 1300.0 / 2600.0)
	await _shot(out, "j6_far_out_whole")
	# a split into four, from far out
	var d = line[4]
	var g: Vector3i = FootSplit.grid(d)
	var q: int = g.x / 4
	b._apply_order(d, {"kind": "split", "unit": d.id, "parts": [[0, q, 0, g.y], [q, 2 * q, 0, g.y], [2 * q, 3 * q, 0, g.y], [3 * q, g.x, 0, g.y]], "grid": [g.x, g.y], "seq": 999999})
	b.paused = false
	b.advance(3.0)
	b.paused = true
	_look(d.pos, 1300.0 / 700.0)
	for x in b.units:
		if x.is_active() and x.side == b.me and x.type == "infantry":
			print("  %s: %.0f of %.0f men" % [x.name, x.men, x.max_men])
	await _shot(out, "j7_split_in_four_far_out")
	quit()
