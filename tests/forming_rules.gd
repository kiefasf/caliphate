extends SceneTree
## A column forming line at a route's end counts only the riders already in their places
## (Game Design 6.5; your words: "only the soldiers being touched by the enemy can be
## affected"). Run: --headless --path . --script res://tests/forming_rules.gd

const Rules = preload("res://scripts/rules/rules.gd")


func _initialize() -> void:
	_run.call_deferred()
	create_timer(120.0).timeout.connect(quit)


func _run() -> void:
	seed(4242)   # (the same field every run: the game scene picks one at random, 12 Dec 2026)
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 30:
		await process_frame
	var b = null
	for n in current_scene.get_children():
		if "units" in n:
			b = n
	b.messengers = false
	b.victory_rules = false
	b.ais.clear()
	b.paused = true
	var m = null
	for x in b.units:
		if x.side == 0 and x.type == "mobile":
			m = x
	var right := Vector2.from_angle(m.angle + PI / 2.0)
	var p0: Vector2 = m.pos + right * (m.width() * 0.5 + 20.0)
	b.command({"kind": "route", "unit": m.id, "path": [p0, p0 + right * 400.0, p0 + right * 400.0 + m.facing() * 600.0]})
	var t0: float = b.time
	while not m.col and b.time - t0 < 60.0:
		b._step()
	for i in int(60.0 / Rules.STEP):
		b._step()
	print("riding the route as a column: %s" % str(m.col))
	b._form_line(m)
	var start: float = b.time
	var files: int = Rules.files_of(m.count(), m.ranks)
	var full_front: float = b._men_on_edge(m, "front", m.width())
	var last := -1.0
	var rising := true
	var lines := []
	for s in [0.0, 2.0, 5.0, 10.0, 20.0, 40.0, 80.0]:
		while b.time - start < s:
			b._step()
		var f: float = b._men_on_edge(m, "front", m.width())
		var sd: float = b._men_on_edge(m, "side", m.depth())
		var r: float = b._men_on_edge(m, "rear", m.width())
		lines.append("  after %4.0f s: front %5.1f of %d, sides %4.1f of %d, rear %5.1f" % [s, f, files, sd, m.ranks, r])
		if f < last:
			rising = false
		last = f
	for l in lines:
		print(l)
	print("%s  just formed, few in place on the front (%.1f of %d)" % ["PASS" if full_front < files * 0.5 else "FAIL", full_front, files])
	print("%s  the front fills as they ride in, never emptying" % ["PASS" if rising else "FAIL"])
	print("%s  all in place at the end: the whole front fights (%.1f of %d), formed" % ["PASS" if absf(last - files) < 0.01 and m.form_at.is_empty() else "FAIL", last, files])
	quit()
