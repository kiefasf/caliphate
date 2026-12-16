extends SceneTree

const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Rules = preload("res://scripts/rules/rules.gd")
## The red Move rectangle (4.5, "The red cursor", decided 10 Dec 2026): where the straight way there runs into or through
## an enemy you see, no move; a place ending against him is allowed, and so is a way out of one it already touches.
## Run: --headless --path . --script res://tests/redmove_rules.gd


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])


func _run() -> void:
	var field = BattlefieldScript.new()
	root.add_child(field)
	var b = BattleScript.new()
	b.field = field
	b.messengers = false
	root.add_child(b)
	await process_frame
	b.set_process(false)
	b.start(4242)
	b.ais = []
	var u = b.units[0]
	var e = null
	for x in b.units:
		if x.side == 1 and x.type == "infantry" and e == null:
			e = x
	for x in b.units:
		if x != u and x != e:
			x.state = "gone"
			x.pos = Vector2(-90000 - x.id * 500, -90000)
	var f: Vector2 = u.facing()
	var sd := Vector2(-f.y, f.x)
	e.angle = u.angle + PI
	e.pos = u.pos + f * 150.0
	e.spotted = true
	b.advance(0.2)
	e.spotted = true
	var behind: Vector2 = e.pos + f * (e.depth() * 0.5 + u.depth() * 0.5 + 40.0)
	var by = b.way_blocked_by(u, behind, u.angle)
	_check(by == e, "a place behind him, straight through: red (%s)" % (by.name if by != null else "free"))
	var on: Vector2 = e.pos
	_check(b.way_blocked_by(u, on, u.angle) == e, "a place on top of him: red")
	var against: Vector2 = e.pos - f * (e.depth() * 0.5 + u.depth() * 0.5 + 0.1)
	_check(b.way_blocked_by(u, against, u.angle) == null, "a place ending against his front: allowed (that is an attack)")
	var past: Vector2 = behind + sd * (e.width() * 0.5 + u.width() * 0.5 + 10.0)
	var side_start: Vector2 = u.pos
	u.pos = u.pos + sd * (e.width() * 0.5 + u.width() * 0.5 + 10.0)
	_check(b.way_blocked_by(u, past, u.angle) == null, "marching past his flank 10 m clear: allowed")
	u.pos = side_start + sd * (e.width() * 0.5 + u.width() * 0.5 - 6.0)
	_check(b.way_blocked_by(u, behind + sd * (e.width() * 0.5 + u.width() * 0.5 - 6.0), u.angle) == e, "past his flank but the line's end clips his corner by 6 m: red")
	u.pos = side_start
	e.spotted = false
	var hidden = b.way_blocked_by(u, behind, u.angle)
	e.spotted = true
	_check(hidden == null, "an enemy you can't see does not turn it red (it would give him away)")
	# a way out of an enemy it touches
	e.pos = u.pos + f * (u.depth() * 0.5 + e.depth() * 0.5 - 0.3)
	_check(b.way_blocked_by(u, u.pos - f * 40.0, u.angle) == null, "touching him, a way back out: allowed")
	# a right-click move behind him is refused with a line in the log
	e.pos = u.pos + f * 150.0
	var n0: int = b.events.size()
	var refused: bool = b._way_refused(u, behind, u.angle)
	_check(refused and b.events.size() == n0 + 1 and String(b.events[-1]).find("straight way runs into") >= 0, "a right-click move there is refused: %s" % String(b.events[-1]))
	# pressed into him (a fight): a way back out is free, a way deeper into him is not
	e.pos = u.pos + f * (u.depth() * 0.5 + e.depth() * 0.5 - 1.5)
	_check(b.way_blocked_by(u, u.pos - f * 40.0, u.angle) == null, "pressed into him, a way back out: allowed (backing off with Move, 17 Dec 2026)")
	_check(b.way_blocked_by(u, u.pos + f * 3.0, u.angle) == e, "pressed into him, a way deeper into him: red")
	# your own groups count too (17 Dec 2026): straight behind one of them is red, beside it is not
	e.pos = u.pos + f * 3000.0
	var fr = null
	for x in b.units:
		if x != u and x.side == u.side and x.type == "infantry":
			fr = x
			break
	fr.state = "idle"
	fr.angle = u.angle
	fr.pos = u.pos + f * 120.0
	var past_friend: Vector2 = fr.pos + f * (fr.depth() * 0.5 + u.depth() * 0.5 + 40.0)
	_check(b.way_blocked_by(u, past_friend, u.angle) == fr, "straight through your own group to behind it: red")
	_check(b.way_blocked_by(u, fr.pos - f * (fr.depth() * 0.5 + u.depth() * 0.5 + 0.2), u.angle) == null, "up to just behind your own group: allowed")
	_check(b.way_blocked_by(u, u.pos + sd * 6.0 + f * 5.0, u.angle) == null, "a few steps to the side and forward, only itself in the way: allowed")
	fr.pos = u.pos + sd * (u.width() * 0.5 + fr.width() * 0.5 + 2.0)
	_check(b.way_blocked_by(u, u.pos + sd * 10.0, u.angle) == fr, "sideways into your own group beside it: red")
	_check(b.way_blocked_by(u, u.pos + f * 60.0, u.angle) == null, "straight on, past your own group beside it: allowed")
	# a right-click or right-drag on the ground gives no order (17 Dec 2026); only on an enemy group: attack
	fr.state = "gone"
	e.pos = u.pos + f * 150.0
	u.selected = true
	b._right_start = u.pos + f * 60.0
	b._finish_order(u.pos + f * 60.0, false)
	_check(not u.has_move, "a right-click on the ground: no move")
	b._right_start = u.pos + f * 60.0
	b._finish_order(u.pos + f * 60.0 + sd * 200.0, false)
	_check(not u.has_move, "a right-drag on the ground: no move")
	# the Move rectangle locks on to the line left and right too (17 Dec 2026), as it does front and back
	b.order_mode = {"kind": "move", "unit": u}
	b.dbg_mouse = u.pos + sd * 80.0 + f * 2.0
	var g: Dictionary = b._move_ghost(u, true)
	_check(g["snapped"] and absf((g["pos"] - u.pos).dot(f)) < 0.01 and absf((g["pos"] - u.pos).dot(sd) - 80.0) < 0.01, "near the line to the side: locked on it, 80 m to the side")
	b.dbg_mouse = u.pos + f * 80.0 + sd * 2.0
	g = b._move_ghost(u, true)
	_check(g["snapped"] and absf((g["pos"] - u.pos).dot(sd)) < 0.01, "near the line ahead: locked on it")
	g = b._move_ghost(u, false)
	_check(g["snapped"] and absf((g["pos"] - u.pos).dot(sd)) < 0.01, "a manoeuvre's cursor: front and back only, as before")
	b.order_mode = {}
	b.dbg_mouse = Vector2.INF
	# its front locks level with another group's placement box (17 Dec 2026), with a line between them
	fr.state = "idle"
	fr.angle = u.angle
	fr.pos = u.pos + sd * (u.width() * 0.5 + fr.width() * 0.5 + 30.0)
	fr.has_move = true
	fr.move_target = fr.pos + f * 200.0
	b.order_mode = {"kind": "move", "unit": u}
	var fr_front: float = (fr.move_target - u.pos).dot(f) + fr.depth() * 0.5
	b.dbg_mouse = u.pos + f * (fr_front - u.depth() * 0.5 + 1.0) - sd * 40.0
	g = b._move_ghost(u, true)
	_check(g.has("mate") and absf((g["pos"] - u.pos).dot(f) + u.depth() * 0.5 - fr_front) < 0.01, "near the front of the other group's placement box: locked level with it")
	b.dbg_mouse = u.pos + f * (fr_front - u.depth() * 0.5 + 60.0) - sd * 40.0
	g = b._move_ghost(u, true)
	_check(not g.has("mate"), "far from it: free")
	fr.has_move = false
	fr.state = "gone"
	b.order_mode = {}
	b.dbg_mouse = Vector2.INF
	quit()
