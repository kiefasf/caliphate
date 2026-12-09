extends SceneTree
## Only men in their places fight, and only they can be struck, for every group (your words:
## "The soldiers being touched are the only ones being affected must apply to every soldier on
## the battle"). Foot re-forming to a new depth, and an enemy against a front still forming.
## Run: --headless --path . --script res://tests/in_place_rules.gd

const Rules = preload("res://scripts/rules/rules.gd")


func _initialize() -> void:
	_run.call_deferred()
	create_timer(120.0).timeout.connect(quit)


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)


func _run() -> void:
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
	# 2. horse forming line with an enemy against its front: strikes on each side only where the
	# other's men stand
	var m = null
	var foe = null
	for x in b.units:
		if x.side == 0 and x.type == "mobile":
			m = x
		if x.side == 1 and x.type == "infantry":
			foe = x
	var right := Vector2.from_angle(m.angle + PI / 2.0)
	var p0: Vector2 = m.pos + right * (m.width() * 0.5 + 20.0)
	b.command({"kind": "route", "unit": m.id, "path": [p0, p0 + right * 400.0, p0 + right * 400.0 + m.facing() * 600.0]})
	var t0: float = b.time
	while b.time - t0 < Rules.ORDER_DELAY + 70.0:
		b._step()
	b._form_line(m)
	var meet := func() -> Array:
		foe.angle = m.angle + PI
		foe.pos = m.pos + m.facing() * (m.depth() * 0.5 + foe.depth() * 0.5 + 0.5)
		foe.w = foe.width()
		foe.d = foe.depth()
		# the men are bodies: give them a moment to step up to each other (fight only by touch)
		var t1: float = b.time
		while b.time - t1 < 3.0:
			b._step()
		var on_m := 0.0
		var on_foe := 0.0
		for t in m.touches:
			if t["foe"] == foe:
				on_m += t["foe_men"]   # (one entry per pair of edges touching: all of them)
		for t in foe.touches:
			if t["foe"] == m:
				on_foe += t["foe_men"]
		return [on_m, on_foe]
	var r: Array = meet.call()
	var share: float = b._in_place(m, "front")
	print("  just formed: %.0f%% of the riders' front in place; %.1f enemy men strike them, %.1f riders strike back" % [share * 100.0, r[0], r[1]])
	_check(share < 0.2 and r[0] < 30.0 and r[1] < 30.0, "a front still forming: few strike and few are struck")
	while b.time < m.form_end + 1.0:
		b._step()
	r = meet.call()
	print("  formed: %.1f enemy men strike them, %.1f riders strike back" % [r[0], r[1]])
	_check(r[0] > 100.0 and r[1] > 100.0, "formed: the whole meeting front fights")
	quit()
