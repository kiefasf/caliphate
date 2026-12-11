extends "res://tests/law_measure.gd"
## Game Design 3.4e, guard 5 (forming): 1,200 foot re-forming 8 deep to 4, back to 8, then to 2.
## Measured every step: men touching a friend (body within 2 cm), the deepest overlap, and when
## every man is on his place. Run: --headless --path . --script res://tests/reform_measure.gd
func _run() -> void:
	var fb: Array = await _battle()
	var b = fb[1]
	var a = _unit(b, 0, "infantry", 1200, 8, AT, UP)
	for s in 50: b._step()
	for to in [4, 8, 2]:
		b.command({"kind": "arrange", "unit": a.id, "ranks": to})
		var t0: float = b.time
		while a.ranks != to and b.time - t0 < 30.0: b._step()
		var most := 0
		var sum := 0
		var cnt := 0
		var deep := 0.0
		var done_at := -1.0
		t0 = b.time
		while b.time - t0 < (320.0 if to == 2 else 150.0):
			b._step()
			var r: PackedFloat32Array = b.bodies.crowd.report(a.id)
			if done_at < 0.0 and a.reform_t >= 1.0 and int(r[3]) == 0: done_at = b.time - t0
			var tt: Array = _touch(b, a, 0)
			most = maxi(most, tt[0]); sum += tt[0]; deep = maxf(deep, tt[1]); cnt += 1
		var r2: PackedFloat32Array = b.bodies.crowd.report(a.id)
		print("to %d ranks: all on places after %s (off at the end %d); touching a friend %.1f men on average, most %d; deepest %.3f m" % [to, ("%.1f s" % done_at) if done_at >= 0.0 else "NEVER", int(r2[3]), float(sum) / cnt, most, deep])
	_done(fb)
	quit(0)
