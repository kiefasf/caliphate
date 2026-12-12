extends SceneTree
## Only men in their places fight, and only they can be struck, for every group (your words:
## "The soldiers being touched are the only ones being affected must apply to every soldier on
## the battle"). Foot re-forming to a new depth, and riders charging along a route straight in as a column.
## Run: --headless --path . --script res://tests/in_place_rules.gd

const Rules = preload("res://scripts/rules/rules.gd")


func _initialize() -> void:
	_run.call_deferred()
	create_timer(300.0).timeout.connect(quit)


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)


func _run() -> void:
	seed(4242)   # (the same field every run: the game scene picks one at random; found 12 Dec 2026, the riders met different ground each run)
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
	# 1. foot re-forming from 4 deep to 8 deep: the front keeps its middle men, the outer files
	# walk in behind; the new rear rank is there only once they have walked there
	var inf = null
	for x in b.units:
		if x.side == 0 and x.type == "infantry":
			inf = x
	b._arrange(inf, inf.ranks * 2)
	var shares := []
	for s in [0.0, 0.3, 0.6, 1.0]:
		while inf.reform_t < s:
			b._step()
		shares.append([inf.reform_t, b._in_place(inf, "front"), b._in_place(inf, "rear"), b._in_place(inf, "side")])
	for x in shares:
		print("  re-forming %3.0f%% of the way: front %3.0f%% in place, rear %3.0f%%, sides %3.0f%%" % [x[0] * 100.0, x[1] * 100.0, x[2] * 100.0, x[3] * 100.0])
	_check(shares[0][2] < 0.1, "foot re-forming deeper: the new rear rank is not there yet")
	_check(shares[3][1] == 1.0 and shares[3][2] == 1.0 and shares[3][3] == 1.0, "re-formed: all in place")
	# 2. riders charge along a route at an enemy standing at its end: straight in as a column, no
	# forming line (your words, 12 Dec 2026: "Why can't they just bloody attack an enemy rather than
	# arranging themselves into ranks? Throw the damn rule away"; your choice: "Straight in as a column")
	var m = null
	var foe = null
	for x in b.units:
		if x.side == 0 and x.type == "mobile":
			m = x
		if x.side == 1 and x.type == "infantry":
			foe = x
	var right := Vector2.from_angle(m.angle + PI / 2.0)
	var p0: Vector2 = m.pos + right * (m.width() * 0.5 + 20.0)
	var end: Vector2 = p0 + right * 400.0 + m.facing() * 250.0
	foe.state = "idle"
	foe.angle = m.angle + PI
	foe.pos = end + m.facing() * (100.0 + foe.depth() * 0.5)
	foe.w = foe.width()
	foe.d = foe.depth()
	b.command({"kind": "route", "unit": m.id, "path": [p0, p0 + right * 400.0, end]})
	var t0: float = b.time
	var went_in := false
	while b.time - t0 < Rules.ORDER_DELAY + 300.0 and not (m in foe.engaged and m.attack_target == null and not m.col):
		b._step()
		if not m.col and b.time - t0 > 5.0 and m.attack_target == foe:
			went_in = true
	var files: int = mini(10, m.count())
	_check(went_in and m.ranks == ceili(float(m.count()) / files), "at the end of the route they go straight at him as a column, %d abreast and %d deep (charging: %s)" % [files, m.ranks, went_in])
	var t1: float = b.time
	while b.time - t1 < 20.0:
		b._step()
	var on_m := 0.0
	var on_foe := 0.0
	for t in m.touches:
		if t["foe"] == foe:
			on_m += t["foe_men"]
	for t in foe.touches:
		if t["foe"] == m:
			on_foe += t["foe_men"]
	var bm: PackedFloat32Array = b.bodies.crowd.bodies(m.id)
	var out := 0
	var reach: float = 0.5 * Vector2(m.width(), m.depth()).length() + 10.0
	for i in range(0, bm.size(), 3):
		if Vector2(bm[i], bm[i + 1]).distance_to(m.pos) > reach:
			out += 1
	print("  in the fight: %.0f enemy men strike the riders, %.0f riders strike back; %d riders outside their block" % [on_m, on_foe, out])
	_check(m in foe.engaged and on_foe >= 3.0 and on_m >= 3.0 and out == 0, "the head of the column fights him (its front rank is %d riders), the rest close behind it in their ranks" % files)
	quit()
