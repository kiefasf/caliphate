extends SceneTree
## Probe: a line fighting an enemy line is told to Move back, out of the fight (your words, 17 Dec 2026: "you
## should be able to back off from an enemy using move. If they follow you, it's up to them"). Prints whether the
## order is taken, the way it is judged, and where the group's men go.
## Run: --headless --path . --script res://tests/backoff_probe.gd

var b = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 30:
		await process_frame
	for n in current_scene.get_children():
		if "units" in n:
			b = n
	b.messengers = false
	b.ais = []
	b.victory_rules = false
	b.running_rules = true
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
		x.men = 1200.0
		x.max_men = 1200.0
	e.pos = u.pos + Vector2(0, 90000)
	b.form_now(u, "line")
	b.advance(2.0)
	var f: Vector2 = u.facing()
	e.angle = u.angle + PI
	e.pos = u.pos + f * (u.depth() * 0.5 + e.depth() * 0.5 + 0.3)
	e.gen_pos = e.gen_station()
	b._update_visibility(true)
	var hold := OS.get_environment("ENEMY") != "follow"
	b.command({"kind": "attack", "unit": e.id, "target": u.id, "fast": false})
	if hold:
		b.command({"kind": "stance", "unit": e.id, "stance": "hold", "force": 1.0})
	b.paused = false
	var t := 0.0
	while not b.in_contact(u) and t < 200.0:
		b.advance(0.5)
		t += 0.5
	b.advance(10.0)
	var start: Vector2 = u.pos
	print("fighting: state %s engaged %d" % [u.state, u.engaged.size()])
	var back: Vector2 = u.pos - f * 80.0
	var blk = b.way_blocked_by(u, back, u.angle)
	print("way back judged blocked by: %s" % ("nobody" if blk == null else blk.name))
	b.command({"kind": "move", "unit": u.id, "pos": back, "angle": u.angle, "fast": false})
	print("after the order: has_move %s withdrawing %s" % [u.has_move, u.withdrawing])
	for k in 12:
		b.advance(5.0)
		var m: PackedFloat32Array = b.bodies.men_now(u)
		var far := 0
		for i in range(0, m.size(), 3):
			if (Vector2(m[i], m[i + 1]) - start).dot(f) < -40.0:
				far += 1
		print("%3d s: state %s, moved back %.1f m, men 40 m+ back %d of %d, engaged %d, gap to enemy %.1f" % [(k + 1) * 5, u.state, -(u.pos - start).dot(f), far, m.size() / 3, u.engaged.size(), (e.pos - u.pos).dot(f) - u.depth() * 0.5 - e.depth() * 0.5])
	quit()
