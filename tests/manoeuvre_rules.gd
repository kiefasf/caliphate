extends SceneTree
## The Manoeuvres framework (0.6, step 1; your specification of 16 Dec 2026, 6a), each situation set up straight away:
## 1. Formed in a Line: Backstep U and Wings forward open for foot, Feigned retreat for riders; no slot of another kind.
## 2. Still forming up into a new arrangement: the slots greyed, one line saying so; sent anyway, not carried out.
## 3. The one way out: a scripted manoeuvre ends on your order (move, Shield, HOLD/PUSH, Split...) or on falling back;
##    the men stay where they stand, a stance the script set goes back to none, one you set stays.

const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const Rules = preload("res://scripts/rules/rules.gd")
const Manoeuvres = preload("res://scripts/battle/manoeuvres.gd")
const OrderPopup = preload("res://scripts/battle/order_popup.gd")


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])


func _make() -> Array:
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
	b.advance(0.5)
	return [field, b]


func _free(s: Array) -> void:
	s[1].free()
	s[0].free()


func _first(b, side: int, type: String):
	for x in b.units:
		if x.side == side and x.type == type:
			return x
	return null


func _text(b, u, key: String) -> Array:
	var pop = OrderPopup.new()
	pop.battle = b
	pop.unit = u
	var o: Array = pop._order_text(key)
	pop.free()
	return o


func _run() -> void:
	# 1. formed in a Line
	var s: Array = await _make()
	var b = s[1]
	var foot = _first(b, 0, "infantry")
	var riders = _first(b, 0, "mobile")
	_check(Manoeuvres.shape_of(foot) == "line" and _text(b, foot, "backstep")[2] and _text(b, foot, "wings")[2], "formed in a Line: Backstep U and Wings forward open for foot")
	_check(riders != null and _text(b, riders, "feign")[2], "Feigned retreat open for riders in their line")
	_check(not "feign" in OrderPopup.TABS["infantry"][1][1] and not "backstep" in OrderPopup.TABS["mobile"][1][1], "each kind sees only its own: no Feigned retreat for foot, no Backstep U for riders")

	# 2. still forming up
	b.command({"kind": "arrange", "unit": foot.id, "ranks": 12})   # (deeper, narrower: room enough beside its neighbours)
	var t0: float = b.time
	while foot.reform_t >= 1.0 and b.time - t0 < 30.0:
		b.advance(0.2)
	var o: Array = _text(b, foot, "backstep")
	_check(foot.reform_t < 1.0 and Manoeuvres.shape_of(foot) == "" and not o[2] and "still forming up" in String(o[1]), "walking into a new arrangement: Backstep U greyed, \"%s\"" % o[1])
	b.command({"kind": "backstep", "unit": foot.id, "pos": foot.pos - foot.facing() * 20.0, "speed": 0.9})
	t0 = b.time
	while b.time - t0 < Rules.ORDER_DELAY + 8.0 and foot.reform_t < 1.0:
		b.advance(0.2)
	_check(foot.bend <= 0.0 and b.events.any(func(e): return "can't: needs them formed up" in String(e)), "sent anyway, it reaches them still forming up: not carried out, and the log says why")
	while foot.reform_t < 1.0 and b.time - t0 < 120.0:
		b.advance(0.5)
	_check(Manoeuvres.shape_of(foot) == "line" and _text(b, foot, "backstep")[2], "formed up again: open again")
	_free(s)

	# 3. the one way out
	s = await _make()
	b = s[1]
	foot = _first(b, 0, "infantry")
	foot.manoeuvre = "envelop"
	foot.stance = "push"
	foot.script_stance = true
	var p0: Vector2 = foot.pos
	b.command({"kind": "shield", "unit": foot.id, "on": true})
	b.advance(Rules.ORDER_DELAY + 6.0)
	_check(foot.manoeuvre == "" and foot.stance == "" and foot.pos.distance_to(p0) < 0.5 and b.events.any(func(e): return "break off the envelop: your order" in String(e)), "your Shield order ends it: the PUSH it set goes back to none, the men where they stood")
	foot.shield = false
	foot.manoeuvre = "envelop"
	b.command({"kind": "move", "unit": foot.id, "pos": foot.pos + foot.facing() * 10.0, "angle": foot.angle, "fast": false})
	b.advance(Rules.ORDER_DELAY + 6.0)
	_check(foot.manoeuvre == "", "a move ends it too")
	foot.manoeuvre = "envelop"
	foot.stance = "hold"
	foot.script_stance = false
	b.end_manoeuvre(foot, "test")
	_check(foot.manoeuvre == "" and foot.stance == "hold", "a HOLD you set yourself stays when it ends")
	foot.manoeuvre = "envelop"
	b._start_rout(foot, "test")
	_check(foot.manoeuvre == "" and b.events.any(func(e): return "break off the envelop: they fall back" in String(e)), "falling back ends it")
	_free(s)
	quit()
