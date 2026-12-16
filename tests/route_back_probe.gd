extends SceneTree
## Probe: the filmed route charge (tests/film.gd p_route) without the camera. My line holds the enemy; my riders,
## 110 m behind my line, ride a route out past his flank, round in a U and into his back. Prints, every few
## seconds, what the riders are doing and where their men are: along his back, at our own line's back, elsewhere.
## Run: --headless --path . --script res://tests/route_back_probe.gd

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
	b.messengers = true
	b.ais = []
	b.victory_rules = false
	b.running_rules = true
	var u = null
	var e = null
	var r = null
	for x in b.units:
		if x.side == b.me and x.type == "infantry" and u == null:
			u = x
		elif x.side != b.me and x.type == "infantry" and e == null:
			e = x
		elif x.side == b.me and x.type in ["cavalry", "mobile"] and r == null:
			r = x
	for x in b.units:
		if x != u and x != e and x != r:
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
	var s: Vector2 = f.rotated(PI / 2)
	r.state = "idle"
	r.men = 1500.0
	r.max_men = 1500.0
	e.angle = u.angle + PI
	e.pos = u.pos + f * (u.depth() * 0.5 + e.depth() * 0.5 + 0.3)
	r.angle = u.angle
	r.pos = u.pos - f * 110.0
	r.gen_pos = r.gen_station()
	e.gen_pos = e.gen_station()
	b._update_visibility(true)
	b.command({"kind": "attack", "unit": e.id, "target": u.id, "fast": false})
	b.command({"kind": "stance", "unit": e.id, "stance": "hold", "force": 1.0})
	b.paused = false
	var t := 0.0
	while not b.in_contact(u) and t < 200.0:
		b.advance(0.5)
		t += 0.5
	print("contact after %.1f s" % t)
	b.command({"kind": "stance", "unit": u.id, "stance": "hold", "force": 1.0})
	var flank: float = e.width() * 0.5 + 35.0
	var path := [r.pos + s * (r.width() * 0.5 + 3.0), u.pos + s * flank - f * 60.0, e.pos + s * flank, e.pos + s * flank + f * 50.0,
		e.pos + s * (flank - 20.0) + f * 75.0, e.pos + s * (e.width() * 0.2) + f * 62.0, e.pos + f * (e.depth() * 0.5 + 6.0)]
	b.command({"kind": "route", "unit": r.id, "path": path})
	var t2 := 0.0
	var worst_ours := 0
	while t2 < 300.0 and e.state != "routing" and e.state != "gone":
		b.advance(0.5)
		t2 += 0.5
		if t2 >= 89.5 and t2 <= 91.5:
			_zone(r, e, t2)
		var line := _say(r, e, u)
		var k: int = int(line.split("at our back ")[1].split(" ")[0])
		worst_ours = maxi(worst_ours, k)
		if fmod(t2, 5.0) < 0.01 or (t2 > 85.0 and t2 < 95.0):
			print("%5.1f %s" % [t2, line])
	print("end %.1f: enemy %s bar %d%%, most riders ever behind our line %d" % [t2, e.state, roundi(e.bar * 100.0), worst_ours])
	quit()


func _zone(r, e, t: float) -> void:
	var m: PackedFloat32Array = b.bodies.men_now(r)
	var ef: Vector2 = e.facing()
	var es := Vector2(-ef.y, ef.x)
	var s := ""
	var n := 0
	for i in range(0, m.size(), 3):
		var p := Vector2(m[i], m[i + 1])
		var x: float = (p - e.pos).dot(es)
		var y: float = (p - e.pos).dot(ef)
		if y > 14.0 and y < 40.0 and absf(x) < 80.0:
			n += 1
			if n <= 6:
				s += " %d:(%.0f,%.0f)" % [i / 3, x, y]
	print("zone t %.1f behind our line %d%s" % [t, n, s])

## What the riders are doing, and where their men stand: on his back band (within 12 m behind his back
## rank, inside his width), at our own line's back (within 12 m behind it), anywhere else.
func _say(r, e, u) -> String:
	var tf := []
	for t in r.touches:
		tf.append("%s/%s m%s f%s" % [t["foe"].name, t["edge"], str(t.get("my_men", "?")), str(t.get("foe_men", "?"))])
	var m: PackedFloat32Array = b.bodies.men_now(r)
	var on_back := 0
	var at_ours := 0
	var past_flank := 0
	var ef: Vector2 = e.facing()
	var es := Vector2(-ef.y, ef.x)
	for i in range(0, m.size(), 3):
		var p := Vector2(m[i], m[i + 1])
		var lx: float = (p - e.pos).dot(es)
		var ly: float = (p - e.pos).dot(ef)
		if absf(lx) <= e.width() * 0.5 + 1.0 and ly < -e.depth() * 0.5 and ly > -e.depth() * 0.5 - 12.0:
			on_back += 1
		var uf: Vector2 = u.facing()
		var us := Vector2(-uf.y, uf.x)
		var ux: float = (p - u.pos).dot(us)
		var uy: float = (p - u.pos).dot(uf)
		if absf(ux) <= u.width() * 0.5 + 1.0 and uy < -u.depth() * 0.5 and uy > -u.depth() * 0.5 - 12.0:
			at_ours += 1
		if absf(lx) > e.width() * 0.5 + 2.0 and absf(ly) < 40.0:
			past_flank += 1
	return ("trail " + str(r.trail_ride) + " ") + "col %s deep %s state %s files %d ranks %d | touches %s | men %d on his back %d at our back %d by his ends %d | bar %d%% enemy men " + str(roundi(e.men)) + " | block %.1f ours %.1f angle %.2f eface %s" % [
		str(r.col), str(r.deep_col), r.state, r.wide, r.ranks, str(tf), m.size() / 3, on_back, at_ours, past_flank, roundi(e.bar * 100.0), (r.pos - e.pos).dot(ef), (u.pos - e.pos).dot(ef), r.angle, str(ef)]
