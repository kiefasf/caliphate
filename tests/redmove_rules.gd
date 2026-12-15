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
	quit()
