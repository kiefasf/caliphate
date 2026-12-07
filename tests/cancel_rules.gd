extends SceneTree
## Cancel and switch (Game Design 6.7):
## 1. A move cancelled: they stop where they are.
## 2. A re-forming cancelled: back to the depth they had.
## 3. A backstep U cancelled: the line straightens.
## 4. A switch: a new order replaces the old at once; Cancel then undoes the new one.
## 5. A cancel sent right after an order still on its way: the order never takes effect.
## 6. Nothing to cancel: said so.
## Run: --headless --path . --script res://tests/cancel_rules.gd

const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Rules = preload("res://scripts/rules/rules.gd")


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])


## Our first infantry and their first, only; theirs far off unless told.
func _make(ours: float, theirs: float) -> Array:
	var field = BattlefieldScript.new()
	root.add_child(field)
	var b = BattleScript.new()
	b.field = field
	b.messengers = false
	b.victory_rules = false
	root.add_child(b)
	await process_frame
	b.set_process(false)
	b.start(4242)
	var a = b.units[0]
	var e = null
	for x in b.units:
		if x.side == 1 and x.type == "infantry":
			e = x
			break
	for u in b.units:
		if u != a and u != e:
			u.state = "gone"
			u.pos = Vector2(-90000 - u.id * 500, -90000)
	b.ais.clear()
	a.men = ours
	e.men = theirs
	a.max_men = ours
	e.max_men = theirs
	e.angle = a.angle + PI
	e.pos = a.pos + a.facing() * 600.0
	b.advance(0.2)
	return [field, b, a, e]


## Puts e face to face against a's centre front.
func _meet(b, a, e) -> void:
	e.angle = a.angle + PI
	e.pos = a.pos + a.facing() * (a.depth() * 0.5 + e.depth() * 0.5 + 0.3)
	b.advance(0.3)


func _free(s: Array) -> void:
	s[1].free()
	s[0].free()


func _run() -> void:
	# 1. a move cancelled
	var s: Array = await _make(1200.0, 900.0)
	var b = s[1]
	var a = s[2]
	var e = s[3]
	b.command({"kind": "move", "unit": a.id, "pos": a.pos + Vector2.from_angle(a.angle + PI / 2.0) * 100.0, "angle": a.angle, "fast": false})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 10.0)
	_check(a.has_move and b.cancellable(a) == "move", "marching: Cancel offers \"%s\"" % b.cancellable(a))
	b.command({"kind": "cancel", "unit": a.id})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 2.0)
	var p: Vector2 = a.pos
	b.advance(10.0)
	_check(not a.has_move and a.pos.distance_to(p) < 0.3 and b.cancellable(a) == "", "cancelled: they stop where they are (%.2f m in 10 s), nothing left to cancel" % a.pos.distance_to(p))
	_check("cancel the move" in b.events[-1], "the news: %s" % b.events[-1])

	# 2. a re-forming cancelled
	var r0: int = a.ranks
	b.command({"kind": "arrange", "unit": a.id, "ranks": 4})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 1.0)
	_check(a.ranks == 4 and a.reform_t < 1.0 and b.cancellable(a) == "arrange", "re-forming 4 deep: Cancel offers it")
	b.command({"kind": "cancel", "unit": a.id})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 90.0)
	_check(a.ranks == r0 and a.reform_t >= 1.0, "cancelled: back to %d deep (re-formed %.0f%%)" % [a.ranks, a.reform_t * 100.0])

	# 3. a backstep U cancelled
	b.command({"kind": "backstep", "unit": a.id, "pos": a.pos - a.facing() * 30.0})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 8.0)
	_check(a.feign and b.cancellable(a) == "backstep", "stepping back: Cancel offers the backstep U")
	b.command({"kind": "cancel", "unit": a.id})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 0.1)
	_check(not a.feign and a.turn == 0.0, "cancelled: they stop and face the enemy")
	b.advance(120.0)
	_check(a.bend == 0.0 and a.ranks == r0, "the line straightened, %d deep as before" % a.ranks)
	_free(s)

	# 4. a switch
	s = await _make(1200.0, 900.0)
	b = s[1]
	a = s[2]
	e = s[3]
	var side := Vector2.from_angle(a.angle + PI / 2.0)
	b.command({"kind": "move", "unit": a.id, "pos": a.pos + side * 100.0, "angle": a.angle, "fast": false})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 5.0)
	b.command({"kind": "move", "unit": a.id, "pos": a.pos - side * 100.0, "angle": a.angle, "fast": false})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 0.1)
	var tgt: Vector2 = a.move_target
	_check(tgt.distance_to(a.pos - side * 100.0) < 110.0 and (tgt - a.pos).dot(side) < 0.0, "switched straight to the new move: now marching the other way")
	b.command({"kind": "cancel", "unit": a.id})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 2.0)
	_check(not a.has_move, "Cancel undoes the new order")
	_free(s)

	# 5. cancelled before it arrived
	s = await _make(1200.0, 900.0)
	b = s[1]
	a = s[2]
	var p0: Vector2 = a.pos
	b.command({"kind": "move", "unit": a.id, "pos": a.pos + Vector2.from_angle(a.angle + PI / 2.0) * 100.0, "angle": a.angle, "fast": false})
	_check(b.cancellable(a) == "move", "an order still on its way can be cancelled")
	b.command({"kind": "cancel", "unit": a.id})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 20.0)
	_check(a.pos.distance_to(p0) < 1.5 and not a.has_move, "the cancel followed it: they barely started (%.2f m)" % a.pos.distance_to(p0))

	# 6. nothing to cancel
	b.command({"kind": "cancel", "unit": a.id})
	b.advance((Rules.ORDER_DELAY + _said(b)) + 0.1)
	_check("no order to cancel" in b.events[-1], "nothing to cancel: %s" % b.events[-1])
	_free(s)
	quit()


## The time the last order took to be shouted (it reaches the ranks only once it is said).
static func _said(b) -> float:
	return b.speak_secs(b.speech.back()["text"]) if not b.speech.is_empty() else 0.0
