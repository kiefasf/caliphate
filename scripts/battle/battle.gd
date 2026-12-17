extends Node2D
## The battle: units, orders, messengers, movement, combat, and drawing.
##
## Time is real: 1 game second = 1 real second at speed x1. Distances are metres.
## Sizes, paces, turning and the combat numbers all come from the shared rules (rules.gd).
## The battle runs in fixed steps of Rules.STEP game seconds: a faster speed only runs more
## steps per real second, so the same battle comes out the same at any speed.
## Everything a commander does is an order (a plain dictionary naming units by id), so the
## player, the AI, and later a second player over the network all command the same way.

const Rules = preload("res://scripts/rules/rules.gd")
const Unit = preload("res://scripts/battle/unit.gd")
const UnitTypes = preload("res://scripts/battle/unit_types.gd")
const EnemyAI = preload("res://scripts/battle/enemy_ai.gd")
const Parchment = preload("res://scripts/ui/parchment.gd")
const DangerBar = preload("res://scripts/ui/danger_bar.gd")
const ArrowsBar = preload("res://scripts/ui/arrows_bar.gd")
const Ride = preload("res://scripts/battle/ride.gd")
const FootSplit = preload("res://scripts/battle/foot_split.gd")
const FootJoin = preload("res://scripts/battle/foot_join.gd")
const Shell = preload("res://scripts/battle/shell.gd")
const Manoeuvres = preload("res://scripts/battle/manoeuvres.gd")
const Shapes = preload("res://scripts/battle/shapes.gd")
const Bodies = preload("res://scripts/battle/bodies.gd")
const Speech = preload("res://scripts/battle/speech.gd")
const BattleAudio = preload("res://scripts/battle/battle_audio.gd")
var audio = null   # the sounds of the battle (battle_audio.gd): they only listen; none in the tests

## How near or far behind its group you may set a general (5): within shouting distance he
## gives orders himself; much beyond 300 m he can no longer see what his men are doing (estimate).
const GEN_BACK_MIN := 30.0
const GEN_BACK_MAX := 300.0

const MIN_CONTACT := 1.0   # metres of two edges facing each other before men can reach each other
## Two groups' ground this close: they have met, and their men close until their bodies touch
## (3.4a, 8.1). Only touching men fight; this only says who is meeting whom.
const CONTACT_REACH := 2.0
## Met, standing still, and nobody striking for this long: their men can't reach each other (side
## by side, or only a few men touching side to side), so they are not in a fight and may move.
## An enemy this close to an edge closes that way out (8.6).
const WAY_REACH := 8.0
const SPEEDS := [1.0, 4.0, 10.0, 30.0]

var side_colors := [Color("2f7d3a"), Color("b0245a")]

var field
var ai             # the AI commanding the enemy (side 1)
var ais: Array = []   # every AI in this battle; each acts inside the battle's own steps
var victory_rules := true   # tests can turn the army-breaking check off
var running_rules := true   # tests can stop groups breaking on their bars (to watch a manoeuvre)
var film := false   # filming the trailer (tests/trailer): no order arrows or routes drawn on the field
var rng := RandomNumberGenerator.new()
var units: Array = []
var couriers: Array = []       # {pos, unit, order, side}
## What is being said (Game Design 5.1): {"text", "unit", "courier" (or null: the general), "at" (battle time), "life" (s)}.
## Shown as speech bubbles or subtitles (battle_hud.gd); only your own side.
var speech: Array = []
var events_for := [[], []]     # the battle log as each side reads it (each sees only its own news)
var events: Array:             # the log of the side you command
	get:
		return events_for[me]
var me := 0          # the side you command (two players: the host 0, the friend 1; Game Design 14a)
var remote := false  # the friend's copy: it works nothing out, it draws what the host sends
var seat := 0        # which player you are on your side (two or more on a side: each commands their own wing)
var stand_in := [{}, {}]   # per side: a player who has left -> the teammate now commanding their groups
var lead_names := [[], []]   # per side, per player: their name (shown on a teammate's groups)
var net = null       # the connection (scripts/net.gd) in a two-player battle, else null
var time := 0.0
var speed := 4.0
var paused := true
var messengers := true
var winner := -1
var hovered = null
var camp_front := [Vector2.ZERO, Vector2.ZERO]   # each side's camp: a point on its front edge
var camp_back := [Vector2.DOWN, Vector2.UP]      # and the way back into it
var bodies = null   # every man's body (bodies.gd, the native Crowd module)
var _body_time := 0.0   # (the friend's copy: how far its men have walked)
var pairs := {}   # "id_id" -> {a, b, t, pause}: two groups touching, with their fighting-burst clock

var _seq := 0
var _carry := 0.0   # game time owed but not yet stepped (less than one step)
var _left_down := false
var _box_start := Vector2.ZERO
var _right_down := false
var _right_start := Vector2.ZERO


# ================================================================ setup

func start(seed_value: int) -> void:
	rng.seed = seed_value
	_volley_rng.seed = seed_value   # (the arrows' picture its own dice: the battle stays the same, 7.5)
	flights = []
	field.generate(seed_value)
	units.clear()
	couriers.clear()
	events_for = [[], []]
	time = 0.0
	_carry = 0.0
	_seq = 0
	winner = -1
	paused = true
	hovered = null
	if audio != null:
		audio.queue_free()
		audio = null
	if DisplayServer.get_name() != "headless":
		audio = BattleAudio.new()
		add_child(audio)
		audio.setup(self)
	pairs.clear()
	bodies = Bodies.new(self)
	# both armies drawn up on the same centre line, each group straight across from its
	# opposite number
	var cx := 4000.0 + rng.randf_range(-400, 400)
	_deploy(0, 3500.0, -PI / 2.0, cx)
	_deploy(1, 1500.0, PI / 2.0, cx)
	# the ground where each group stands has been trodden: no scrub or stones under the men
	field.clear_zones.clear()
	for u in units:
		var r := Rect2(u.pos, Vector2.ZERO)
		for q in Rules.poly_of(u.type, u.count(), u.shape(), u.pos, u.angle + PI / 2.0):
			r = r.expand(q)
		r = r.grow(2.5)
		field.clear_zones.append(r)
	# each camp's front edge (as the camp is laid out, battle_main.gd): one bowshot behind the
	# army's rearmost group; running men go no further back than this
	for side in 2:
		var mid := Vector2.ZERO
		var facing := Vector2.ZERO
		var n := 0
		for u in units:
			if u.side == side:
				mid += u.pos
				facing += u.facing()
				n += 1
		mid /= maxf(n, 1)
		var back := -facing.normalized()
		var rear := 0.0
		for u in units:
			if u.side == side:
				rear = maxf(rear, (u.pos - mid).dot(back) + u.depth() / 2.0)
		camp_front[side] = mid + back * (rear + Rules.BOWSHOT)
		camp_back[side] = back
	_update_visibility(true)
	battle_seed = seed_value
	deployed = [_roster(0), _roster(1)]
	_end_t = 0.0
	ai = EnemyAI.new()
	ai.battle = self
	ais = [ai]
	_add_event("The armies are deployed. The battle is paused: plan, then press Space.")


## Draws up one army (Game Design, section 2). Both armies are the same, so only manoeuvres
## decide: six infantry groups of 1,200 side by side in one line, 15 m apart; one group of 800
## archers just behind the centre; the mobile unit (1 rider for every 8 foot = 1,000) behind
## the centre, as Khalid kept his mobile guard. Every group has its own general riding behind
## it (Game Design, section 5); there is no army commander on the field.
func _deploy(side: int, y: float, facing: float, cx: float) -> void:
	const GAP := 15.0           # between groups in the line
	const ARCHERS_BACK := 35.0  # archers' front this far behind the infantry's rear
	const MOBILE_BACK := 180.0  # the mobile unit's centre this far behind the line's centre
	const INFANTRY_GROUPS := 6
	const MEN_PER_RIDER := 8
	var forward := Vector2.from_angle(facing)
	var right := forward.rotated(PI / 2.0)   # along the line, to the army's right

	var make := func(type: String, unit_name: String, men: int) -> Object:
		var u := Unit.new()
		u.setup(units.size(), side, type, unit_name, UnitTypes.TYPES, float(men) / float(UnitTypes.TYPES[type]["men"]))
		u.angle = facing
		units.append(u)
		return u

	# the infantry line, centred on cx, numbered from the army's left
	var foot_men := 0
	var line: Array = []
	for i in INFANTRY_GROUPS:
		line.append(make.call("infantry", "Infantry %d" % (i + 1), UnitTypes.TYPES["infantry"]["men"]))
		foot_men += int(UnitTypes.TYPES["infantry"]["men"])
	var total := 0.0
	for u in line:
		total += u.width()
	total += GAP * (line.size() - 1)
	var along := -total / 2.0
	var centre := Vector2(cx, y)
	for u in line:
		u.pos = centre + right * (along + u.width() / 2.0)
		along += u.width() + GAP
	var foot_depth: float = line[0].depth()

	# the archers behind the centre
	var a = make.call("archers", "Archers 1", UnitTypes.TYPES["archers"]["men"])
	foot_men += int(UnitTypes.TYPES["archers"]["men"])
	a.pos = centre - forward * (foot_depth / 2.0 + ARCHERS_BACK + a.depth() / 2.0)

	# the mobile unit behind the centre
	var m = make.call("mobile", "Mobile Unit", foot_men / MEN_PER_RIDER)
	m.pos = centre - forward * MOBILE_BACK

	# each group's general in his place behind it; each group's block measured now, as every step does
	# (found 17 Dec 2026: left at 0 until the first step, the paused opening showed every rider outside
	# his block, so the mobile unit was drawn as loose rider marks instead of its drums)
	for u in units:
		if u.side == side:
			u.w = u.width()
			u.d = u.depth()
			u.gen_pos = u.gen_station()


# ================================================================ orders and messengers

## Gives an order. An order is plain data, naming formations by id, so it can come from the
## player, the AI or (later) the other player over the network:
##   {"kind": "move", "unit": id, "pos": Vector2, "angle": float, "fast": bool}
##   {"kind": "attack", "unit": id, "target": id, "fast": bool}
##   {"kind": "halt", "unit": id}
## You give orders to each group's general (Game Design, section 5). Unless messengers are
## off, he sends one of his 3 messengers, who rides until within Rules.SHOUT_DIST of the
## group, shouts the order and rides back; if all 3 are out, the order waits with him until
## one is back. Then it passes along the ranks (Rules.ORDER_DELAY) before the men act on it.
func command(order: Dictionary) -> void:
	if remote:
		# (the friend's screen: the general's words show here; the host's battle carries it out)
		var ru = unit_by_id(int(order.get("unit", -1)))
		if ru != null and ru.takes_orders() and order.get("kind", "") != "general":
			var near: bool = not messengers or _dist_to_block(ru.gen_pos, ru) <= Rules.SHOUT_DIST
			_say(ru, Speech.general_says(ru, order, self, near))
		net.send_order(order)
		return
	var u = unit_by_id(int(order.get("unit", -1)))
	if u == null or not u.takes_orders():
		return
	_seq += 1
	order["seq"] = _seq
	if order["kind"] == "general":
		# you speak to the general himself (5): where he rides needs no messenger
		u.gen_back = clampf(float(order.get("back", Rules.GENERAL_BACK)), GEN_BACK_MIN, GEN_BACK_MAX)
		return
	if not messengers or _dist_to_block(u.gen_pos, u) <= Rules.SHOUT_DIST:
		var words := Speech.general_says(u, order, self, true)
		_say(u, words)
		_receive(u, order, speak_secs(words))   # near enough to shout it himself
	elif u.msg_free > 0:
		_send_messenger(u, order)
	else:
		u.msg_queue.append(order)


## The general tells a messenger the order; the messenger rides off only when he has heard it all
## and the words have all but faded (your words: "He has to get all his words out, speech bubble
## must pretty much fade before the messenger leaves").
func _send_messenger(u, order: Dictionary) -> void:
	u.msg_free -= 1
	var words := Speech.general_says(u, order, self, false)
	couriers.append({"pos": u.gen_pos, "unit": u, "order": order, "side": u.side, "back": false, "wait": said_secs(words), "face": (u.pos - u.gen_pos).angle()})
	_say(u, words)


## Words take time to say (Game Design 5.1): an order called out loud, slowly enough to be made
## out at a distance, at WORDS_PER_SEC. A line stays up while it is said and SAY_HOLD after, then
## fades over SAY_FADE (all battle time: paused, it stays). "Said" is when it has all but faded.
const WORDS_PER_SEC := 2.0   # 120 words a minute: an order shouted over a field (estimate)
const SAY_HOLD := 1.5
const SAY_FADE := 0.8

static func speak_secs(text: String) -> float:
	return text.split(" ", false).size() / WORDS_PER_SEC

static func say_life(text: String) -> float:
	return speak_secs(text) + SAY_HOLD + SAY_FADE

static func said_secs(text: String) -> float:
	return say_life(text) - SAY_FADE * 0.2   # faded to a fifth: it can no longer be read


## Choosing the bubble letters (a setting): the general of your group nearest the middle of the
## screen says a line, so you see them at once.
func preview_speech() -> void:
	var mid: Vector2 = get_viewport().get_canvas_transform().affine_inverse() * (get_viewport().get_visible_rect().size * 0.5)
	var best = null
	for u in units:
		if u.side == me and u.is_active() and (best == null or u.gen_pos.distance_to(mid) < best.gen_pos.distance_to(mid)):
			best = u
	if best != null:
		_say(best, "This is how my orders will look.")


## Words said (5.1): your own side's only; a new line from the same mouth replaces the old.
func _say(u, text: String, courier = null) -> void:
	if u.side != me:
		return
	for s in speech.duplicate():
		if s["unit"] == u and s["courier"] == courier:
			speech.erase(s)
	speech.append({"text": text, "unit": u, "courier": courier, "at": time, "life": say_life(text)})
	if speech.size() > 12:
		speech.pop_front()


## The order has reached the formation: it is acted on after the reaction delay.
## `words`: how long the order still takes to say; the ranks pass it on once it is all said.
func _receive(u, order: Dictionary, words: float = 0.0) -> void:
	u.pending.append([words + Rules.ORDER_DELAY, order])


## The one way out of a scripted manoeuvre (0.6; your words: "Route normal completion, manual player override, and forced
## breaks (Fall Back, Flee, Section 3 split) through the exact same end_maneuver() cleanup so no group ever gets stuck
## waiting on a dead step"). The men stay where they stand, facing as they face, their shield bars as they are; a stance
## the manoeuvre set goes back to none ("unless the player explicitly set them").
func end_manoeuvre(u, why: String) -> void:
	if u.manoeuvre == "":
		return
	var was: String = u.manoeuvre
	u.manoeuvre = ""
	if u.script_stance:
		u.stance = ""
		u.script_stance = false
	_add_event_for(u.side, "%s break off the %s: %s." % [u.name, was, why])


func unit_by_id(id: int):
	return units[id] if id >= 0 and id < units.size() else null


func _apply_order(u, o: Dictionary) -> void:
	if not u.takes_orders() or int(o["seq"]) < u.order_seq:
		return
	if u.reforming() and o["kind"] != "general":
		_end_reform(u, "%s stop re-forming for a new order.")
	u.order_seq = o["seq"]
	if audio != null:
		audio.order_heard(u, o["kind"])
	if Manoeuvres.SLOTS.has(o["kind"]) and Manoeuvres.why_locked(u, o["kind"]) != "":
		# (0.6 framework: a manoeuvre reaching a group not formed in the shape it needs is not carried out)
		_add_event_for(u.side, "%s can't: %s." % [u.name, Manoeuvres.why_locked(u, o["kind"]).to_lower()])
		return
	if o["kind"] in ["move", "attack", "halt", "arrange", "shape", "route", "split", "join", "join_foot", "shield", "stance"]:
		end_manoeuvre(u, "your order")   # (your words: "a manual move, Split, Join, Shield, or HOLD/PUSH order")
	if o["kind"] == "split" and o.has("parts"):
		_split_foot(u, o)   # (foot split by hand, 6.6b: nothing else about the group changes: a fight goes on)
		return
	if o["kind"] == "cancel":
		_cancel(u)
		return
	if o["kind"] in ["move", "attack", "halt", "arrange", "shape", "backstep", "wings", "shield", "both", "route", "split", "join"]:
		u.fought_at = -1.0e9   # an order takes them out of the press: only a new fight draws them in again (3.4b)
		u.halted = o["kind"] == "halt"   # Halt: they stand in their ranks, and still fight those who touch them (a group following a U too: found 12 Dec 2026, it walked on into the U)
	if u.loose and o["kind"] in ["move", "attack", "halt", "arrange", "shape", "backstep", "wings", "shield", "both", "route", "split", "join"]:
		# back into formation (3.4b): the ranks form again where the men stand, then the order
		u.loose = false
		u.regroup = true
		if o["kind"] == "halt":
			_add_event_for(u.side, "%s halt and form their ranks again where they stand." % u.name)
	if o["kind"] == "attack" and u.type == "archers":
		# archers don't close with the enemy: they shoot (6.2, 9.1)
		_add_event_for(u.side, "%s are archers: their orders are move, fire on an area and stop firing." % u.name)
		return
	if u.col and o["kind"] == "halt":
		# Halt stops a column as it stands, in whatever shape (your words, 12 Dec 2026: "Just stop them
		# moving... Whatever position they are in, let them stay in that position. Unless you use the
		# arrangement tab or the move tab, let them stay that way.")
		_stop_column(u)
		return
	if u.col and o["kind"] == "move" and u.engaged.is_empty():
		# moved, a column rides there head first, still a column (12 Dec 2026)
		u.route = [o["pos"]]
		u.col_stopped = false
		u.fast = o["fast"]
		u.has_move = false
		u.attack_target = null
		u.last_order = "route"
		_add_event_for(u.side, "%s ride on as a column." % u.name)
		return
	if u.col and o["kind"] in ["move", "attack", "arrange", "shape", "route", "split", "join"]:
		# another order ends the ride: they form line facing the way they rode (6.5); sent at an enemy,
		# they go straight in as a column (12 Dec 2026)
		_form_line(u, o["kind"] == "attack")
	if o["kind"] in ["move", "attack", "arrange", "shape", "halt", "route", "split", "feign", "backstep", "wings"]:
		u.join_with = null
	if o["kind"] in ["move", "attack", "arrange", "shape", "both", "feign", "backstep", "wings", "route", "split", "join", "join_foot"]:
		# your order overrides the facing lock (your words: "Delivered orders (`Move`, `Turn`, `Split`, `Join`,
		# `Arrangement`, including any order to rearrange frontage) override the facing lock"); out of every fight, the
		# next to attack it is the first again
		u.face_lock = -1
		u.lock_fresh = false
		u.face_q = 0   # (its men face its front again)
	if o["kind"] in ["move", "arrange", "shape", "halt", "route", "split", "join", "feign", "backstep", "wings"]:
		u.deep_col = false   # (another order than attack: no more spreading along the enemy's line)
		u.trail_ride = false
	if u.shield and o["kind"] in ["move", "attack", "feign", "backstep", "wings"]:
		# a group in shield wall can't move: it must leave the shield wall first (4.3)
		_add_event_for(u.side, "%s are in shield wall: they must leave it before they can move." % u.name)
		return
	if o["kind"] in ["move", "attack", "arrange", "shape", "shield", "halt"] and (u.feign or u.bend > 0.0):
		# another order switches from the U (6.7): the run stops; for any but Halt the ends
		# step back level with the centre as the new order begins
		u.feign = false
		u.withdrawing = false
		u.straighten = o["kind"] != "halt"
		u.turn = 0.0   # (turned about in a feigned retreat: they face the enemy again for the new order)
	if o["kind"] in CANCELLABLE:
		# remember the formation it has now, to go back to if this order is cancelled (6.7);
		# a switch to another order starts from where the group stands then
		u.last_order = o["kind"]
		u.before = {"ranks": u.ranks, "shield": u.shield, "both": u.both}
	match o["kind"]:
		"join_foot":
			_join_foot(u, o)   # (foot join, 6.6c)
		"arrange":
			if u.formation != "line" or not u.form_start.is_empty():
				_shape_order(u, "line", int(o["ranks"]))   # (a depth for a group in another shape: a Line that deep, walked into as any shape, 0.6)
			else:
				_arrange(u, int(o["ranks"]))
		"shape":
			_shape_order(u, String(o["formation"]))
		"shield":
			u.shield = bool(o["on"])
			if u.shield:
				u.face_q = 0   # (a shield wall faces its front: your words, "Never auto-turns on attack")
				u.has_move = false
				u.attack_target = null
				u.fast = false
		"shell":
			# a new shield selection (7.4): its legs from the nearer edges, the enemy it faces or -1 (outward), its colour
			var legs: Array = Shell.valid(o.get("legs", []))
			var why: String = Shell.why_not(u)
			var tg = unit_by_id(int(o.get("target", -1))) if int(o.get("target", -1)) >= 0 else null
			if legs.is_empty():
				pass
			elif why != "":
				_add_event_for(u.side, "%s can't turn their shields so: %s." % [u.name, why])
			elif u.sels.size() >= Shell.MAX:
				_add_event_for(u.side, "%s already keep %d shield selections: delete one first." % [u.name, Shell.MAX])
			elif tg != null and (tg.side == u.side or tg.state == "gone" or tg.fleeing):
				_add_event_for(u.side, "%s can't face that group: it is gone or fleeing." % u.name)
			elif not _core_with(u, legs):
				_add_event_for(u.side, "%s can't turn their shields so: no men would be left out of the selections." % u.name)
			else:
				var c: int = int(o.get("colour", -1))
				for s in u.sels:
					if int(s["colour"]) == c:
						c = -1   # (taken since: the lowest free instead)
				if c < 0 or c >= Shell.COLOURS.size():
					c = Shell.free_colour(u)
				var mode: String = String(o.get("mode", "focus" if tg != null else "out"))
				if not mode in ["out", "focus", "closest"] or (mode == "focus" and tg == null):
					mode = "out"
				var s := {"id": u.sel_next, "legs": legs, "target": tg.id if tg != null else -1, "on": true, "colour": c, "mode": mode, "aim": [], "cur": -1}
				u.sels.append(s)
				u.sel_next += 1
				_track(u, s)
		"shell_mode":
			# Outward, Focus Selected Enemy or Lock to Closest Enemy, on a kept selection (your words: "Switching between
			# `Focus Selected Enemy` and `Lock to Closest Enemy` works directly on an existing horizontal bar via
			# general/messenger delivery without deleting (`×`) or re-dragging the slice")
			var s: Dictionary = Shell.sel_of(u, int(o.get("sel", -1)))
			var mode: String = String(o.get("mode", "out"))
			var tg = unit_by_id(int(o.get("target", -1))) if int(o.get("target", -1)) >= 0 else null
			if s.is_empty() or not mode in ["out", "focus", "closest"]:
				pass
			elif mode == "focus" and (tg == null or tg.side == u.side or tg.state == "gone" or tg.fleeing):
				_add_event_for(u.side, "%s can't face that group: it is gone or fleeing." % u.name)
			else:
				s["mode"] = mode
				if mode == "focus":
					s["target"] = tg.id
				s["cur"] = -1
				if s["on"]:
					_track(u, s)
		"shell_on":
			# one selection ON or OFF (your words: "Deactivating keeps the selection saved")
			var s: Dictionary = Shell.sel_of(u, int(o.get("sel", -1)))
			if not s.is_empty():
				if not bool(o.get("on", false)):
					s["on"] = false
				elif not s["on"]:
					var why: String = _sel_why(u, s)
					if why != "":
						_add_event_for(u.side, "%s can't raise that shield selection: %s." % [u.name, why])
					else:
						s["on"] = true
		"shell_del":
			# deleted for good (your words: "clicking `×` deletes that specific bar")
			var s: Dictionary = Shell.sel_of(u, int(o.get("sel", -1)))
			if not s.is_empty():
				u.sels.erase(s)
				pinned.erase(_pin_key(u, int(s["id"])))
		"shell_all":
			# Activate All / Deactivate All, for this group (one order, one messenger, to each group chosen)
			var want: bool = bool(o.get("on", false))
			var refused := ""
			for s in u.sels:
				if not want:
					s["on"] = false
				elif not s["on"]:
					var why: String = _sel_why(u, s)
					if why == "":
						s["on"] = true
					elif refused == "":
						refused = why
			if refused != "":
				_add_event_for(u.side, "%s can't raise every shield selection: %s." % [u.name, refused])
		"both":
			u.both = bool(o["on"])
		"stance":
			# HOLD, PUSH or neither, and PUSH's Force (7.3): only while an enemy touches them; in shield wall they can't push
			var want: String = o["stance"]
			if not in_contact(u):
				_add_event_for(u.side, "%s are no longer touching the enemy: the order is dropped." % u.name)
			elif want == "push" and u.shield:
				_add_event_for(u.side, "%s are in shield wall: they can't push." % u.name)
			else:
				if want != u.stance:
					u.cleared.clear()
					u.push_owed = 0.0
				u.stance = want
				u.force = clampf(float(o.get("force", 1.0)), 0.0, 1.0) if want == "push" else 1.0
		"wings":
			# the Roman way (Ilipa): the centre holds, the ends march forward file by file to
			# the place clicked, a U open toward the enemy (6.4c). Foot only.
			if u.is_cav():
				_add_event_for(u.side, "%s are riders: they have no ranks to make a U with." % u.name)
				return
			if u.type == "archers":
				_add_event_for(u.side, "%s are archers: their orders are move, fire on an area and stop firing." % u.name)
				return
			var ahead: float = (o["pos"] - u.pos).dot(u.facing())
			if ahead < 1.0:
				_add_event_for(u.side, "%s: the ends can only go forward; click in front of them." % u.name)
				return
			var wl: Vector3 = Rules.manoeuvre_speeds(u.type, "wings")
			u.feign = true
			u.feign_kind = "wings"
			u.feign_speed = clampf(float(o.get("speed", wl.z)), wl.x, wl.y)
			u.feign_there = false
			u.straighten = false
			u.feign_from = u.pos
			u.feign_to = u.pos
			u.bend_from = u.bend
			u.bend_add = ahead
			u.has_move = false
			u.attack_target = null
			_add_event_for(u.side, "%s: the centre holds; the ends march forward, file by file, %d m." % [u.name, roundi(ahead)])
		"feign", "backstep":
			# the U on foot, walked back facing the enemy (6.4a); the feigned retreat, riders
			# only (6.4): only back, to the place clicked, at the speed of the manoeuvre's slider
			# (never faster than the men can go that way)
			if o["kind"] == "feign" and not u.is_cav():
				_add_event_for(u.side, "%s are on foot: only riders make a feigned retreat. Foot step back into a U facing the enemy (Backstep U)." % u.name)
				return
			if o["kind"] == "backstep" and u.type == "archers":
				_add_event_for(u.side, "%s are archers: their orders are move, fire on an area and stop firing." % u.name)
				return
			if o["kind"] == "backstep" and u.is_cav():
				_add_event_for(u.side, "%s are riders: they have no ranks to make a U with." % u.name)
				return
			var to: Vector2 = o["pos"]
			var back: float = -(to - u.pos).dot(u.facing())
			var what: String = "a feigned retreat" if o["kind"] == "feign" else "a backstep U"
			if back < 1.0:
				_add_event_for(u.side, "%s can only go back: the place for %s must be behind them." % [u.name, what])
				return
			for e in u.engaged:
				if e.state != "routing" and _in_way(u, e, to):
					_add_event_for(u.side, "%s: an enemy stands in the way back; %s can't go through him." % [u.name, what])
					return
			var lim: Vector3 = Rules.manoeuvre_speeds(u.type, o["kind"])
			var spd: float = clampf(float(o.get("speed", lim.z)), lim.x, lim.y)
			if o["kind"] == "feign":
				var cut = feign_cut_off_by(u, to, spd)
				if cut != null:
					_add_event_for(u.side, "%s: no open ground for a feigned retreat there: %s could get into their way first." % [u.name, cut.name])
					return
			u.feign = true
			u.feign_kind = o["kind"]
			u.feign_speed = spd
			u.feign_there = false
			u.straighten = false
			u.feign_from = u.pos
			u.feign_to = to
			u.bend_from = u.bend
			u.bend_add = back * Rules.FEIGN_ENDS if o["kind"] == "backstep" else 0.0   # (riders make no U)
			u.has_move = false
			u.attack_target = null
			u.fast = false
			u.withdrawing = not u.engaged.is_empty()
			if o["kind"] == "feign":
				_add_event_for(u.side, "%s wheel about and gallop back as if beaten." % u.name)
			else:
				_add_event_for(u.side, "%s step back into a U, still facing the enemy." % u.name)
			# whoever was fighting them goes after riders feigning flight (10), and follows a backstep U
			# into it as a whole block (6.4a, your drawing 12 Dec 2026: his grid whole inside the U; before,
			# his men spilled in loose, which the grid forbids, 3.4f)
			if o["kind"] in ["feign", "backstep"]:
				for e in u.engaged:
					if e.is_active():
						_chase(e, u)
		"feign_end":
			# riders feigning flight: they pull up where they are and turn to face him again
			if u.feign and u.feign_kind == "feign" and u.turn > 0.0:
				u.feign_to = u.pos
				u.feign_there = true
				return
			# cancelled (6.4, 6.7): the ends step back level with the centre, back to the line
			u.feign = false
			u.straighten = u.bend > 0.0
			u.withdrawing = false
			u.turn = 0.0
		"move":
			# Already fighting: only a move back out of the fight is a withdrawal. A move on
			# towards the enemy (an order that was sent before they met) is already done: they
			# are in contact, so they stay and fight.
			# (3.4c rule 1: only into an enemy in the way; past one touching its side it carries on)
			for e in u.engaged:
				if e.state != "routing" and _in_way(u, e, o["pos"]):
					_add_event_for(u.side, "%s can't go that way: %s stands in it." % [u.name, _who(e, u.side)])
					return
			u.attack_target = null
			u.has_move = true
			u.move_target = o["pos"]
			u.fast = o["fast"]
			u.withdrawing = u.state == "fighting"   # (pulling out of a fight it is in; a group only brushed by an enemy at its side carries on, 3.4c rule 1)
			if not u.fire_box.is_empty():
				u.fire_box = {}   # (moving, archers can't keep up a rain of arrows on the ground: 9.2)
		"fire_box":
			# rain arrows on that ground, on whoever stands in it, till told otherwise (9.2)
			if float(u.stats["range"]) <= 0.0:
				return
			if u.ammo_lock:
				_add_event_for(u.side, "%s have no arrows to shoot yet (%s till they can)." % [u.name, Rules.mm_ss(ammo_wait(u))])
				return
			var fb := {"pos": o["pos"], "angle": float(o["angle"]), "w": float(o["w"]), "d": float(o["d"])}
			if box_reach(u, fb) > Rules.ARROW_FAR + 0.5:
				_add_event_for(u.side, "%s can't reach that ground from where they stand: more than 300 m." % u.name)
				return
			u.fire_box = fb
			_add_event_for(u.side, "%s rain arrows on the ground you marked." % u.name)
		"stop_fire":
			u.fire_box = {}
			_add_event_for(u.side, "%s hold their arrows." % u.name)
		"attack":
			var t = unit_by_id(int(o["target"]))
			if t != null and t.state != "gone":
				u.attack_target = t
				u.has_move = false
				u.fast = o["fast"]
				u.withdrawing = false
				_face_target(u, t)
		"route":
			_start_route(u, Array(o["path"]))
		"split":
			_split(u, int(o["men"]))
		"join":
			var t = unit_by_id(int(o.get("with", -1)))
			if t == null or t == u or not t.is_active() or t.side != u.side or t.type != u.type:
				_add_event_for(u.side, "%s have no part to join." % u.name)
			else:
				u.join_with = t
				u.has_move = false
				u.attack_target = null
				u.chasing = false
				_add_event_for(u.side, "%s ride to join %s." % [u.name, t.name])
		"halt":
			if u.chasing:
				_add_event_for(u.side, "%s halt: they stop the chase." % u.name)
			u.has_move = false
			u.attack_target = null
			u.chasing = false
			u.fast = false


## A group's men have walked out of their ranks into open ground (3.4b): it is loose till an order.
func went_loose(u) -> void:
	_add_event_for(u.side, "%s press into the open ground before them, out of their ranks (Halt forms them again)." % u.name)


## A new width and depth (4.1): the group's men stay the same, so the ranks set the files.
## The men walk to their new places (drawn in men_view.gd); the time is the longest walk any
## of them has, at the walk. Refused if the new shape would run into another group (3.3).
func _arrange(u, ranks: int) -> void:
	ranks = clampi(ranks, 1, u.count())
	if ranks == u.ranks:
		return
	var others: Array = []
	var was := {}
	for o in units:
		if o != u and o.state != "gone" and o.state != "routing":
			others.append(o)
			was[o.id] = _depth(u, o)
	var old: int = u.ranks
	var old_wide: int = u.wide
	u.ranks = ranks
	u.wide = 0
	u.w = u.width()
	u.d = u.depth()
	if not _clear(u, others, was):
		u.ranks = old
		u.wide = old_wide
		u.w = u.width()
		u.d = u.depth()
		_add_event_for(u.side, "%s have no room to stand %d deep: another group is in the way." % [u.name, ranks])
		return
	_grid_new(u)   # (new ranks, another grid: your words, "clear the saved horizontal bar list and pinned highlights")
	var so := Rules.size_of(u.type, u.count(), old)
	var sn := Rules.size_of(u.type, u.count(), ranks)
	var far := Vector2(absf(sn.x - so.x) * 0.5, absf(sn.y - so.y)).length()
	u.reform_from = old if u.reform_t >= 1.0 else u.reform_from
	u.reform_t = 0.0
	u.reform_len = maxf(far / Rules.walk_speed(u.type), 3.0)
	_reform_dists(u)


## u stands in shape f where it is, its men on their new places at once (0.6, step 2: for the tests; an order walks them
## there, _shape_order).
func form_now(u, f: String) -> void:
	_set_shape(u, f)
	_grid_new(u)
	bodies.crowd.reset(u.id)


## u's shape becomes f (0.6): a Column set twice as deep as wide; a Line `ranks` deep (or as deep as the Line its shape was
## bent from); the rest built for the men it has (the U, L-Bend and Echelon bent from its Line as deep as it stands now).
func _set_shape(u, f: String, ranks := -1) -> void:
	var line_ranks: int = ranks if ranks > 0 else (u.ranks if u.formation == "line" else u.shape_ranks)
	u.formation = f
	u.both = false
	u.shape_n = u.count() if Shapes.listed(f) else 0
	u.shape_left = PackedInt32Array(range(u.count())) if Shapes.listed(f) else PackedInt32Array()
	u.shape_ver += 1
	match f:
		"line":
			u.wide = 0
			u.ranks = clampi(line_ranks, 1, maxi(u.count(), 1))
		"column":
			u.wide = Shapes.column_files(u.type, u.count())
			u.ranks = Rules.ranks_of(u.count(), u.shape())
		_:
			u.ranks = Rules.ranks_of(u.count(), u.shape())
	u.shape_ranks = line_ranks if f != "line" else u.ranks
	u.w = u.width()
	u.d = u.depth()


## Apply to Whole Group (0.6 step 3, your words: "Scales the chosen formation shape to the entire group's live headcount
## and marches soldiers into their new place[i] positions using your existing non-crossing spatial pairing"): each man
## is paired with a new place the short way (Shapes.pair), and the places slide from under the men to the new shape
## together, as the Line's do re-forming to a new depth (4.1), so they walk there side by side at the walk. Shield
## selections are cleared. Refused if the new shape would run into another group (3.3).
func _shape_order(u, f: String, ranks := -1) -> void:
	if not Shapes.NAMES.has(f) or f == "free" or u.is_cav() or u.type == "archers":
		return   # (the riders' and archers' presets are step 5)
	var n: int = u.count()
	if n == 0 or bodies == null:
		return
	if f == u.formation and u.form_start.is_empty() and (f != "line" or ranks <= 0 or ranks == u.ranks):
		return
	var at: PackedFloat32Array = bodies.men_now(u)
	if at.size() != n * 3:
		return
	var was := {"formation": u.formation, "wide": u.wide, "ranks": u.ranks, "shape_ranks": u.shape_ranks, "free": u.free}
	var others: Array = []
	var gap := {}
	for o in units:
		if o != u and o.state != "gone" and o.state != "routing":
			others.append(o)
			gap[o.id] = _depth(u, o)
	_set_shape(u, f, ranks)
	if not _clear(u, others, gap):
		_set_shape_back(u, was)
		_add_event_for(u.side, "%s have no room to form a %s: another group is in the way." % [u.name, String(Shapes.NAMES[f])])
		return
	u.form_was = was
	_grid_new(u)   # (a new shape, another grid; the shield selections cleared)
	var frame: float = -(u.angle + PI * 0.5)
	var men := PackedVector2Array()
	men.resize(n)
	for i in n:
		men[i] = (Vector2(at[i * 3], at[i * 3 + 1]) - u.pos).rotated(frame)
	u.form_start = PackedVector2Array()   # (the new places themselves, to pair the men with)
	u.reform_from = 0
	var to: PackedFloat32Array = bodies.local_places(u, n, false)
	var places := PackedVector2Array()
	places.resize(n)
	for i in n:
		places[i] = Vector2(to[i * 3], to[i * 3 + 1])
	var map := Shapes.pair(men, places)
	var order := PackedFloat32Array()
	order.resize(n)
	var start := PackedVector2Array()
	start.resize(n)
	var far := 0.0
	for i in n:
		order[i] = map[i]
		start[i] = men[map[i]]
		far = maxf(far, start[i].distance_to(places[i]))
	bodies.permute(u.id, order)
	u.form_start = start
	u.reform_from = maxi(u.ranks, 1)   # (re-forming: the walk, Manoeuvres greyed till they are there)
	u.reform_t = 0.0
	u.reform_len = maxf(far / Rules.walk_speed(u.type), 3.0)
	u.reform_d = {}
	u.last_order = ""   # (no Cancel for it: not asked for)
	u.before = {}
	_add_event_for(u.side, "%s form a %s." % [u.name, String(Shapes.NAMES[f])])


func _set_shape_back(u, was: Dictionary) -> void:
	u.free = was["free"]
	_set_shape(u, String(was["formation"]), int(was["ranks"]))
	u.wide = int(was["wide"])
	u.shape_ranks = int(was["shape_ranks"])
	u.w = u.width()
	u.d = u.depth()


## An enemy man touches one of u's men, or one of u's an enemy (the men, not the ground the group will stand on: on the way
## into a new shape its ground is the new shape's already, and found 16 Dec 2026 an enemy 13 m off met a Square's ground and
## stopped the men forming it before any man touched).
func _men_touch(u) -> bool:
	if bodies == null:
		return false
	var h: Dictionary = bodies.hits_of(u)
	for id in h:
		if float(h[id][3]) > 0.0 or float(h[id][0]) + float(h[id][1]) + float(h[id][2]) > 0.0:
			return true
	for x in u.engaged:
		if float(bodies.hits_of(x).get(u.id, [0.0, 0.0, 0.0, 0.0])[3]) > 0.0:
			return true
	return false


## Still walking into a shape ordered (0.6 step 3).
func shape_walking(u) -> bool:
	return not u.form_start.is_empty() and u.reform_t < 1.0


## An enemy touches a group on its way into a new shape (0.6 step 3, your words: "immediately freeze the pattern transition
## where everyone currently stands, redraw right/rear ties on their current positions, and transition straight into live
## melee/Danger Bar checks. Soldiers never keep walking sideways across enemy blades to reach unfinished place[i] slots"):
## each man's place is where he stands, facing as his new place faces; the ties are drawn from those places.
func _freeze_shape(u) -> void:
	var n: int = u.count()
	var at: PackedFloat32Array = bodies.men_now(u)
	var going := String(Shapes.NAMES.get(u.formation, u.formation))
	if at.size() == n * 3:
		var to: PackedFloat32Array = bodies.local_places(u, n, false)
		var frame: float = -(u.angle + PI * 0.5)
		var pos := PackedVector2Array()
		var face := PackedFloat32Array()
		pos.resize(n)
		face.resize(n)
		for i in n:
			pos[i] = (Vector2(at[i * 3], at[i * 3 + 1]) - u.pos).rotated(frame)
			face[i] = to[i * 3 + 2]
		u.free = Shapes.free_full(pos, face)
		u.shape_ranks = u.shape_ranks if u.formation != "line" else u.ranks
		u.formation = "free"
		u.shape_n = n
		u.shape_left = PackedInt32Array(range(n))
		u.shape_ver += 1
		u.w = u.width()
		u.d = u.depth()
	u.form_start = PackedVector2Array()
	u.form_was = {}
	u.reform_t = 1.0
	u.reform_from = 0
	_seam_clear(u)
	_add_event_about(u, "%s are attacked while forming a " + going + " and stand to where they are.")


## Falling back or fleeing on the way into a new shape cancels it (0.6 step 3, your words: "immediately cancels the
## formation walk and triggers retreat"): the group is in the shape it had before the order again.
func _give_up_shape(u) -> void:
	if u.form_was.is_empty():
		u.form_start = PackedVector2Array()
		return
	var going := String(Shapes.NAMES.get(u.formation, u.formation))
	_set_shape_back(u, u.form_was)
	u.form_start = PackedVector2Array()
	u.form_was = {}
	u.reform_t = 1.0
	u.reform_from = 0
	_add_event_about(u, "%s give up forming a " + going + ".")


## The men re-forming get on towards their new places.
func _update_reform(dt: float) -> void:
	for u in units:
		if shape_walking(u) and _men_touch(u):
			_freeze_shape(u)
		if u.reform_t < 1.0:
			u.reform_t = minf(u.reform_t + dt / maxf(u.reform_len, 0.1), 1.0)
			if u.reform_t >= 1.0:
				u.reform_from = 0
				u.form_start = PackedVector2Array()
				u.form_was = {}


## Do u's men fight on this edge? Only men facing the enemy fight (8.2): those on the front,
## and, when it faces both ways, those on the rear too (4.4).
func _faces(u, edge: String) -> bool:
	if u.turn > 0.5:   # turned about in a feigned retreat: their backs are to the front
		return edge == "rear"
	return edge == "front" or (edge == "rear" and u.both)


## The edge as it counts for u's losses and running: facing both ways, its rear is "turned" (4.4).
## The rate at which one enemy man on that edge (as _edge_for gives it) puts u's men out, a
## minute (8.1): archers fall at the side rate even to a blow on their front (9.1).
## Pressed (3.4d, 11 Dec 2026): a man pressed half way to stopping is half way to struck from
## behind, so the rate moves toward the rear's by how pressed the struck men on that edge are
## (u.vuln, from the crowd: each man by the pressure on him). `pressed` false: the plain rate.
## `forecast`: the danger bar's rates instead (Rules.BAR_RATE, 13 Dec 2026); `rider`: for a forecast
## with no enemy group to ask, whether the blows would be a horseman's.
func _kill(u, edge: String, pressed := true, foe = null, forecast := false, rider := false, front_ff := 1.0) -> float:
	var by_rider: bool = foe.is_cav() if foe != null else rider
	var tab: Dictionary = Rules.BAR_RATE if forecast else Rules.KILL
	var k: float = tab[edge]
	if edge == "front":
		k *= front_ff   # (front to front: the rows and the stances, front_factor)
	if (foe != null or forecast) and edge in ["side", "rear", "turned"]:
		# who strikes (13 Dec 2026, your table): a horseman or a foot soldier; and on a side, which
		# side: the right (the weapon side, no shield) or the left (behind the shield)
		var who := "rider" if by_rider else "foot"
		if edge == "side":
			if foe == null:   # (a forecast with no side known: the mean of the two)
				k = (Rules.BAR_SIDE_RIGHT[who] + Rules.BAR_SIDE_LEFT[who]) * 0.5
			else:
				var right: bool = (foe.pos - u.pos).dot(Vector2.from_angle(fight_angle(u) + PI / 2.0)) > 0.0
				if forecast:
					k = Rules.BAR_SIDE_RIGHT[who] if right else Rules.BAR_SIDE_LEFT[who]
				else:
					k = Rules.KILL_SIDE_RIGHT[who] if right else Rules.KILL_SIDE_LEFT[who]
		else:
			k = (Rules.BAR_REAR if forecast else Rules.KILL_REAR)[who] * (0.8 if edge == "turned" else 1.0)
	if edge == "front" and u.type == "archers":
		# no shield, no spear: head-on they fall as men struck on the right side (13 Dec 2026)
		k = (Rules.BAR_SIDE_RIGHT if forecast else Rules.KILL_SIDE_RIGHT)["rider" if by_rider else "foot"]
	if pressed:
		var v: float = u.vuln[{"front": 0, "side": 1}.get(edge, 2)]
		if v > 0.0:
			k += (maxf(tab["rear"], k) - k) * v
	return k


## Row depth (13 Dec 2026, the next update, Part 1): a group's rows as a decimal, its men over its files, so
## it drains smoothly as men fall.
func eff_rows(u) -> float:
	var files: int = maxi(fight_files(u), 1)
	var m: Dictionary = shield_men(u)
	if m.is_empty():
		return u.men / float(files)
	# (your words: "excludes any outer rows/columns turned sideways or backward by Dynamic Shielding")
	var c: Vector3i = Shell.counts(u, m)
	return maxf(u.men - c.y, 0.0) / float(maxi(files - c.z, 1))


## u's rows against foe (0.6 step 4, your words: "Because custom shapes don't have a single uniform column count, compute
## Effective Rows dynamically per contacted front segment (Active Frontal Men in Contact ÷ Contacted Front Width in
## Columns)"): for a shape, the men in the files foe touches over those files, each file its front man and the men behind
## him; untouched, its men over its front men. A Line or Column: its rows as always (eff_rows), the same everywhere along it.
func rows_vs(u, foe) -> float:
	if not Shapes.listed(u.formation) or bodies == null:
		return eff_rows(u)
	var f: Array = shape_files_vs(u, foe)
	if f.is_empty():
		return eff_rows(u)
	var heads: PackedInt32Array = f[0]
	if heads.is_empty():
		var sh: Dictionary = u.shape_now()
		var fronts := 0
		for x in sh["fm"]:
			fronts += int(x)
		return u.men / float(maxi(fronts, 1))
	return float(f[1]) / float(heads.size())


var _files_at := -1.0
var _files_seen := {}


## The files of u's shape that foe touches: [their front men, the men in them]; [] if it can't be told. Once a step.
func shape_files_vs(u, foe) -> Array:
	if _files_at != time:
		_files_at = time
		_files_seen.clear()
	var key := Vector2i(u.id, foe.id)
	if _files_seen.has(key):
		return _files_seen[key]
	var out: Array = []
	var sh: Dictionary = u.shape_now()
	var n: int = u.count()
	var tf: PackedFloat32Array = bodies.crowd.touching(u.id)
	var bh: PackedInt32Array = sh.get("bh", PackedInt32Array())
	var fm: PackedByteArray = sh.get("fm", PackedByteArray())
	if tf.size() == n and bh.size() == n and fm.size() == n:
		var ahead := PackedInt32Array()
		ahead.resize(n)
		ahead.fill(-1)
		for i in n:
			if bh[i] >= 0 and bh[i] < n:
				ahead[bh[i]] = i
		var heads := {}
		for i in n:
			if int(tf[i]) != foe.id:
				continue
			var h := i
			var k := 0
			while fm[h] == 0 and ahead[h] >= 0 and k < n:
				h = ahead[h]
				k += 1
			heads[h] = true
		var men := 0
		for h in heads:
			var j: int = h
			var k := 0
			while j >= 0 and j < n and k < n:
				men += 1
				j = bh[j]
				k += 1
		out = [PackedInt32Array(heads.keys()), men]
	_files_seen[key] = out
	return out


## Its men across the front they face: its files, or turned a quarter (the lock) its rows.
func fight_files(u) -> int:
	var f: int = Rules.files_of(u.count(), u.shape())
	if absi(u.face_q) == 1:
		return ceili(float(u.count()) / maxi(f, 1))
	return f


## The stances (Part 2): what HOLD and PUSH do to the front blows a group gives (out) and takes (in).
func stance_out(u) -> float:
	if u.stance == "hold":
		return Rules.HOLD_OUT
	if u.stance == "push":
		return 1.0 + Rules.PUSH_OUT * u.force
	return 1.0


func stance_in(u) -> float:
	if u.stance == "hold":
		return Rules.HOLD_IN
	if u.stance == "push":
		return 1.0 + Rules.PUSH_IN * u.force
	return 1.0


## The front kill rate's multiplier on u for blows from foe in touch t (Part 1): only front to front, the
## striker's rows over u's, times the striker's stance out and u's stance in; any other touch 1.
func front_factor(u, foe, t: Dictionary) -> float:
	if t["edge"] != "front" or t["foe_edge"] != "front" or _edge_for(u, "front") != "front":
		return 1.0
	# men of a shield selection (7.4, Part 4): struck on their front while the edge of the block toward him is not the
	# block's own front, they are men turned to him (by their selection, or the whole group by the lock, 16 Dec 2026); they
	# fight at HOLD, and no rows stand behind them
	var u_shell: bool = has_shields(u) and _quarter_toward(u, foe) != 0
	var f_shell: bool = has_shields(foe) and _quarter_toward(foe, u) != 0
	if u_shell or f_shell:
		return (Rules.HOLD_OUT if f_shell else stance_out(foe)) * (Rules.HOLD_IN if u_shell else stance_in(u))
	return rows_vs(foe, u) / maxf(rows_vs(u, foe), 0.01) * stance_out(foe) * stance_in(u)


func _edge_for(u, edge: String) -> String:
	if u.turn > 0.5:   # turned about: an enemy at the front is at their backs
		return {"front": "rear", "rear": "front"}.get(edge, edge)
	return "turned" if edge == "rear" and u.both else edge


## Orders count down their delay; when one is due the men act on it.
func _update_orders(dt: float) -> void:
	for u in units:
		var i := 0
		while i < u.pending.size():
			u.pending[i][0] -= dt
			if u.pending[i][0] <= 0.0:
				_apply_order(u, u.pending[i][1])
				u.pending.remove_at(i)
			else:
				i += 1


## Messengers ride out to their group and back to their general at a steady canter, slowed by
## woods, slopes and water like any horse. Nothing stops or kills them (Game Design, section 5).
func _update_couriers(dt: float) -> void:
	for c in couriers.duplicate():
		var u = c["unit"]
		if u.state == "gone":
			couriers.erase(c)
			continue
		if c.get("wait", 0.0) > 0.0:
			c["wait"] -= dt   # still hearing the order, or still shouting it
			# he keeps by the one he is talking to: hearing the order, he rides along with his
			# general; shouting it, he keeps his distance from the group (Playtest notes, 9 Dec:
			# standing still, he was left up to 70 m behind a general riding with his group)
			if not c["back"]:
				c["pos"] = u.gen_pos
				c["face"] = (u.pos - u.gen_pos).angle()
			elif c.has("by"):
				c["pos"] = u.pos + (c["by"] as Vector2)
			continue
		if not c["back"]:
			if not u.is_active():
				c["back"] = true   # his group is running: the order is no use, he turns back
				continue
			var to: Vector2 = u.pos - c["pos"]
			var step: float = Rules.MESSENGER_SPEED * field.ground_mult(c["pos"], to.normalized(), true) * dt
			var gap: float = _dist_to_block(c["pos"], u) - Rules.SHOUT_DIST
			if gap <= step:
				c["pos"] = c["pos"] + to.normalized() * maxf(gap, 0.0)
				c["face"] = (u.gen_pos - c["pos"]).angle()   # he will turn back to his general
				var words := Speech.messenger_says(u, c["order"], self)
				_receive(u, c["order"], speak_secs(words))
				_say(u, words, c)
				c["back"] = true
				c["wait"] = said_secs(words)   # he rides back only once it is all said and has faded
				c["by"] = c["pos"] - u.pos
			else:
				c["pos"] = c["pos"] + to.normalized() * step
				c["face"] = to.angle()
		else:
			var to: Vector2 = u.gen_pos - c["pos"]
			var step: float = Rules.MESSENGER_SPEED * field.ground_mult(c["pos"], to.normalized(), true) * dt
			if to.length() <= step:
				couriers.erase(c)
				u.msg_free += 1
				if not u.msg_queue.is_empty() and u.takes_orders():
					_send_messenger(u, u.msg_queue.pop_front())
			else:
				c["pos"] = c["pos"] + to.normalized() * step
				c["face"] = to.angle()


## Each general keeps his place behind his group, riding to it at up to a gallop.
func _update_generals(dt: float) -> void:
	for u in units:
		if u.state == "gone":
			continue
		var to: Vector2 = u.gen_station() - u.gen_pos
		var d := to.length()
		if d < 0.01:
			continue
		var step: float = Rules.GENERAL_SPEED * field.ground_mult(u.gen_pos, to / d, true) * dt
		u.gen_pos += to / d * minf(step, d)


# ================================================================ simulation

var dbg_adv_us := 0.0
func _process(delta: float) -> void:
	_volley_frame()
	_pin_frame()
	if splitting():
		_split_frame(delta)
	if shelling():
		_shell_frame(delta)
	if joining() and _join_view != null:
		_join_view.queue_redraw()   # (the groups move on while you choose)
	if winner != -1 and _end_t < END_SLOW:
		_end_t += delta   # (the end: the battle slows to a stop over END_SLOW, 8.7)
	if not remote and (winner == -1 or _end_t < END_SLOW) and not paused:
		var t0 := Time.get_ticks_usec()
		# what the frames cost apart from the steps, and so what the steps may have this frame
		var base := maxf(delta - _spent_us / 1000000.0, 0.0)
		_base_s = lerpf(_base_s, base, 0.1) if _base_s > 0.0 else base
		_bucket = minf(_bucket - _spent_us / 1000000.0 + maxf(1.0 / FPS_FLOOR - _base_s, 0.5 * (_base_s - 1.0 / FPS_FLOOR)), 0.02)
		_bucket = maxf(_bucket, -0.05)
		_spent_us = 0
		_run_for(delta, speed * (1.0 if winner == -1 else maxf(1.0 - _end_t / END_SLOW, 0.0)))
		dbg_adv_us = lerpf(dbg_adv_us, float(Time.get_ticks_usec() - t0), 0.1)
	if not paused:
		_shake_t += delta   # (the blocks in a fight shake only while the battle runs)
	_update_hover()
	# Redrawn only when something on it changed: a battle step, the camera, a drag, the hover.
	# The banners still ripple (30 times a second). Drawing it all afresh every frame cost
	# a quarter of the frame rate.
	var vp := get_viewport()
	var sig := [vp.get_canvas_transform(), vp.get_mouse_position() if _left_down or _right_down or not order_mode.is_empty() else Vector2.ZERO, Input.is_key_pressed(KEY_SHIFT), Input.is_key_pressed(KEY_CTRL), order_mode.size(), _left_down, _right_down, hovered, banners, commander_names]
	var now := Time.get_ticks_msec()
	# (a new step: redrawn at most 60 times a second; fast, the steps come quicker than that)
	if sig != _drawn_sig or now - _drawn_at >= 33 or (step_count != _drawn_step and now - _drawn_at >= 16):
		_drawn_step = step_count
		_drawn_sig = sig
		_drawn_at = now
		queue_redraw()


var step_count := 0   # battle steps so far (what's drawn changes only with them)
var _shake_t := 0.0   # seconds the battle has run on screen, for the shaking of blocks in a fight
var dbg_lbl_us := 0.0   # (time spent drawing the tags and bars, for the speed tests)
var _drawn_sig: Array = []
var _drawn_at := 0
var _drawn_step := -1
var _sym_view := PackedFloat64Array()
var _sym_at := 0


## The frame's share of the battle, on screen: whole steps for this much game time, but no more
## than STEP_BUDGET of the frame. If the computer can't keep up, the battle runs slower (the
## picture never stalls); the battle itself is never changed by it. The last step's men walk
## while the frame is drawn (bodies.begin later), and the step ends once it is drawn.
const STEP_BUDGET := 2000   # microseconds a frame
var _half_step := false     # a step begun, its second half still to come
var _step_us := 0.0         # what a whole step costs lately (microseconds)
## Faster than real time only while the frames keep above this rate: beyond it the battle runs
## slower than the speed asked for (never slower than real time), and the picture stays smooth.
## (Each frame the steps may take what keeps the frames above it; where the frames alone are
## slower than that, as on a slower computer or with vsync, half of what they are over it.)
const FPS_FLOOR := 300.0
var _base_s := 0.0          # what a frame costs lately, apart from the steps (seconds)
var _bucket := 0.0          # step time the frames can spare (seconds)
var _spent_us := 0          # step time since the last frame began
var _owed := 0.0            # game time owed at real time (always run)
func _run_for(real_seconds: float, spd: float) -> void:
	_end_step(false)
	_carry += real_seconds * spd
	_owed += real_seconds
	if _half_step:
		# (its men still walking: this frame draws them where they set off and looks again next frame;
		# the battle runs the same steps, a frame later. 13 Dec 2026, 3.6: waiting stalled the frame)
		_owed = minf(_owed, Rules.STEP)
		_carry = minf(_carry, maxf(Rules.STEP, _owed))
		return
	var t0 := Time.get_ticks_usec()
	while _carry >= Rules.STEP - 1e-6 and (winner == -1 or _end_t < END_SLOW):
		if _owed < Rules.STEP - 1e-6 and _bucket - (Time.get_ticks_usec() - t0) / 1000000.0 <= 0.0:
			break   # (real time is run; the rest waits for the frames to have time to spare)
		_carry -= Rules.STEP
		_owed = maxf(_owed - Rules.STEP, 0.0)
		var s0 := Time.get_ticks_usec()
		_step_first()
		# the last step this frame (no more time due, or no room for another whole one): its
		# men walk while the frame is drawn
		if _carry < Rules.STEP - 1e-6 or Time.get_ticks_usec() - t0 + _step_us >= STEP_BUDGET:
			bodies.begin(Rules.STEP, true)
			_half_step = true
			if not RenderingServer.frame_post_draw.is_connected(_end_step_drawn):
				RenderingServer.frame_post_draw.connect(_end_step_drawn)
			break
		bodies.step(Rules.STEP)
		_step_second()
		_step_us = lerpf(_step_us, float(Time.get_ticks_usec() - s0), 0.2) if _step_us > 0.0 else float(Time.get_ticks_usec() - s0)
	# (behind: the time not run is let go, not piled up)
	_owed = minf(_owed, Rules.STEP)
	_carry = minf(_carry, maxf(Rules.STEP, _owed))
	_spent_us += Time.get_ticks_usec() - t0


## The second half of a step begun last frame (its men have walked while the frame was drawn). With
## `wait` false (a frame's own calls), only once they have: a frame never waits for them.
func _end_step(wait := true) -> void:
	if not _half_step:
		return
	if not wait and bodies.crowd.later_done()[0] < 0.5:
		return
	_half_step = false
	var t0 := Time.get_ticks_usec()
	bodies.finish()
	_step_second()
	_spent_us += Time.get_ticks_usec() - t0


## (once the frame is drawn: the step ends if its men are done walking, else at a later frame)
func _end_step_drawn() -> void:
	_end_step(false)


func _exit_tree() -> void:
	if RenderingServer.frame_post_draw.is_connected(_end_step_drawn):
		RenderingServer.frame_post_draw.disconnect(_end_step_drawn)
	_end_step()


## Moves the battle on by this much game time, in whole fixed steps (any remainder is
## carried to the next call).
func advance(game_seconds: float) -> void:
	_end_step()
	_carry += game_seconds
	var steps := int(floor(_carry / Rules.STEP + 1e-6))
	steps = mini(steps, 600)   # at most a minute of game time per frame
	_carry = maxf(_carry - steps * Rules.STEP, 0.0) if steps < 600 else 0.0
	for i in steps:
		if winner != -1:
			break
		_step()


## One fixed step of Rules.STEP game seconds.
func _step() -> void:
	_end_step()
	_step_first()
	bodies.step(Rules.STEP)
	_step_second()


## A step up to the men's bodies.
func _step_first() -> void:
	var dt := Rules.STEP
	step_count += 1
	time += dt
	_update_couriers(dt)
	_update_generals(dt)
	for a in ais:
		a.update(dt)
	_update_orders(dt)
	_update_reform(dt)
	_update_bends(dt)
	for u in units:
		u.w = u.width()
		u.d = u.depth()
	_find_contacts()
	_update_locks()
	_update_shells()
	_update_push()
	for u in units:
		_update_unit_solid(u, dt)
	_spread_columns(dt)
	if floori(time / REGRID_EVERY) != floori((time - dt) / REGRID_EVERY):
		_mend_ranks()
	if bodies == null:
		bodies = Bodies.new(self)


## A step from the men's bodies on.
func _step_second() -> void:
	var dt := Rules.STEP
	_resolve_combat(dt)
	_ranged(dt)
	_check_joins()   # (a join on its way that can no longer be carried out is called off, 6.6c)
	_update_bars(dt)
	_update_running(dt)
	_update_visibility()
	_check_victory()



## Where the men stand as a step's men set off walking (the fallen taken away), kept for drawing: the map's
## circles and columns and the dust are drawn from this while they walk, never from the bodies then (reading
## them made the frame wait for the step to end: 13 Dec 2026, 3.6, 4 ms a frame in a fight). Drawing only:
## it reads, it changes nothing.
var _shown_men := {}
func keep_men_shown() -> void:
	_shown_men.clear()
	for u in units:
		if u.state != "gone":
			_shown_men[u.id] = bodies.crowd.bodies(u.id)


func _men_shown(u, take_fallen := true) -> PackedFloat32Array:
	if bodies == null:
		return PackedFloat32Array()
	var m = _shown_men.get(u.id)
	if m != null and _half_step:
		return m   # (its men walking: as they set off)
	return bodies.men_now(u) if take_fallen else bodies.crowd.bodies(u.id)   # (no step under way: as before)



## Fleeing the field (3.4a C; your words, 15 Dec 2026: "keeps fleeing until out of sight and never returns"):
## taken off only once its last man is out of sight, past what the view can show beyond the field's edge
## (Rules.OUT_OF_SIGHT), never while some of its men can still be seen.
func _out_of_sight(u) -> bool:
	var size: Vector2 = field.SIZE
	var m: PackedFloat32Array = bodies.men_now(u) if bodies != null else PackedFloat32Array([u.pos.x, u.pos.y, 0.0])
	for i in range(0, m.size(), 3):
		if maxf(maxf(-m[i], m[i] - size.x), maxf(-m[i + 1], m[i + 1] - size.y)) <= Rules.OUT_OF_SIGHT:
			return false
	return true

## Which enemy groups each group meets, and how many of each one's men strike which edge of it
## (Game Design 3.4a, 8.1). Two groups meet when their ground comes within CONTACT_REACH (or
## while they pause between fighting bursts, stepped apart but facing each other). Who strikes
## whom comes only from the men's own bodies: an enemy man strikes where his front touches one
## of ours, on the edge of ours he touches (bodies.gd). Nobody fights at a distance.
## A fight already under way between a and b, as if one had been sent at the other and they met
## (fights start on purpose, 3.4c): for setting up a battle in the middle of a fight. It lasts while
## they stand met, like any fight.
func begin_fight(a, b) -> void:
	if units.find(a) > units.find(b):
		var t = a
		a = b
		b = t
	var key := _pair_key(a, b)
	if not pairs.has(key):
		pairs[key] = {"a": a, "b": b}


func _find_contacts() -> void:
	for u in units:
		u.engaged.clear()
		u.touches.clear()
	var still := {}
	var met := {}   # pair key -> [a, b]
	for i in units.size():
		var a = units[i]
		if a.state == "gone":
			continue
		for j in range(i + 1, units.size()):
			var b = units[j]
			if b.state == "gone" or b.side == a.side:
				continue
			var key := _pair_key(a, b)
			var margin := CONTACT_REACH
			if _overlap(a, b, margin) and _overlap(b, a, margin):
				met[key] = [a, b]
	# men touching across groups whose ground doesn't (running men scattered, riders streaming)
	if bodies != null:
		for a in units:
			for id in bodies.hits_of(a):
				var b = unit_by_id(id)
				if b != null and b.state != "gone" and not met.has(_pair_key(a, b)):
					met[_pair_key(a, b)] = [a, b]
	var keys := met.keys()
	keys.sort()
	for key in keys:
		var a = met[key][0]
		var b = met[key][1]
		var ea := _edge_touched(a, b)
		var eb := _edge_touched(b, a)
		var ha: Array = bodies.hits_of(a).get(b.id, [0.0, 0.0, 0.0, 0.0]) if bodies != null else [0.0, 0.0, 0.0, 0.0]
		var hb: Array = bodies.hits_of(b).get(a.id, [0.0, 0.0, 0.0, 0.0]) if bodies != null else [0.0, 0.0, 0.0, 0.0]
		var touching: bool = ha[3] > 0.0 or hb[3] > 0.0
		if not touching and _overlap_len(a, b, ea) < MIN_CONTACT and _overlap_len(b, a, eb) < MIN_CONTACT:
			continue   # only corners near each other, and nobody touching
		# a fight is where men touch (3.4c rule 1: a man touching an enemy fights him): met, with
		# nobody touching, the groups are not fighting each other, unless their fight is pausing or
		# closing again, or one was sent at the other and its men are still coming on. (Built 10 Dec
		# 2026, with every man stepping up to an enemy a few paces before him; it replaces the 8 Dec
		# stopgap that let groups stand 20 s met and untouched before they stopped counting.)
		var blows: bool = ha[0] + ha[1] + ha[2] + hb[0] + hb[1] + hb[2] > 0.0
		var p0 = pairs.get(key)
		# (nor while one was sent at the other: its men are still coming on to him. Found in play,
		# 9 Dec: riders sent at a group stood off it, the fight given up as quiet)
		var sent: bool = a.attack_target == b or b.attack_target == a
		# (and a column met by an enemy: its riders form line and charge him, 6.5; in a column they
		# don't step up man by man, so nobody would touch him first)
		sent = sent or a.col or b.col
		# (and a group whose order walks it straight into him: it met him on purpose, so it stops
		# and fights there, 3.4c rule 1. Found 10 Dec 2026: archers marching on met riders galloping
		# back, the blocks head on but no man touching, riders standing loose; neither counted as a
		# fight, each stood in the other's way, and both stood still)
		sent = sent or _walks_into(a, b) or _walks_into(b, a)
		# (and a fight begun goes on while they stand met, pausing, closing again or pressing: found
		# 10 Dec 2026, a group that walked into an enemy stopped, its order done, and before any man
		# touched the fight was forgotten; fights start on purpose, and then they last)
		if not (blows or touching or sent or p0 != null):
			continue
		a.engaged.append(b)
		b.engaged.append(a)
		a.touches.append_array(_touch_list(a, b, ea, eb, ha, hb))
		b.touches.append_array(_touch_list(b, a, eb, ea, hb, ha))
		if not pairs.has(key):
			pairs[key] = {"a": a, "b": b}
		still[key] = true
	_arm_contacts()
	for key in pairs.keys():
		if not still.has(key):
			pairs.erase(key)
	for u in units:
		u.trapped = false
		for t in u.touches:
			if t["foe_men"] > 0.0 and _edge_for(u, t["edge"]) != "front" and _threatens(t):
				u.trapped = true


const EDGES := ["front", "side", "rear"]

## u's touches with foe, one for each (edge of ours, edge of his) met: his men striking that edge
## of ours (foe_men) and ours striking that edge of his (my_men), from the bodies (ha: his men
## on our front, side, rear and ours touching him; hb: the same from his side). The groups' own
## edges facing each other (ea, eb) are always there, so two groups closing on each other meet
## before their men touch. Edges are told as the group counts them (_edge_for, _faces): a man
## turned about in a feigned retreat is struck on his back, which is the group's front.
func _touch_list(u, foe, ea: String, eb: String, ha: Array, hb: Array) -> Array:
	var by := {}
	by[ea + "|" + eb] = {"foe": foe, "edge": ea, "foe_edge": eb, "foe_men": 0.0, "my_men": 0.0, "block": true}
	for e in 3:
		if ha[e] > 0.0:
			var k := _group_edge(u, EDGES[e], ea) + "|" + _striker_edge(foe, eb)
			if not by.has(k):
				by[k] = {"foe": foe, "edge": k.get_slice("|", 0), "foe_edge": k.get_slice("|", 1), "foe_men": 0.0, "my_men": 0.0, "block": false}
			by[k]["foe_men"] += ha[e]
		if hb[e] > 0.0:
			var k := _striker_edge(u, ea) + "|" + _group_edge(foe, EDGES[e], eb)
			if not by.has(k):
				by[k] = {"foe": foe, "edge": k.get_slice("|", 0), "foe_edge": k.get_slice("|", 1), "foe_men": 0.0, "my_men": 0.0, "block": false}
			by[k]["my_men"] += hb[e]
	for t in by.values():
		t["my_block"] = ea   # (the groups' own edges toward each other, for the shell: front_factor)
		t["foe_block"] = eb
	return by.values()


## A man's own edge (front, side, rear of his body) as his group counts it: turned about in a
## feigned retreat, the blow on his back lands on the group's front edge, which then counts as
## the rear (_edge_for); facing both ways, a turned man struck on his front stands on the rear.
func _group_edge(u, body_edge: String, group_edge: String) -> String:
	if u.turn > 0.5:
		return {"front": "rear", "rear": "front"}.get(body_edge, body_edge)
	if u.both and group_edge == "rear" and body_edge == "front":
		return "rear"
	return body_edge


## The group edge a man strikes with (his front): the rear for men turned about, and for the
## turned half of a group facing both ways when the enemy is behind it.
func _striker_edge(u, group_edge: String) -> String:
	if u.turn > 0.5 or (u.both and group_edge == "rear"):
		return "rear"
	return "front"


## The U straightening (6.4, 6.7): the ends step back, still facing the enemy, at the pace of
## men walking backwards, until they stand level with the centre again.
func _update_bends(dt: float) -> void:
	for u in units:
		if u.state == "routing" or u.state == "gone":
			u.bend = 0.0
			u.feign = false
			u.straighten = false
			u.closed_on.clear()
			u.turn = 0.0
			u.wrap = 0.0
			continue
		# the ends close round an enemy in the U at the walk, or open again once he has gone
		# or the line is being straightened (6.4b)
		# (wrap is the share of the longest man's walk done: each man walks his own at the walk)
		var sz: Vector2 = Rules.size_of(u.type, u.count(), u.shape())
		var rd := float(Rules.KINDS[u.type]["rank_depth"])
		var walk_len: float = Rules.u_close_len(sz.x * 0.5, -sz.y * 0.5 + rd * 0.5, sz.y, float(Rules.KINDS[u.type]["frontage"]), u.bend, u.hollow, u.wrap_on, rd, u.held) if u.wrap_on != Vector3.ZERO else 0.0
		var rate: float = dt * Rules.walk_speed(u.type) / maxf(walk_len, 5.0)
		if u.hollow != Vector2.ZERO and not u.straighten:
			u.wrap = minf(u.wrap + rate, 1.0)
		elif u.wrap > 0.0:
			u.wrap = maxf(u.wrap - rate, 0.0)
		if u.straighten and not u.feign and u.wrap <= 0.0:
			u.bend = maxf(u.bend - Rules.BACKWARDS * dt, 0.0)
			if u.bend <= 0.0:
				u.straighten = false
				u.closed_on.clear()


## An enemy that has followed a group into its U (6.4, 6.4b): he meets the centre front to
## front, and the ends close round him at the walk (wrap): where across the front he stands
## (the hollow) and how far ahead his rear is, for the men's places (bodies.gd). The men of the
## ends then fight his flanks and rear only where their bodies touch him, like everyone else
## (3.4a). Only once the run is over: running men close on nobody.
## Only a group that came in before the centre (the part that stepped back) is in the U; one
## fighting an end, which held its ground, holds that end: it stays and fights him, and doesn't
## close (6.4b). Where he stands is where his men stand (loose men too, 3.4b).
func _arm_contacts() -> void:
	for u in units:
		u.hollow = Vector2.ZERO
		if u.bend < 0.5 or u.feign or not u.is_active():   # (the U closes once it stands)
			u.held = 0
			continue
		var half_w: float = u.width() * 0.5
		var lo := INF
		var hi := -INF
		var far := -INF
		var foes: Array = []
		var others: Array = []
		var held := 0
		for t in u.touches:
			var e = t["foe"]
			if not e.is_active() or e in foes or e in others:
				continue
			var box := _men_box(u, e)
			if t["edge"] == "front" and t["foe_edge"] == "front" and Rules.u_goes_back(box[3], half_w, Vector2.ZERO) >= 0.5:
				foes.append(e)
				lo = minf(lo, box[0])
				hi = maxf(hi, box[1])
				far = maxf(far, box[2])
			else:
				others.append(e)
				held |= 2 if box[3] > 0.0 else 1
		u.held = held
		if foes.is_empty():
			continue
		u.hollow = Vector2(lo - 0.5, hi + 0.5)
		u.wrap_on = Vector3(u.hollow.x, u.hollow.y, far + 0.5)
		# the news, as the ends' men reach his flanks, then his rear
		for e in foes:
			for edge in ["side", "rear"]:
				var men := 0.0
				for t in u.touches:
					if t["foe"] == e and t["foe_edge"] == edge:
						men += float(t["my_men"])
				if men < 1.0:
					continue
				var said := "%d:%s" % [e.id, edge]
				if edge == "rear" and not ("%d:side" % e.id) in u.closed_on:
					continue   # (the news in the order it happens: his flanks first)
				if not (said in u.closed_on):
					u.closed_on.append(said)
					_u_news(u, e, edge)
				# surrounded only once the ring is closed: both ends have walked all the way round
				# (none held by another of his groups), not when the first men get there
				var ring := "%d:ring" % e.id
				if edge == "rear" and not (ring in u.closed_on) and u.wrap >= 0.999 and u.held == 0:
					u.closed_on.append(ring)
					_u_news(u, e, "ring")

## Where e's men stand in u's frame: [the least and most across u's front, the furthest ahead,
## the middle across]. From the bodies, so loose men count where they are (3.4b).
func _men_box(u, e) -> Array:
	var m: PackedFloat32Array = bodies.crowd.bodies(e.id) if bodies != null else PackedFloat32Array()
	var n := m.size() / 3
	if n == 0:
		var h := Vector2(e.d * 0.5, e.w * 0.5)
		var r := [INF, -INF, -INF, 0.0]
		for c in [h, Vector2(h.x, -h.y), Vector2(-h.x, h.y), -h]:
			var q: Vector2 = (e.pos + (c as Vector2).rotated(e.angle) - u.pos).rotated(-u.angle)
			r[0] = minf(r[0], q.y)
			r[1] = maxf(r[1], q.y)
			r[2] = maxf(r[2], q.x)
		r[3] = (e.pos - u.pos).rotated(-u.angle).y
		return r
	var ca := cos(-u.angle)
	var sa := sin(-u.angle)
	var lo := INF
	var hi := -INF
	var far := -INF
	var sum := 0.0
	var rad: float = 0.25
	for i in n:
		var dx: float = m[i * 3] - u.pos.x
		var dy: float = m[i * 3 + 1] - u.pos.y
		var qx: float = dx * ca - dy * sa
		var qy: float = dx * sa + dy * ca
		lo = minf(lo, qy)
		hi = maxf(hi, qy)
		far = maxf(far, qx)
		sum += qy
	return [lo - rad, hi + rad, far + rad, sum / n]


## The news of a U closing on e, told to each side in its own words (whose group is whose).
func _u_news(u, e, what: String) -> void:
	for v in 2:
		if v != u.side and v != e.side:
			continue
		var us: String = _who(u, v)
		var them: String = _who(e, v)
		var text := ""
		var us_m: String = us.left(1).to_lower() + us.substr(1)   # (in the middle of a sentence)
		var them_m: String = them.left(1).to_lower() + them.substr(1)
		match what:
			"side":
				text = "The ends of %s close on the flanks of %s!" % [us_m, them_m] if v == u.side else "%s are caught in the U of %s: attacked on both flanks!" % [them, us_m]
			"rear":
				text = "The first men of %s reach the rear of %s." % [us_m, them_m] if v == u.side else "%s: the first men of %s are behind them!" % [them, us_m]
			"ring":
				text = "The U of %s has closed behind %s: they are surrounded!" % [us_m, them_m] if v == u.side else "%s are surrounded: the U of %s has closed behind them!" % [them, us_m]
		_add_event_for(v, text)


func _pair_key(a, b) -> String:
	return "%d_%d" % [mini(a.id, b.id), maxi(a.id, b.id)]


## Which edge of u the other group touches: front, side or rear. Taken at the point of the
## other group's block nearest u's middle, measured against u's own length and depth.
func _edge_touched(u, other) -> String:
	var lo: Vector2 = (u.pos - other.pos).rotated(-other.angle)
	lo.x = clampf(lo.x, -other.d * 0.5, other.d * 0.5)
	lo.y = clampf(lo.y, -other.w * 0.5, other.w * 0.5)
	var p: Vector2 = other.pos + lo.rotated(other.angle)
	var fa: float = fight_angle(u)   # (as its men face: turned to the first enemy to attack it, 16 Dec 2026)
	var l: Vector2 = (p - u.pos).rotated(-fa)
	if l.length() < 0.01:   # its middle is inside the other block: go by where the other's middle is
		l = (other.pos - u.pos).rotated(-fa)
	var fx: float = l.x / maxf(fight_d(u) * 0.5, 0.1)
	var fy: float = l.y / maxf(fight_w(u) * 0.5, 0.1)
	if absf(fx) >= absf(fy):
		return "front" if fx > 0.0 else "rear"
	return "side"


## How much of u's edge the other group's block covers, in metres along that edge.
func _overlap_len(u, other, edge: String) -> float:
	var h := Vector2(other.d * 0.5, other.w * 0.5)
	var lo := INF
	var hi := -INF
	for c in [h, Vector2(h.x, -h.y), Vector2(-h.x, h.y), -h]:
		var q: Vector2 = (other.pos + (c as Vector2).rotated(other.angle) - u.pos).rotated(-fight_angle(u))
		var v: float = q.x if edge == "side" else q.y
		lo = minf(lo, v)
		hi = maxf(hi, v)
	var half: float = fight_d(u) * 0.5 if edge == "side" else fight_w(u) * 0.5
	return maxf(0.0, minf(hi, half) - maxf(lo, -half))


## Men of u standing on this edge along so many metres: on the front or rear, the men of
## that rank; on a side, the end man of each rank.
func _men_on_edge(u, edge: String, length: float) -> float:
	var k: Dictionary = Rules.KINDS[u.type]
	var n: float
	if absi(u.face_q) == 1:
		edge = "front" if edge == "side" else "side"   # (its men turned a quarter: the edge they face is a side of its block)
	if edge == "side":
		n = minf(length * u.ranks / maxf(u.depth(), 0.01), float(u.ranks))   # (irregular bands: the gaps hold nobody)
	else:
		var files := float(Rules.files_of(u.count(), u.shape()))
		n = minf(length * files / maxf(u.width(), 0.01), files)
	return minf(n * _in_place(u, edge), u.men)


## The share of u's men on this edge standing in their places (your words: "only the soldiers
## being touched by the enemy can be affected", for every soldier on the field): all of them,
## unless the group is changing shape. Riders riding to new places (a column forming line, a
## split, a join) are there once each has ridden his way; foot re-forming to a new depth all
## walk together, each there once within half a metre of his place.
func _in_place(u, edge: String) -> float:
	if not u.form_at.is_empty():
		var times: PackedFloat32Array = u.form_at[edge]
		if times.is_empty() or time >= times[times.size() - 1]:
			if time >= u.form_end:
				u.form_at.clear()   # all in their places: formed
			return 1.0
		return float(times.bsearch(time, false)) / times.size()
	if u.reform_t < 1.0 and u.reform_from > 0 and not u.reform_d.is_empty():
		var d: PackedFloat32Array = u.reform_d[edge]
		if d.is_empty():
			return 1.0
		var left := 1.0 - smoothstep(0.0, 1.0, u.reform_t)   # the share of his way still to walk
		return float(d.bsearch(0.5 / maxf(left, 1e-6), false)) / d.size()
	return 1.0


## When each rider reaches his new place in a block in line (6.5, 6.6), edge by edge: the same
## riding the men are seen to do (men_view.gd): each from where he was, at a canter a little
## faster or slower than the next man's.
func _arrivals(u) -> void:
	u.form_at.clear()
	if u.col or u.shift_from.is_empty():
		return
	var to := Ride.men_of(u, time)
	var n := to.size()
	if n == 0:
		return
	var map := Ride.match_men(u.shift_from, to, u.shift_mode, u.shift_axis, u.shift_centre)
	var files := Rules.files_of(n, u.shape())
	var id_r: float = u.id * 0.618034
	var at := {"front": PackedFloat32Array(), "side": PackedFloat32Array(), "rear": PackedFloat32Array()}
	var last := time
	for i in n:
		var fm: Vector3 = u.shift_from[map[i]]
		var d := Vector2(fm.x, fm.y).distance_to(Vector2(to[i].x, to[i].y))
		var hh := fposmod(id_r * 3.1 + i * 0.5698403, 1.0)
		var t: float = time + d / (form_speed(u) * (0.8 + 0.4 * hh))
		last = maxf(last, t)
		for e in Ride.edges_of(i, n, files):
			at[e].append(t)
	for e in at:
		at[e].sort()
	u.form_at = at
	u.form_end = last


## How far each foot soldier on each edge has to walk when the group re-forms (4.1).
func _reform_dists(u) -> void:
	u.reform_d = {}
	var n: int = u.count()
	if n == 0 or u.reform_from <= 0:
		return
	var start := Ride.reform_starts(u.type, n, u.reform_from, u.ranks)
	var goal := Rules.slots_of(u.type, n, u.shape())
	var files := Rules.files_of(n, u.shape())
	var d := {"front": PackedFloat32Array(), "side": PackedFloat32Array(), "rear": PackedFloat32Array()}
	for i in n:
		var w: float = start[i].distance_to(goal[i])
		for e in Ride.edges_of(i, n, files):
			d[e].append(w)
	for e in d:
		d[e].sort()
	u.reform_d = d


## Do the two formations touch? Checks b's outline against a's own axes.
func _overlap(a, b, margin: float) -> bool:
	var reach: float = (a.w + a.d + b.w + b.d) * 0.5 + margin   # quick test first
	if absf(b.pos.x - a.pos.x) > reach or absf(b.pos.y - a.pos.y) > reach:
		return false
	var local: Vector2 = (b.pos - a.pos).rotated(-a.angle)
	var rel: float = b.angle - a.angle
	var c := absf(cos(rel))
	var s := absf(sin(rel))
	var bf: float = c * b.d * 0.5 + s * b.w * 0.5
	var bl: float = s * b.d * 0.5 + c * b.w * 0.5
	return absf(local.x) < a.d * 0.5 + bf + margin and absf(local.y) < a.w * 0.5 + bl + margin


## Do the two outlines cross (checked on both formations' axes)?
func _touching(a, b) -> bool:
	return _overlap(a, b, 0.0) and _overlap(b, a, 0.0)


## How far two blocks overlap, in metres (0 or less: they don't). The smallest overlap along
## either block's length or depth: how far one would have to move to come clear.
func _depth(a, b) -> float:
	return minf(_depth_on(a, b), _depth_on(b, a))


func _depth_on(a, b) -> float:
	var local: Vector2 = (b.pos - a.pos).rotated(-a.angle)
	var rel: float = b.angle - a.angle
	var c := absf(cos(rel))
	var s := absf(sin(rel))
	var bf: float = c * b.d * 0.5 + s * b.w * 0.5
	var bl: float = s * b.d * 0.5 + c * b.w * 0.5
	return minf(a.d * 0.5 + bf - absf(local.x), a.w * 0.5 + bl - absf(local.y))


## Is u's place clear: no deeper into any group than it already was (no man passes through
## another, friend or foe: Game Design 3.3)?
func _clear(u, others: Array, was: Dictionary) -> bool:
	for o in others:
		# not touching it before: it may not touch it now; touching it: no deeper than it was
		var limit: float = maxf(float(was[o.id]), 0.0) + 0.001 if was.has(o.id) else 0.0
		var dent: float = seam_most(o)
		if dent > 0.0 and o.side != u.side and u.state == "fighting":
			limit = maxf(limit, dent + 0.05)   # (into the files or rows of his it has pushed away, as far as they stand off: the stair-step seam, 7.3 Part 3)
		if _depth(u, o) > limit:
			return false
	return true



## Does an order take u into this enemy: would going on towards its goal, as far as the reach at
## which groups meet and a little more, walk it into him? Going along his side (its way passing
## clear of him), or away, does not. (Found 10 Dec 2026: counting a step merely nearer as "into
## him", a group marching past the end of an enemy line beside its way stopped to fight it.)
func _in_way(u, e, goal: Vector2) -> bool:
	var d: Vector2 = goal - u.pos
	if d.length() < 0.05:
		return false
	var before: float = _depth(u, e)
	var p: Vector2 = u.pos
	u.pos = p + d.normalized() * minf(CONTACT_REACH + 0.5, d.length())
	var after: float = _depth(u, e)
	u.pos = p
	return after > 0.0 and after > before + 0.05


## Has u an order that takes it on past the enemies its men are touching (3.4c rule 1)? Not when it
## has none, nor when one of them is the group it was sent at, or stands in its way.
func _order_goal(u) -> Vector2:
	if u.feign and u.feign_kind != "wings" and not u.feign_there:
		return u.feign_to   # the riders' feigned retreat, the foot's backstep U: the place clicked
	if u.has_move:
		return u.move_target
	if u.attack_target != null and u.attack_target.state != "gone":
		return u.attack_target.pos
	return Vector2.INF


## u's order takes it straight into e.
func _walks_into(u, e) -> bool:
	var goal := _order_goal(u)
	return goal != Vector2.INF and e.state != "routing" and _in_way(u, e, goal)


func _carries_on(u) -> bool:
	return _order_goal(u) != Vector2.INF and not _blocked(u)


## An enemy its men are touching stands in the way of u's order (or is the group it was sent at).
func _blocked(u) -> bool:
	var goal := _order_goal(u)
	if goal == Vector2.INF:
		return false
	for e in u.engaged:
		if e.state != "routing" and (e == u.attack_target or _in_way(u, e, goal)):
			return true
	return false


## One rule for every order (your words, 11 Dec 2026: "The order can get cancelled and they just
## fight the opponent there"): an enemy in the way ends a move, a withdrawal, a feigned retreat
## or a backstep U where the group stands, and it fights him. Riders caught turned about stay
## turned (their backs to whoever was behind them); a U half made stays as far as it got.
## (A route column and a group riding to join stop at any enemy they meet, as before.)
func _order_ends(u) -> void:
	if u.feign and u.feign_kind != "wings" and not u.feign_there:
		u.feign = false
		u.feign_there = true
		u.speed_now = 0.0
		if u.feign_kind == "feign":
			u.turn = 1.0 if u.turn > 0.5 else 0.0
		_add_event_about(u, "%s: an enemy stands in their way back; they fight him there.")
	u.has_move = false
	u.withdrawing = false


## A feigned retreat needs open ground (your words, 11 Dec 2026: "there needs to be mathematically
## an open area, minimum all round distance for them to be able to attempt such a move").
## Measured the same day (tests/feign_room_measure.gd): galloping riders need only CONTACT_REACH
## of room beside the men they pass. What open ground buys is time: no enemy may be able to get
## into their way before they are past. The riders are s metres along their way after turning
## about and galloping s, and at the place they turn about again. An enemy standing still needs
## an order first (the quickest: shouted, then passed along the ranks); one already on the move
## doesn't. Then he comes at his fastest pace. A friend only may not stand in the way. The enemy
## they are fighting chases them (10) and is not counted. Returns the first group that could cut
## them off, or null.
const FEIGN_SAMPLE := 5.0   # m between the places along the way that are checked

func feign_cut_off_by(u, to: Vector2, speed: float):
	var run: float = u.pos.distance_to(to)
	if run < 0.05:
		return null
	var dir: Vector2 = (to - u.pos) / run
	var react: float = 6.0 / WORDS_PER_SEC + Rules.ORDER_DELAY
	var end_t: float = 2.0 * Rules.TURN_TIME + run / maxf(speed, 0.1)
	var n: int = maxi(ceili(run / FEIGN_SAMPLE), 1)
	var p0: Vector2 = u.pos
	var found = null
	for o in units:
		if o == u or not o.is_active() or o in u.engaged:
			continue
		var foe: bool = o.side != u.side
		var v: float = Rules.pace_speed(o.type, "charge")
		var on_move: bool = o.has_move or o.attack_target != null or o.feign or o.col or o.join_with != null
		var lead: float = 0.0 if on_move else react
		var most: float = CONTACT_REACH + v * maxf(end_t - lead, 0.0) if foe else 0.0
		# (far from the whole way: nothing to look at)
		var near_way: float = Geometry2D.get_closest_point_to_segment(o.pos, p0, to).distance_to(o.pos)
		if near_way - o.radius() - u.radius() > most:
			continue
		for i in n + 1:
			var s: float = minf(i * FEIGN_SAMPLE, run)
			if not foe and s < u.depth():
				continue   # (friends beside them where they stand: the riders leave that ground)
			var need := 0.0
			if foe:
				var t: float = Rules.TURN_TIME + s / maxf(speed, 0.1) + (Rules.TURN_TIME if i == n else 0.0)
				need = CONTACT_REACH + v * maxf(t - lead, 0.0)
			u.pos = p0 + dir * s
			var gap: float = -_depth(u, o)
			u.pos = p0
			if gap < need or (not foe and gap <= 0.0):
				found = o
				break
		if found != null:
			break
	u.pos = p0
	return found

## Formations are solid: men can't walk through other men. A formation's move this step
## is only kept if it goes no deeper into any other formation, friend or foe, even one it is
## already touching. If it would, the
## formation tries keeping its old facing, then edging round to either side; if there is no
## way, it waits where it is. Fleeing men are a rabble: they squeeze through and around.
func _update_unit_solid(u, dt: float) -> void:
	if u.state == "gone":
		return
	if u.col and u.col_stopped and u.engaged.is_empty():
		u.speed_now = 0.0   # (a column stopped where it stood: it waits as it is)
		return
	if u.col and u.is_active() and (u.route.is_empty() or not u.engaged.is_empty()):
		# the end of the route, or an enemy met: straight in as a column, no forming line (your words,
		# 12 Dec 2026: "Why can't they just bloody attack an enemy rather than arranging themselves into
		# ranks? Throw the damn rule away"; your choice: "Straight in as a column")
		if _form_line(u, true) and u.engaged.is_empty():
			_charge_what_is_there(u)
		u.speed_now = 0.0
		return
	var old_pos: Vector2 = u.pos
	var old_angle: float = u.angle
	var old_trail: PackedVector2Array = u.trail.duplicate() if u.col else u.trail
	var old_route: Array = u.route.duplicate() if u.col else u.route
	_update_unit(u, dt)
	if u.state == "routing" or u.state == "gone" or (u.pos == old_pos and u.angle == old_angle):
		return
	if u.col:
		# a column threads its own lines (the route is yours to draw); only an enemy stops its head
		var np: Vector2 = u.pos
		var na: float = u.angle
		u.pos = old_pos
		u.angle = old_angle
		var touching: Array = []
		for o in units:
			if o.side != u.side and o.state != "gone" and o.state != "routing" and _touching(u, o):
				touching.append(o)
		u.pos = np
		u.angle = na
		for o in units:
			if o.side != u.side and o.state != "gone" and o.state != "routing" and not (o in touching) and _depth(u, o) > 0.0:
				u.pos = old_pos
				u.angle = old_angle
				u.trail = old_trail
				u.route = old_route
				u.speed_now = 0.0
				return
		return
	var others: Array = []
	# (only groups it could reach this step: further than both blocks' half-diagonals and the
	# step, with room to spare, it can't touch them however it turns or side-steps)
	var reach: float = 0.5 * Vector2(u.w, u.d).length() + 2.0 * u.pos.distance_to(old_pos) + 5.0
	for o in units:
		if o != u and o.state != "gone" and o.state != "routing" and old_pos.distance_to(o.pos) < reach + 0.5 * Vector2(o.w, o.d).length():
			others.append(o)
	var new_pos: Vector2 = u.pos
	var new_angle: float = u.angle
	# who it was already touching
	u.pos = old_pos
	u.angle = old_angle
	var before: Array = []
	var was := {}   # how deep it already was into each group
	for o in others:
		if _touching(u, o):
			before.append(o)
			was[o.id] = _depth(u, o)
	if u.state == "fighting":
		# in a fight a group doesn't edge round anyone: it pushes, gives ground or steps back
		# only as far as it is clear (it can't walk into its enemy or its own men behind)
		u.pos = new_pos
		u.angle = new_angle
		if not _clear(u, others, was):
			u.pos = old_pos
			u.angle = old_angle
			u.speed_now = 0.0
		return
	# Walking into an enemy group: it doesn't edge along their front looking for a way past,
	# it comes on until its ground meets theirs, and there it stops and the fight starts
	# (its men then step up to his: 3.4a). It closes all the way: a group stopping short
	# would never touch an enemy giving ground before it.
	u.pos = new_pos
	u.angle = new_angle
	var into := false
	for o in others:
		if o.side != u.side and not (o in before) and _depth(u, o) > 0.0:
			into = true
			break
	if into:
		var lo := 0.0
		var hi := 1.0
		for i in 8:
			var m := (lo + hi) * 0.5
			u.pos = old_pos.lerp(new_pos, m)
			u.angle = old_angle
			var hit := false
			for o in others:
				if o.side != u.side and not (o in before) and _depth(u, o) > 0.0:
					hit = true
					break
			if hit:
				hi = m
			else:
				lo = m
		u.pos = old_pos.lerp(new_pos, lo)
		u.angle = old_angle
		if not _clear(u, others, was):
			u.pos = old_pos
		u.speed_now = 0.0
		return
	u.pos = old_pos
	u.angle = old_angle
	var step: Vector2 = new_pos - old_pos
	var tries: Array = [[new_pos, new_angle], [new_pos, old_angle]]
	if new_angle != old_angle and u.slide == 0:   # not while working its way round someone
		tries.append([old_pos, new_angle])   # only turning
	# blocked: keep straight on if that is clear, or side-step along its own front, keeping to one side
	# (the side its destination is on) until it is clear
	var lateral: Vector2 = Vector2.from_angle(old_angle + PI / 2.0) * step.length()
	if u.slide == 0:
		# go round the end of whoever is in the way that makes the shorter way to the goal
		var goal: Vector2 = u.move_target if u.has_move else (u.attack_target.pos if u.attack_target != null else new_pos)
		u.pos = new_pos
		var blocker = null
		for o in others:
			if not (o in before) and _touching(u, o):
				blocker = o
				break
		u.pos = old_pos
		u.slide = 1 if lateral.dot(goal - old_pos) >= 0.0 else -1
		if blocker != null:
			var along_o: Vector2 = Vector2.from_angle(blocker.angle + PI / 2.0) * (blocker.w + u.w) * 0.5
			var end_a: Vector2 = blocker.pos + along_o
			var end_b: Vector2 = blocker.pos - along_o
			var end: Vector2 = end_a if old_pos.distance_to(end_a) + end_a.distance_to(goal) <= old_pos.distance_to(end_b) + end_b.distance_to(goal) else end_b
			u.slide = 1 if lateral.dot(end - old_pos) >= 0.0 else -1
	var ahead_step: Vector2 = Vector2.from_angle(old_angle) * maxf(step.dot(Vector2.from_angle(old_angle)), 0.0)
	if ahead_step.length() > 0.001:
		tries.append([old_pos + ahead_step, old_angle])   # straight on, past the end of the one in the way
	var ease_back: Vector2 = -Vector2.from_angle(old_angle) * 0.02   # keep a real gap, not a hair's breadth
	tries.append([old_pos + lateral * u.slide + ease_back, old_angle])
	tries.append([old_pos - lateral * u.slide + ease_back, old_angle])
	for i in tries.size():
		var t: Array = tries[i]
		u.pos = t[0]
		u.angle = t[1]
		if _clear(u, others, was):
			u.last_try = i
			if i == 0:
				u.free_time += Rules.STEP
				if u.free_time > 10.0:
					u.slide = 0   # clear of them for a while: free to choose again
			else:
				u.free_time = 0.0
			if i == tries.size() - 1:
				u.slide = -u.slide   # that side was shut: go round the other way
			return
	u.pos = old_pos
	u.angle = old_angle
	u.speed_now = 0.0


## Falling back, would this step take its block off the field, or nearer than RUN_ROOM to one of its own groups?
func _run_blocked(u, was_at: Vector2, was_angle: float) -> bool:
	var f: Vector2 = u.facing()
	var r := Vector2(-f.y, f.x)
	for sx in [-0.5, 0.5]:
		for sy in [-0.5, 0.5]:
			if not field.in_bounds(u.pos + r * u.width() * sx + f * u.depth() * sy):
				return true
	var now_at: Vector2 = u.pos
	var now_angle: float = u.angle
	for o in units:
		if o == u or o.side != u.side or not o.is_active() or now_at.distance_to(o.pos) > Vector2(u.w, u.d).length() + Vector2(o.w, o.d).length():
			continue
		var deep: float = _depth(u, o)
		if deep <= -RUN_ROOM:
			continue
		u.pos = was_at
		u.angle = was_angle
		var before: float = _depth(u, o)
		u.pos = now_at
		u.angle = now_angle
		if deep > before + 0.001:
			return true
	return false


func _update_unit(u, dt: float) -> void:
	if u.state == "gone":
		return
	var cav: bool = u.is_cav()

	if u.state == "routing":
		if u.run_stop:
			# run back far enough: standing, re-forming (8.6)
			u.speed_now = 0.0
			u.pace = "still"
			return
		# running away from their attackers at a jog (Game Design 8.6): out through the open
		# side first if the way back was blocked, until clear of the enemy, then back
		var way: Vector2 = _rout_dir(u)
		if u.run_to != Vector2.INF and u.pos.distance_to(u.run_to) > 1.0:
			way = (u.run_to - u.pos).normalized()   # (their men find the way out themselves: the crowd, 8.6)
		elif u.run_dir != Vector2.ZERO:
			var clear := true
			for e in units:
				if e.side != u.side and e.is_active() and _dist_to_block(e.pos, u) - e.radius() < 20.0:
					clear = false
					break
			if clear:
				u.run_dir = Vector2.ZERO
			else:
				way = u.run_dir
		if u.fleeing and u.run_to == Vector2.INF:
			way = (camp_back[u.side] * 2.0 + way).normalized()
		var was_at: Vector2 = u.pos
		var was_angle: float = u.angle
		_move_to(u, u.pos + way * 200.0, "charge", dt, true, Rules.RUN_SPEED * (4.0 if u.is_cav() else 1.0))   # (riders gallop away, as their men do: 3.4a D. Found 15 Dec 2026: the group went at a foot's run and held its fleeing riders to it, so they crawled back across the field)
		if not u.fleeing and _run_blocked(u, was_at, was_angle):
			# (8.6, decided 13 Dec 2026: at the edge of the field or one of their own groups they stop, "rather
			# than pushing soldiers off the map or overlapping into friendly grids"; stopped long enough, they re-form there)
			u.pos = was_at
			u.angle = was_angle
			u.speed_now = 0.0
			u.run_stall = RUN_STALL   # (they stop now: pressing on, their men would squeeze in among the friends' ranks)
			u.run_walled = true
		if (_out_of_sight(u) if u.fleeing else not field.in_bounds(u.pos)):
			u.state = "gone"
			_add_event_about(u, "%s have fled the field.")
		return

	# one rule for every order: an enemy in the way ends it, and they fight him there
	if not u.engaged.is_empty() and not u.col and _blocked(u):
		_order_ends(u)

	if u.col:
		# riding a route as a column (6.5); meeting an enemy, it forms line (_update_unit_solid)
		if u.engaged.is_empty():
			_ride_route(u, dt)
		return
	if u.join_with != null and u.engaged.is_empty() and _ride_to_join(u, dt):
		return

	if u.feign and u.feign_kind == "wings":
		# the ends march forward file by file while the centre holds where it is (6.4c); the
		# centre goes on as before (standing, or fighting the enemy before it)
		var want: float = u.bend_from + u.bend_add
		u.bend = minf(u.bend + u.feign_speed * dt, want)
		if u.bend >= want - 0.001:
			u.feign = false
			u.feign_there = true
			_add_event_about(u, "%s stand with their ends forward: the U is made.")
	elif u.feign:
		# Riders feigning flight (6.4): they wheel about where they stand, gallop back with their
		# backs to the enemy, and at the place wheel about again to face him; no U. A backstep U
		# (6.4a): walked backwards facing him all the way; the centre goes to the place and the
		# ends hold their ground, so the bend grows as the centre goes.
		u.state = "moving"
		var turning: bool = u.feign_kind == "feign"
		if turning and not u.feign_there and u.turn < 1.0:
			u.turn = minf(u.turn + dt / Rules.TURN_TIME, 1.0)
			u.speed_now = 0.0
			return
		if not u.feign_there:
			_move_to(u, u.feign_to, "charge", dt, true, u.feign_speed)
			var run: float = u.feign_from.distance_to(u.feign_to)
			var got: float = clampf(u.feign_from.distance_to(u.pos) / maxf(run, 0.01), 0.0, 1.0)
			u.bend = u.bend_from + u.bend_add * got
			if u.pos.distance_to(u.feign_to) < 0.05:
				u.feign_there = true
				u.speed_now = 0.0
			return
		u.speed_now = 0.0
		if turning and u.turn > 0.0:
			u.turn = maxf(u.turn - dt / Rules.TURN_TIME, 0.0)
			return
		u.feign = false
		u.withdrawing = false
		return

	# chasing (10): touching only men who run, they keep going after him, striking those they
	# reach as they go (8.2); an enemy who stands against them stops them, and they fight
	var only_runners: bool = u.chasing
	if only_runners:
		for e in u.engaged:
			if e.state != "routing":
				only_runners = false
				break
	# a man touching an enemy fights him; the rest of his group carries on with its order (3.4c rule 1,
	# decided 8 Dec 2026, built 10 Dec). The group stops and fights only when an enemy stands in
	# the way of its order (or it has none: it holds where it stands, and fights there). Carrying
	# on, the men touching him strike as they go, in their places in the ranks, and pulling away
	# costs blood as falling back does (3.4a B; your choice, 10 Dec: "Strike as they go").
	if not u.engaged.is_empty() and not u.withdrawing and not only_runners and not _carries_on(u):
		u.state = "fighting"
		u.has_move = false
		u.fight_time += dt
		u.pace = "fight"
		# along its own facing: pushing (no rests in a fight: 8.4, struck 13 Dec 2026)
		var move: float = u.push * dt
		# (giving ground is yielding when pushed: a group not pushed back closes a gap the enemy opens, as
		# a whole block, so it follows a U's centre in. Found 12 Dec 2026: it followed only by its men
		# walking off their places, loose, which the grid forbids, 3.4f)
		if not u.shield and not u.halted and u.stance != "hold" and u.push > -0.01 and u.bend <= 0.0:   # (HOLD is locked on its line and never steps forward, 7.3, 15 Dec 2026; the others close the last few metres to stand shield to shield)
			# met at a few metres: the front ranks close until they stand shield to shield
			# (each side half the gap, on top of any pushing)
			var gap := _front_gap(u)
			if gap > 0.05:
				move += minf(Rules.walk_speed(u.type) * dt, (gap - 0.05) * 0.5)
		if u.push < 0.0 and u.pushed_way != Vector2.ZERO:
			u.pos += u.pushed_way * -move   # (shoved whole, the way its pushers drive it: from its front or a side, 16 Dec 2026)
		else:
			u.pos += fight_facing(u) * move   # (the way its men face: turned to the first enemy to attack it, 16 Dec 2026)
		u.speed_now = absf(move) / dt
		return

	u.fight_time = 0.0
	if u.withdrawing and u.engaged.is_empty():
		u.withdrawing = false

	if u.chasing and (u.attack_target == null or (u.attack_target.state != "routing" and not u.attack_target.feign)):
		u.chasing = false   # he has stopped running: now it is a plain attack, or over
	if u.attack_target != null:
		var t = u.attack_target
		if t.state == "gone" or (t.state == "routing" and not t.reforming() and not u.chasing):   # (riders too let a rout go: never chase, 12 Dec 2026; a group standing to re-form is no rout, 8.6)
			u.attack_target = null
			u.chasing = false
		else:
			# march (or trot) up, and break into the charge only over the last stretch
			var gap: float = u.pos.distance_to(t.pos) - t.radius() * 0.5
			var p := "quick" if u.fast else "walk"
			if gap < float(Rules.KINDS[u.type]["charge_from"]):
				p = "charge"
			if u.form_at.is_empty() or time >= u.form_end:
				_face_target(u, t)   # (he has moved off our front: turn to him again)
			_move_to(u, t.pos, p, dt)
			u.state = "moving"
			return

	if u.has_move:
		if u.pos.distance_to(u.move_target) < 0.05:   # it stops exactly there (Game Design 6.3)
			u.has_move = false
		else:
			_move_to(u, u.move_target, "quick" if u.fast else "walk", dt)
			u.state = "moving"
			return

	u.state = "idle"
	u.speed_now = 0.0
	u.pace = "still"




## How far e is straight before u's front, along the way u faces (INF if no part of him is before
## its front). Found 10 Dec 2026: measured as the blocks' smallest overlap, an enemy off past the end
## of a group's line counted its distance along the line as a gap ahead, and the group closing
## it slid sideways into him.
func _gap_before(u, e) -> float:
	var fa: float = fight_angle(u)   # (the way its men face: 16 Dec 2026)
	var local: Vector2 = (e.pos - u.pos).rotated(-fa)
	var rel: float = e.angle - fa
	var c := absf(cos(rel))
	var s := absf(sin(rel))
	var bf: float = c * e.d * 0.5 + s * e.w * 0.5
	var bl: float = s * e.d * 0.5 + c * e.w * 0.5
	if local.x <= 0.0 or fight_w(u) * 0.5 + bl - absf(local.y) <= 0.0:
		return INF
	return local.x - fight_d(u) * 0.5 - bf

## The smallest gap between u's front and an enemy's front facing it, in metres (0 if any
## is touching or pausing; only enemies straight before it: none on its sides).
func _front_gap(u) -> float:
	var g := 0.0
	var any := false
	for t in u.touches:
		var e = t["foe"]
		# (striking his side or back with our front, we keep on him too as he moves)
		if t["edge"] != "front" or e.state == "routing" or e.loose or e.feign:
			continue   # (a loose enemy's men are not where his ranks would be. A U's centre stepping back IS followed, as a block: your drawing, 12 Dec 2026, the enemy's grid whole inside the U; men never spill out of their grid, 3.4f. Struck: the 9 Dec 2026 exception, men spilling in loose)
		var d: float = _gap_before(u, e)
		if d == INF:
			continue   # (not straight before its front: off past its end, he is no gap to close)
		if not any or d < g:
			g = d
			any = true
	return maxf(g, 0.0) if any else 0.0


## Moves toward target at a pace. A group never turns: every group faces straight at the
## enemy's side of the field all battle, whatever it does. Straight ahead it goes at the pace;
## at an angle, slower (it has to keep its ranks); backwards, still facing the enemy, at 0.6 of
## the pace (Rules.back_speed; Game Design 6.3). fixed_speed, if given, replaces the pace's speed (running men
## jog at Rules.RUN_SPEED, a crowd with no ranks to keep).
func _move_to(u, target: Vector2, pace: String, dt: float, rabble := false, fixed_speed := -1.0) -> void:
	var to: Vector2 = target - u.pos
	var d := to.length()
	if d < 0.01:
		return
	var c := cos(angle_difference(u.angle, to.angle()))
	# riders each face the way they ride (4.5): no slower sideways, and never backwards
	var riders: bool = u.is_cav()
	if riders:
		u.heading = to.angle()
	# (foot keep facing the front: straight on at the pace, straight back at 0.6 of it, square to the side at 0.45, and
	# between them along an ellipse: Rules.dir_share, 17 Dec 2026)
	var align := 1.0 if rabble or riders else Rules.dir_share(c)
	var ground: float = _ground_mult(u, to / d) if not rabble else field.ground_mult(u.pos, to / d, u.is_cav())
	var base: float = fixed_speed if fixed_speed >= 0.0 else Rules.pace_speed(u.type, pace)
	if not rabble and not riders and c < 0.0 and fixed_speed < 0.0:
		base = Rules.pace_speed(u.type, pace if pace in ["walk", "quick"] else "quick")   # (nobody charges backwards)
	var spd: float = base * ground * align
	# Horses and men need room to build up speed: a charge needs a run-up.
	var accel := 2.0 if u.is_cav() else 1.0
	u.speed_now = move_toward(u.speed_now, spd, accel * dt) if spd > u.speed_now else spd
	u.pos += to / d * minf(u.speed_now * dt, d)
	u.pace = pace


## How much the ground slows a formation going in direction dir. A formation keeps its
## line together, so it goes at the pace of its slowest part: the ground is checked at the
## middle, at both ends of the front and just ahead, and the worst counts.
func _ground_mult(u, dir: Vector2) -> float:
	var cav: bool = u.is_cav()
	var along: Vector2 = Vector2.from_angle(u.angle + PI / 2.0) * u.width() * 0.45
	var ahead: Vector2 = u.facing() * u.depth() * 0.5
	var m: float = field.ground_mult(u.pos, dir, cav)
	m = minf(m, field.ground_mult(u.pos + along + ahead, dir, cav))
	m = minf(m, field.ground_mult(u.pos - along + ahead, dir, cav))
	m = minf(m, field.ground_mult(u.pos + ahead, dir, cav))
	return m



func _rout_dir(u) -> Vector2:
	var home := Vector2(0, 1) if u.side == 0 else Vector2(0, -1)
	var dir := home
	var e = _nearest_enemy(u)
	if e != null and u.pos.distance_to(e.pos) < 800.0:
		dir += (u.pos - e.pos).normalized() * 1.2
	return dir.normalized()


# ---------------------------------------------------------------- combat (Game Design, section 8)

## (Fighting bursts and rests, 8.4: struck 13 Dec 2026, your words: "Can you remove the rest groups
## take between fighting?" Two groups face to face fight on without a break.)


## Does this touching enemy group threaten us? Only men facing us fight (8.2), so only a
## group touching us with its front counts towards the ratio that makes us run (8.5).
func _threatens(t: Dictionary) -> bool:
	return t["foe"].state != "routing" and _faces(t["foe"], t["foe_edge"])


## HOLD and PUSH (7.3; your specification of 13 Dec 2026, Part 2, built 15 Dec 2026). Neutral (no button lit), a group
## in contact stands on its line, fighting, its men stepping up into the places of the fallen, and never advances.
## HOLD: the same, and its front kills both ways at 0.5. PUSH (with its Force, 0 to 1): its front kills out at
## 1 + 0.25 Force and in at 1 + 0.15 Force (front_factor), and every time it has put out of the fight as many of
## the enemy before it as stand in one rank of the files it touches, it steps forward a rank into the ranks it has
## cleared and shoves those files back a rank, or, if they can't go back, presses into them (the squeeze, 3.4d).
## (A rank: the struck group's own rank depth, 1.5 m on foot, 2.4 m riders; your figure "~1.1 m". At a whole rank the
## files pushed back stand level with the next row of the rest, so the ties can shift onto it, Part 3.)
## Both buttons can be lit only while an enemy touches the group, on any edge; when none does any more, or it falls
## back or flees, both go dark and Force goes back to 100%. A group in shield wall can't push (4.3).
const PUSH_PACE := 0.6   # m/s: a cleared rank is stepped into, and shoved back, at about this pace (estimate)
const WHOLE_FRONT := 0.95   # the pusher covers this much of the front or more: the whole group is shoved back


func rank_step(u) -> float:
	return float(Rules.KINDS[u.type]["rank_depth"])


## Touched by an enemy who is not running, on any edge.
func in_contact(u) -> bool:
	if u.state == "gone" or u.state == "routing":
		return false
	for t in u.touches:
		if t["foe"].state != "routing":
			return true
	return false


func _stance_off(u) -> void:
	u.stance = ""
	u.force = 1.0
	u.cleared.clear()
	u.push_owed = 0.0


## Are u's selections up as it stands: ON, and not held by the shield wall (your words: "Toggling whole-group `Shield
## Wall` `ON` temporarily overrides/suspends individual ... slices") nor by running?
func sels_up(u) -> Array:
	var out: Array = []
	if u.shield or u.state == "routing" or u.sels.is_empty():
		return out
	for s in u.sels:
		if s["on"]:
			out.append(s)
	return out


func has_shields(u) -> bool:
	return not sels_up(u).is_empty()


## Each man of u turned by its selections that are up: index -> the way he faces, against the group's facing; where two
## hold the same man, the newer turns him.
func shield_men(u) -> Dictionary:
	var out := {}
	for s in sels_up(u):
		var m: Dictionary = Shell.men(u, Shell.legs_now(u, s["legs"]), sel_aim(u, s))
		for i in m:
			out[i] = m[i]
	return out


## Would some man of u be left out if these legs (kept, from the edges) were up beside its other ON selections?
## `but`: a selection not to count (the one being raised).
func _core_with(u, legs: Array, but := -1) -> bool:
	var all: Array = Shell.legs_now(u, legs)
	for s in u.sels:
		if s["on"] and int(s["id"]) != but:
			all.append_array(Shell.legs_now(u, s["legs"]))
	return Shell.core_left(u, all)


## Why selection s of u can't be raised now, or "".
func _sel_why(u, s: Dictionary) -> String:
	var why: String = Shell.why_not(u)
	if why != "":
		return why
	if not _core_with(u, s["legs"], int(s["id"])):
		return "too few men remaining"   # (your words: "leave fewer than `1` interior core row/column")
	return ""


## Each step (your edge cases, 16 Dec 2026): fleeing clears them all; falling back puts them all OFF, kept; the enemy
## one faces gone or running, that one OFF; too few men (or none left out), OFF too, the newest first.
func _update_shells() -> void:
	for u in units:
		if u.sels.is_empty():
			continue
		if u.state == "gone" or u.fleeing:
			sels_clear(u)   # (your words: "On `Flee (40%)`, clear all active shields and highlights permanently")
			continue
		var off: Array = []
		for s in u.sels:
			if not s["on"]:
				continue
			if u.state == "routing" or Shell.why_not(u) != "":
				off.append(s)   # (your words: "On `Fall Back (20%)`, automatically toggle all active slices on that group to `OFF`")
				continue
		for s in off:
			s["on"] = false
		if not off.is_empty() and u.state != "routing":
			_add_event_for(u.side, "%s lower their shield selections: %s." % [u.name, Shell.why_not(u)])
		var on: Array = sels_up(u)
		var lowered := false
		while not on.is_empty() and not _core_with(u, [], -1):
			on.pop_back()["on"] = false   # (the newest first)
			lowered = true
		if lowered:
			_add_event_for(u.side, "%s lower a shield selection: too few men remaining." % u.name)
		for s in sels_up(u):
			_track(u, s)


## What a selection faces (your words, 16 Dec 2026): "Focus Selected Enemy": "track the specific enemy group clicked by the
## player, even if another enemy walks closer"; "Lock to Closest Enemy": "whichever live, non-fleeing (`not Flee 40%`)
## enemy group is closest"; with none to face, "Hold the slice's last facing direction". Outward: each man out from his
## line. Kept as the point faced, in the group's own frame (aim), so it holds as the group moves; tracked only while up
## ("Toggling the slice `OFF` pauses tracking").
const SWITCH_CLOSER := 4.0   # metres nearer a new enemy must be to take over (your words: "at least `3–5 m` closer")


func _track(u, s: Dictionary) -> void:
	var mode: String = s.get("mode", "out")
	var t = null
	if mode == "focus":
		t = unit_by_id(int(s["target"])) if int(s["target"]) >= 0 else null
		if t != null and (t.state == "gone" or t.fleeing):
			t = null   # (your words: "When using `Focus Selected Enemy` and that target enters `Flee (40%)` or is wiped out, hold last facing")
	elif mode == "closest":
		var at: Vector2 = Shell.centre(u, Shell.legs_now(u, s["legs"]))
		var cur = unit_by_id(int(s.get("cur", -1))) if int(s.get("cur", -1)) >= 0 else null
		if cur != null and (cur.state == "gone" or cur.fleeing or cur.side == u.side):
			cur = null
		var best = null
		var bd := INF
		for e in units:
			if e.side == u.side or e.state == "gone" or e.fleeing or not e.seen[u.side]:
				continue   # (falling back still counts: "still tracking enemies in `Fall Back (20%)`")
			var d: float = _dist_to_block(at, e)
			if d < bd:
				bd = d
				best = e
		if cur != null and best != cur and bd > _dist_to_block(at, cur) - SWITCH_CLOSER:
			best = cur   # (not near enough closer to take over: no flipping back and forth)
		t = best
		s["cur"] = t.id if t != null else -1
	if t != null:
		var l: Vector2 = (t.pos - u.pos).rotated(-u.angle)
		s["aim"] = [snappedf(l.x, 0.25), snappedf(l.y, 0.25)]


## The point a selection's men face, in the world, or INF: outward (Outward, or nothing faced yet).
func sel_aim(u, s: Dictionary) -> Vector2:
	if String(s.get("mode", "out")) == "out":
		return Vector2.INF
	var a: Array = s.get("aim", [])
	if a.size() != 2:
		return Vector2.INF
	return u.pos + Vector2(float(a[0]), float(a[1])).rotated(u.angle)


## Its selections gone for good (fleeing; split, joined, new ranks or broken apart: the grid is another).
## ... and its seam with them where its grid is another (new ranks, split, joined).
func _grid_new(u) -> void:
	sels_clear(u)
	_seam_clear(u)


func sels_clear(u) -> void:
	for s in u.sels:
		pinned.erase(_pin_key(u, int(s["id"])))
	u.sels = []


func _update_push() -> void:
	for u in units:
		u.push = 0.0
		if not in_contact(u):
			if u.stance != "" or u.force != 1.0 or not u.cleared.is_empty() or u.push_owed > 0.0:
				_stance_off(u)
			if u.state == "gone" or u.state == "routing":
				u.pushed_owed = 0.0
				u.sb_owed.fill(0.0)
				u.ss_owed.fill(0.0)
				u.fpush_owed.fill(0.0)
		elif u.shield and u.stance == "push":
			_stance_off(u)
	var v := PUSH_PACE * Rules.STEP
	for u in units:
		if u.state == "gone":
			continue
		# the stair-step seam (Part 3), both ways on one grid: the pushed files step back and the pushed rows aside, the
		# files first and the rows second each step (your words: "update `shift_back` first and `shift_side` second");
		# out of the fight they walk back into line
		if u.state != "routing" and seam_moving(u):
			_seam_walk(u, v)
			if _seam_through(u):
				continue
		elif (not u.sb.is_empty() or not u.fpush.is_empty()) and (not in_contact(u) or u.state == "routing"):
			_seam_recover(u, Rules.walk_speed(u.type) * Rules.STEP)   # (seam recovery, Part 3.5)
		if u.state == "routing" or u.feign or u.bend > 0.0:
			continue
		if u.pushed_owed > 0.0:
			var back: float = minf(v, u.pushed_owed)
			u.pushed_owed -= back
			u.push = -back / Rules.STEP
		elif u.push_owed > 0.0 and u.stance == "push" and not u.shield:
			var on: float = minf(v, u.push_owed)
			u.push_owed -= on
			u.push = on / Rules.STEP


const CLEAR_SHARE := 0.75   # a rank is cleared when this share of the contacted files' (or rows') men are out (16 Dec 2026)
const SEAM_MIN := 50        # a corner pocket smaller than this stays tied on rather than breaking off (16 Dec 2026)


## The men of a pusher put some of b's men out on the edge of b it strikes, b's front or a side as its men face (your words:
## "When two enemies shove the same block from the front and a side at the same time"): three in four of one rank of the
## files (or, on a side, the rows) of b it touches cleared, it steps in and shoves them away from it. Covering (nearly) the
## whole edge, the whole group goes; covering a part, only those files (or rows), as one block: the stair-step seam.
func _clearing(b, a, out: float) -> void:
	if a.stance == "push" and not a.shield and out > 0.0 and Shapes.listed(b.formation) and not shape_walking(b):
		_shape_clearing(b, a, out)
		return
	if a.stance != "push" or a.shield or out <= 0.0 or (b.formation != "line" and b.formation != "column"):
		return
	var k: int = _quarter_toward(b, a)   # (the edge of b's block he stands at: 0 front, 2 rear, 1 right, -1 left)
	if absi(wrapi(k - b.face_q, -1, 3)) == 2:
		return   # (at the back of b's men: no push, only blows)
	_seam_size(b)
	var files: bool = k == 0 or k == 2   # (at its front or rear: its files are shoved; at a side its rows)
	var span: Vector2i = _block_span(b, a, files)
	var g := Vector2i(b.sb.size(), b.ss.size())
	var across: int = g.x if files else g.y
	var lines: int = span.y - span.x   # (files or rows he touches)
	if lines < 1:
		return
	var men: float = float(lines) * minf(1.0, b.men / maxf(float(g.x * g.y), 1.0)) if files else float(lines)
	var whole: bool = float(lines) >= float(across) * WHOLE_FRONT
	var c: float = float(a.cleared.get(b.id, 0.0)) + out
	var step: float = rank_step(b) if files else float(Rules.KINDS[b.type]["frontage"])
	var way: Vector2 = Vector2.from_angle(b.angle + [0.0, -PI * 0.5, PI, PI * 0.5][wrapi(k, 0, 4)] + PI)   # (away from him)
	while c >= men * CLEAR_SHARE:
		c -= men * CLEAR_SHARE
		a.push_owed += step
		if whole:
			if not _blocked_behind(b, a, 0.0, way):
				var w: Vector2 = b.pushed_way * b.pushed_owed + way * step
				b.pushed_owed = w.length()
				b.pushed_way = w.normalized()
		else:
			var sgn: float = 1.0 if k == 0 or k == -1 else -1.0   # (back, or toward its right, above 0)
			var arr: PackedFloat32Array = b.sb if files else b.ss
			var owed: PackedFloat32Array = b.sb_owed if files else b.ss_owed
			var most := 0.0
			for i in range(span.x, span.y):
				most = maxf(most, absf(arr[i] + owed[i]))
			if not _blocked_behind(b, a, most, way):
				for i in range(span.x, span.y):
					owed[i] += sgn * step
				if files:
					b.sb_owed = owed
				else:
					b.ss_owed = owed
				_seam_guard(b)
	a.cleared[b.id] = c


## The seam's lists sized to b's grid now (files, rows), kept as they were where they still fit.
func _seam_size(b) -> void:
	var g := FootSplit.grid(b)
	if b.sb.size() != g.x:
		b.sb.resize(g.x)
		b.sb_owed.resize(g.x)
	if b.ss.size() != g.y:
		b.ss.resize(g.y)
		b.ss_owed.resize(g.y)


## The files (files true) or rows of b's block that a's block stands before, as [first, last + 1].
func _block_span(b, a, files: bool) -> Vector2i:
	var rot: float = b.angle + PI / 2.0
	var lo := INF
	var hi := -INF
	for c in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]:
		var p: Vector2 = a.pos + Vector2(c.x * a.w, c.y * a.d).rotated(a.angle + PI / 2.0)
		var l: Vector2 = (p - b.pos).rotated(-rot)
		var x: float = l.x if files else l.y
		lo = minf(lo, x)
		hi = maxf(hi, x)
	var n: int = b.sb.size() if files else b.ss.size()
	var sp: float = float(Rules.KINDS[b.type]["frontage"] if files else Rules.KINDS[b.type]["rank_depth"])
	var half: float = (b.w if files else b.d) * 0.5
	var i0: int = clampi(floori((clampf(lo, -half, half) + half) / sp + 0.001), 0, n)
	var i1: int = clampi(ceili((clampf(hi, -half, half) + half) / sp - 0.001), 0, n)
	return Vector2i(i0, i1)


## Is any of u's seam still being shoved (its files or rows walking to where they are pushed)?
func seam_moving(u) -> bool:
	for x in u.sb_owed:
		if x != 0.0:
			return true
	for x in u.fpush_owed:
		if x != 0.0:
			return true
	for x in u.ss_owed:
		if x != 0.0:
			return true
	return false


## The pushed files and rows walk on to where they are pushed, at the pace of a push: the files first, then the rows.
func _seam_walk(u, v: float) -> void:
	for arr in [["sb", "sb_owed"], ["ss", "ss_owed"], ["fpush", "fpush_owed"]]:
		var a: PackedFloat32Array = u.get(arr[0])
		var o: PackedFloat32Array = u.get(arr[1])
		for i in o.size():
			if o[i] != 0.0:
				var d: float = clampf(o[i], -v, v)
				o[i] -= d
				a[i] += d
		u.set(arr[0], a)
		u.set(arr[1], o)
	# a man held short of his shift steps on when his cell is free again (the corner guard)
	for key in u.seam_hold.keys():
		var h: Vector2 = u.seam_hold[key]
		var to: Vector2 = h.move_toward(Vector2.ZERO, v)
		u.seam_hold[key] = to
		if _seam_clash(u):
			u.seam_hold[key] = h
		elif to == Vector2.ZERO:
			u.seam_hold.erase(key)


## Out of the fight the pushed files and rows walk back into line (Part 3.5).
func _seam_recover(u, v: float) -> void:
	for arr in [["sb", "sb_owed"], ["ss", "ss_owed"], ["fpush", "fpush_owed"]]:
		var a: PackedFloat32Array = u.get(arr[0])
		for i in a.size():
			a[i] = move_toward(a[i], 0.0, v)
		u.set(arr[0], a)
		(u.get(arr[1]) as PackedFloat32Array).fill(0.0)
	u.seam_hold.clear()
	var still := false
	for x in u.sb:
		still = still or x != 0.0
	for x in u.ss:
		still = still or x != 0.0
	for x in u.fpush:
		still = still or x != 0.0
	if not still:
		u.sb = PackedFloat32Array()
		u.fpush = PackedFloat32Array()
		u.fpush_owed = PackedFloat32Array()
		u.ss = PackedFloat32Array()
		u.sb_owed = PackedFloat32Array()
		u.ss_owed = PackedFloat32Array()


## Where each man of u stands at the end of its seam's shoving, by cell: file + row * files -> [file, row] of the grid,
## in whole files and rows, held men short.
func _seam_cells(u) -> Dictionary:
	var g := Vector2i(u.sb.size(), u.ss.size())
	var fr := float(Rules.KINDS[u.type]["frontage"])
	var rd := float(Rules.KINDS[u.type]["rank_depth"])
	var out := {}
	var n: int = u.count()
	for i in n:
		var c: int = i % maxi(g.x, 1)
		var r: int = i / maxi(g.x, 1)
		if c >= g.x or r >= g.y:
			continue
		var h: Vector2 = u.seam_hold.get(c + r * g.x, Vector2.ZERO)
		var x: float = float(c) + (u.ss[r] + u.ss_owed[r] - h.x) / fr
		var y: float = float(r) + (u.sb[c] + u.sb_owed[c] - h.y) / rd
		out[c + r * g.x] = Vector2(x, y)
	return out


## Would two of u's men end on one spot (closer than a man's width: your words, "never let two soldiers share a cell or
## compress below minimum body spacing")?
func _seam_clash(u) -> bool:
	var seen := {}
	for p in _seam_cells(u).values():
		var key := Vector2i(roundi(p.x * 2.0), roundi(p.y * 2.0))
		if seen.has(key):
			return true
		seen[key] = true
	return false


## The corner guard (your words: "If the target inner cell is already occupied by a neighbor pushed along the other axis,
## hold the incoming step for that cell until space opens rather than overlapping or jumping"): a man whose shoving would
## take him onto a spot another man ends on is held short of it, where he stood, until it is free; and so on for any man
## whose spot that one now keeps.
func _seam_guard(u) -> void:
	var fr := float(Rules.KINDS[u.type]["frontage"])
	var rd := float(Rules.KINDS[u.type]["rank_depth"])
	var g := Vector2i(u.sb.size(), u.ss.size())
	for pass_no in u.count():
		var cells: Dictionary = _seam_cells(u)
		var at := {}
		var held := false
		for key in cells.keys():
			var p: Vector2 = cells[key]
			var spot := Vector2i(roundi(p.x * 2.0), roundi(p.y * 2.0))
			if not at.has(spot):
				at[spot] = key
				continue
			# two on one spot: the one shoved further from his own place is the one coming in; he is held where he was
			var other: int = at[spot]
			var mine: Vector2 = p - Vector2(key % g.x, key / g.x)
			var theirs: Vector2 = (cells[other] as Vector2) - Vector2(other % g.x, other / g.x)
			var who: int = key if mine.length() >= theirs.length() else other
			var d: Vector2 = (cells[who] as Vector2) - Vector2(who % g.x, who / g.x)
			var h: Vector2 = u.seam_hold.get(who, Vector2.ZERO)
			u.seam_hold[who] = h + Vector2(d.x * fr, d.y * rd)
			at[spot] = key if who == other else other
			held = true
		if not held:
			return


## Something stands close the way b would be shoved (one of its own, or another enemy, or the field's edge), so that
## shoved a rank it would walk into it: then it isn't shoved, it is pressed (the squeeze, 3.4d). `already`: metres it (or
## its pushed files or rows) stand off already; `way`: the way it is shoved.
func _blocked_behind(b, by, already: float, way: Vector2) -> bool:
	var to: Vector2 = b.pos + way * (already + rank_step(b))
	var reach: float = absf(way.dot(b.facing())) * b.d * 0.5 + absf(way.dot(b.facing().orthogonal())) * b.w * 0.5
	if not field.in_bounds(to + way * reach):
		return true
	var was: Vector2 = b.pos
	for o in units:
		if o == b or o == by or o.state == "gone" or o.state == "routing":
			continue
		if o.pos.distance_to(b.pos) > Vector2(b.w, b.d).length() + Vector2(o.w, o.d).length() + already:
			continue
		b.pos = to
		var deep: float = _depth(b, o)
		b.pos = was
		if deep > -0.3 and deep > _depth(b, o) + 0.001:
			return true
	return false


## Pushed through (Part 3.4, both ways, 16 Dec 2026): files pushed back past its last row, or rows pushed aside past its
## outer file, have nothing of the rest left to hold on to; the ties snap and the group breaks apart, each part its own
## group with its own grid, banner, colour, name, general and danger bar. Each part keeps its share of the men it had when
## the fight began and of those lost since, so no part's danger bar starts afresh. They can join again (6.6c). Both at once:
## the corner pocket cut off both ways breaks off too, unless it has fewer than SEAM_MIN men (then it stays on its files'
## part, tied on). Returns whether it broke.
func _seam_through(u) -> bool:
	if Shapes.listed(u.formation):
		return _shape_through(u)
	var g := FootSplit.grid(u)
	if u.sb.size() != g.x or u.ss.size() != g.y:
		return false
	var cut_f: Array = []
	var cut_r: Array = []
	for c in g.x:
		cut_f.append(absf(u.sb[c]) >= u.depth() - 0.01)
	for r in g.y:
		cut_r.append(absf(u.ss[r]) >= u.width() - 0.01)
	var fs: Array = _runs(cut_f)
	var rs: Array = _runs(cut_r)
	if fs.size() < 2 and rs.size() < 2:
		return false
	if fs.size() >= 2 and rs.size() >= 2:
		# both ways at once: a corner pocket (files cut and rows cut) breaks off only with SEAM_MIN men or more
		for f in fs:
			for r in rs:
				if f[2] and r[2] and (f[1] - f[0]) * (r[1] - r[0]) < SEAM_MIN:
					rs = [[0, g.y, false]]
	var parts: Array = []
	for f in fs:
		for r in rs:
			parts.append([f[0], f[1], r[0], r[1]])
	if parts.size() < 2:
		return false
	var n0: float = u.fight_n0
	var men0: float = u.men
	var bar0: float = u.bar
	var at0: Vector2 = u.pos
	var rot0: float = u.angle + PI / 2.0
	var fr := float(Rules.KINDS[u.type]["frontage"])
	var rd := float(Rules.KINDS[u.type]["rank_depth"])
	var sb0: PackedFloat32Array = u.sb.duplicate()
	var ss0: PackedFloat32Array = u.ss.duplicate()
	var before: Array = units.duplicate()
	var q0: int = u.face_q
	_seam_clear(u)
	end_manoeuvre(u, "the enemy has broken them in two")
	_split_foot(u, {"grid": [g.x, g.y], "parts": parts, "forced": true})
	var made: Array = [u]
	for x in units:
		if not (x in before):
			made.append(x)
	if made.size() < 2:
		return false
	for x in made:
		var share: float = x.men / maxf(men0, 1.0)
		x.fight_n0 = n0 * share
		x.bar = bar0
		x.stance = ""
		x.force = 1.0
		x.cleared.clear()
		x.push_owed = 0.0
		x.pushed_owed = 0.0
		x.face_q = q0   # (its men still face the way they faced)
		_seam_clear(x)
		# (each part stands where its files and rows were pushed to)
		var l: Vector2 = (x.pos - at0).rotated(-rot0)
		var c: int = clampi(floori((l.x + g.x * fr * 0.5) / fr), 0, g.x - 1)
		var r: int = clampi(floori((l.y + g.y * rd * 0.5) / rd), 0, g.y - 1)
		var off := Vector2(ss0[r] if r < ss0.size() else 0.0, sb0[c] if c < sb0.size() else 0.0)
		x.pos += off.rotated(rot0)
		x.move_target = x.pos
	_add_event_for(u.side, "%s are pushed through: the files or rows pushed away are cut off from the rest, and the group breaks apart into %s." % [made[0].name, ", ".join(made.map(func(x): return x.name))])
	return true


## The seam on a shape (0.6 step 4, your words: "If a deeper enemy PUSH block shoves part of a U-Shape, Circle, or custom
## drawn formation backward ... the exact same v0.5 Cascading Seam Lock-In & Forced Break triggers"): the files a pusher
## touches (each a front man and the men behind him) are shoved back a rank, each along the way its men face, when three in
## four of one rank of them are out (CLEAR_SHARE). Touching nearly all of b's front men that face him (WHOLE_FRONT), the
## whole group goes back, as a Line does. A file any of whose men would be shoved closer to another of b's men than shoulder to shoulder (a
## Circle's files meet in its middle) isn't shoved: it is pressed (the squeeze, 3.4d).
func _shape_clearing(b, a, out: float) -> void:
	var sh: Dictionary = b.shape_now()
	var n: int = b.count()
	var pos: PackedVector2Array = sh["pos"]
	var face: PackedFloat32Array = sh["face"]
	var bh: PackedInt32Array = sh["bh"]
	var fm: PackedByteArray = sh["fm"]
	if pos.size() != n:
		return
	if b.fpush.size() != n:
		b.fpush.resize(n)
		b.fpush_owed.resize(n)
	var rot: float = b.angle + PI * 0.5
	var at_a: Vector2 = (a.pos - b.pos).rotated(-rot)
	# his front men facing him; of them, the files he stands before (as a Line's files across his width, _block_span)
	var facing := 0
	var heads := PackedInt32Array()
	var side_a: Vector2 = a.facing().orthogonal()
	for i in n:
		if fm[i] == 1:
			var fw := Vector2(sin(face[i]), -cos(face[i]))
			var here: Vector2 = pos[i] - fw * b.fpush[i]
			if fw.dot((at_a - here).normalized()) > 0.5:
				facing += 1
				if absf((b.pos + here.rotated(rot) - a.pos).dot(side_a)) <= a.w * 0.5:
					heads.append(i)
	if heads.is_empty():
		return
	var mean := Vector2.ZERO
	for h in heads:
		mean += Vector2(sin(face[h]), -cos(face[h]))
	var way: Vector2 = (-mean.normalized()).rotated(rot) if mean.length() > 0.01 else (b.pos - a.pos).normalized()
	var whole: bool = float(heads.size()) >= float(maxi(facing, 1)) * WHOLE_FRONT
	var c: float = float(a.cleared.get(b.id, 0.0)) + out
	var step: float = rank_step(b)
	while c >= float(heads.size()) * CLEAR_SHARE:
		c -= float(heads.size()) * CLEAR_SHARE
		a.push_owed += step
		if whole:
			if not _blocked_behind(b, a, 0.0, way):
				var w: Vector2 = b.pushed_way * b.pushed_owed + way * step
				b.pushed_owed = w.length()
				b.pushed_way = w.normalized()
			continue
		var most := 0.0
		for h in heads:
			most = maxf(most, b.fpush[h] + b.fpush_owed[h])
		if _blocked_behind(b, a, most, way):
			continue
		# the block shoved: every man of b standing before him (across his width) and facing him, front to back, as a Line's
		# files before him are (the files of a shape run slantwise where its ranks are staggered, so they are taken by where
		# the men stand, not by who stands behind whom)
		var block: Array = []
		var in_block := {}
		for i in n:
			var fw := Vector2(sin(face[i]), -cos(face[i]))
			var here: Vector2 = pos[i] - fw * (b.fpush[i] + b.fpush_owed[i])
			if fw.dot((at_a - here).normalized()) > 0.5 and absf((b.pos + here.rotated(rot) - a.pos).dot(side_a)) <= a.w * 0.5:
				block.append(i)
				in_block[i] = true
		# shoulder to shoulder is allowed (your words: never "compress below minimum body spacing"); a block that would bring
		# one of its men closer than that to another, as a Circle's files meeting in its middle would, is pressed instead
		var room: float = Bodies.FOOT_BODY.x * 2.0 - 0.01
		var cell := {}
		for j in n:
			var at: Vector2 = pos[j] - Vector2(sin(face[j]), -cos(face[j])) * (b.fpush[j] + b.fpush_owed[j])
			var key := Vector2i(floori(at.x), floori(at.y))
			if not cell.has(key):
				cell[key] = []
			cell[key].append(j)
		var free := true
		for m in block:
			var bm := Vector2(sin(face[m]), -cos(face[m]))
			var was: Vector2 = pos[m] - bm * (b.fpush[m] + b.fpush_owed[m])
			var to: Vector2 = was - bm * step
			for dy in range(-2, 3):
				for dx in range(-2, 3):
					for j in cell.get(Vector2i(floori(was.x), floori(was.y)) + Vector2i(dx, dy), []):
						if j == m:
							continue
						var bj := Vector2(sin(face[j]), -cos(face[j]))
						var oj: Vector2 = pos[j] - bj * (b.fpush[j] + b.fpush_owed[j])
						var nj: Vector2 = oj - bj * step if in_block.has(j) else oj
						var d: float = to.distance_to(nj)
						if d < room and d < was.distance_to(oj) - 0.001:
							free = false
							break
					if not free:
						break
				if not free:
					break
			if not free:
				break
		if free:
			for j in block:
				b.fpush_owed[j] += step
	a.cleared[b.id] = c


## Pushed through, on a shape (Part 3.4, 0.6 step 4): files shoved back till nothing of the rest stands within reach of them
## (1.9 m: the man beside, behind or slantwise) are cut off; the shape breaks into the pieces left, each its own group standing
## where its men are, in the shape they stood in (its places under them, as when a walk into a shape is struck). A piece
## smaller than SEAM_MIN stays tied on to the piece nearest it. Returns whether it broke.
func _shape_through(u) -> bool:
	var n: int = u.count()
	if u.fpush.size() != n or n < 2:
		return false
	var deep := 0.0
	for x in u.fpush:
		deep = maxf(deep, x)
	if deep < rank_step(u):
		return false
	var sh: Dictionary = u.shape_now()
	var pos: PackedVector2Array = sh["pos"]
	var face: PackedFloat32Array = sh["face"]
	if pos.size() != n:
		return false
	var p := PackedVector2Array()
	p.resize(n)
	for i in n:
		p[i] = pos[i] - Vector2(sin(face[i]), -cos(face[i])) * u.fpush[i]
	var comp := _pieces(p, 1.9)
	var count := {}
	for i in n:
		count[comp[i]] = int(count.get(comp[i], 0)) + 1
	if count.size() < 2:
		return false
	# small pieces stay on the nearest big one
	var big := {}
	for k in count:
		if count[k] >= SEAM_MIN:
			big[k] = true
	if big.size() < 2:
		return false
	for i in n:
		if big.has(comp[i]):
			continue
		var best := INF
		var to: int = comp[i]
		for j in n:
			if big.has(comp[j]) and p[i].distance_squared_to(p[j]) < best:
				best = p[i].distance_squared_to(p[j])
				to = comp[j]
		comp[i] = to
	var at: PackedFloat32Array = bodies.men_now(u)
	if at.size() != n * 3:
		return false
	var lists := {}
	for i in n:
		if not lists.has(comp[i]):
			lists[comp[i]] = []
		lists[comp[i]].append(i)
	var keys: Array = lists.keys()
	keys.sort()
	var specs: Array = []
	for k in keys:
		var idx := PackedInt32Array(lists[k])
		var lo := Vector2(INF, INF)
		var hi := -lo
		for i in idx:
			lo = lo.min(Vector2(at[i * 3], at[i * 3 + 1]))
			hi = hi.max(Vector2(at[i * 3], at[i * 3 + 1]))
		specs.append({"idx": idx, "wide": maxi(1, idx.size() / maxi(u.ranks, 1)), "centre": (lo + hi) * 0.5})
	var n0: float = u.fight_n0
	var men0: float = u.men
	var bar0: float = u.bar
	var before: Array = units.duplicate()
	var faces := {}
	for i in n:
		faces[i] = face[i]
	_seam_clear(u)
	end_manoeuvre(u, "the enemy has broken them in two")
	_make_parts(u, at, specs, true)
	var made: Array = [u]
	for x in units:
		if not (x in before):
			made.append(x)
	if made.size() < 2:
		return false
	# each piece in the shape it stood in, its places under its men; its share of the fight so far (as Part 3.4)
	for s in specs.size():
		var idx: PackedInt32Array = specs[s]["idx"]
		var x = null
		for m in made:
			if m.count() == idx.size() and (m.pos as Vector2).distance_to(specs[s]["centre"]) < 0.01:
				x = m
		if x == null:
			continue
		var lp := PackedVector2Array()
		var lf := PackedFloat32Array()
		for i in idx:
			lp.append((Vector2(at[i * 3], at[i * 3 + 1]) - x.pos).rotated(-(x.angle + PI * 0.5)))
			lf.append(faces[i])
		x.free = Shapes.free_full(lp, lf)
		x.formation = "free"
		x.shape_n = idx.size()
		x.shape_left = PackedInt32Array(range(idx.size()))
		x.shape_ver += 1
		x.wide = 0
		x.w = x.width()
		x.d = x.depth()
		var share: float = x.men / maxf(men0, 1.0)
		x.fight_n0 = n0 * share
		x.bar = bar0
		x.stance = ""
		x.force = 1.0
		x.cleared.clear()
		x.push_owed = 0.0
		x.pushed_owed = 0.0
		_seam_clear(x)
	_add_event_for(u.side, "%s are pushed through: the files pushed back are cut off from the rest, and the group breaks apart into %s." % [made[0].name, ", ".join(made.map(func(x): return x.name))])
	return true


## Which piece each point is in, points within `reach` of each other in one piece.
static func _pieces(p: PackedVector2Array, reach: float) -> PackedInt32Array:
	var n := p.size()
	var cell := {}
	for i in n:
		var c := Vector2i(floori(p[i].x / reach), floori(p[i].y / reach))
		if not cell.has(c):
			cell[c] = []
		cell[c].append(i)
	var comp := PackedInt32Array()
	comp.resize(n)
	comp.fill(-1)
	var k := 0
	for s in n:
		if comp[s] >= 0:
			continue
		comp[s] = k
		var todo := [s]
		while not todo.is_empty():
			var i: int = todo.pop_back()
			var c := Vector2i(floori(p[i].x / reach), floori(p[i].y / reach))
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					for j in cell.get(c + Vector2i(dx, dy), []):
						if comp[j] < 0 and p[i].distance_to(p[j]) <= reach:
							comp[j] = k
							todo.append(j)
		k += 1
	return comp


## Runs of the same in a list of true/false: [first, last + 1, value] each.
func _runs(cut: Array) -> Array:
	var out: Array = []
	var i := 0
	while i < cut.size():
		var j := i
		while j < cut.size() and cut[j] == cut[i]:
			j += 1
		out.append([i, j, cut[i]])
		i = j
	return out


## No seam: every file and row in line.
func _seam_clear(u) -> void:
	u.fpush = PackedFloat32Array()
	u.fpush_owed = PackedFloat32Array()
	u.sb = PackedFloat32Array()
	u.ss = PackedFloat32Array()
	u.sb_owed = PackedFloat32Array()
	u.ss_owed = PackedFloat32Array()
	u.seam_hold = {}


## The most any of u's files or rows stand off their places (m).
func seam_most(u) -> float:
	var m := 0.0
	for x in u.fpush:
		m = maxf(m, absf(x))
	for x in u.sb:
		m = maxf(m, absf(x))
	for x in u.ss:
		m = maxf(m, absf(x))
	return m


## Men put out of the fight (8.2, 8.3). Each enemy man in contact puts out k of ours a minute,
## k by the edge of ours he touches; only men facing the enemy fight, so an enemy touching us
## with his side or back hurts nobody. Running men are cut down at the chasing rate. Nothing
## is random: fractions of a man carry over from step to step.
func _resolve_combat(dt: float) -> void:
	for u in units:
		if u.state == "gone":
			continue
		if u.crushed > 0.0:
			_lose(u, u.crushed, 1.0)   # crushed to death, each man by the pressure on him (3.4d, 11 Dec 2026)
			u.crushed = 0.0
		for t in u.touches:
			var foe = t["foe"]
			if foe.state == "routing" or not _faces(foe, t["foe_edge"]):
				continue
			var k: float
			var dead: float
			if u.state == "routing":
				k = Rules.KILL_CHASE_RIDER if foe.is_cav() else Rules.KILL_CHASE_FOOT
				dead = Rules.DEAD_OTHER
			else:
				var edge := _edge_for(u, t["edge"])
				k = _kill(u, edge, true, foe, false, false, front_factor(u, foe, t))
				dead = Rules.DEAD_FRONT if edge == "front" else Rules.DEAD_OTHER
			var out: float = float(t["foe_men"]) * k * dt / 60.0
			_lose(u, out, dead)
			if u.state != "routing" and t["edge"] in ["front", "side"] and t["foe_edge"] == "front":
				_clearing(u, foe, out)   # (PUSH: a rank cleared, they step in, 7.3; at its front or a side, 16 Dec 2026)


## Arrows (Game Design 9, 9.1, 9.2). Archers shoot only where they were ordered: at one group, or
## into a fire box on the ground; only standing, with nobody touching them, and never past 300 m.
## Each man 6 shots a minute; each arrow's chance by range, by the row it is shot from, by the
## target's shields and the side the arrows come from, horse or foot, and the target's depth
## (arrow_chance). A minute of shooting uses a minute of their arrows; resting (not fighting, not
## fleeing) they get 0.40 of a minute back each minute. Emptied, no shooting till a minute's worth
## is back.
func _ranged(dt: float) -> void:
	for u in units:
		u.arrow_exp = 0.0
		if u.cover:
			# shields up while the arrows come; down 10 s after the last, or when it comes to blows
			# or runs (9.1). They go on with their orders all the while (9.2).
			u.arrow_quiet += dt
			if u.arrow_quiet >= Rules.COVER_QUIET or not u.touches.is_empty() or u.state == "routing" or u.state == "gone":
				u.cover = false
	for u in units:
		u.shooting = false
		if float(u.stats["range"]) <= 0.0 or u.state == "gone":
			continue
		if u.state == "routing" and not u.fire_box.is_empty():
			u.fire_box = {}   # (falling back or fleeing: the box is dropped, 9.2)
		if not u.ammo_lock and u.ammo > 0.0 and u.state == "idle" and u.touches.is_empty():
			if not u.fire_box.is_empty():
				_shoot_box(u, dt)
		_arrows_left(u, dt)
	_spawn_volleys(dt)   # (the arrows you see, 7.5)


## Into their fire box (9.2): every group with men inside it, friend or enemy, takes the arrows,
## thinned when the box is bigger than 6 m² an archer, and shared by the men inside: a group's
## part is its men inside over its men, or over all the men inside if more. An empty box still
## uses arrows.
func _shoot_box(u, dt: float) -> void:
	var box: Dictionary = u.fire_box
	if box_reach(u, box) > Rules.ARROW_FAR + 0.5:
		return
	u.shooting = true
	var dense := minf(1.0, u.men * Rules.BOX_DENSE / maxf(float(box["w"]) * float(box["d"]), 1.0))
	var in_men := {}
	var all_in := 0.0
	for g in units:
		if g.state == "gone":
			continue
		var c: Vector2 = men_in_box(g, box)
		if c.x > 0.0:
			in_men[g] = c
			all_in += c.x
	var d: float = u.pos.distance_to(box["pos"])
	for g in in_men:
		var c: Vector2 = in_men[g]
		_arrows_on(u, g, arrow_chance(u, g, d) * dense * c.x / maxf(c.y, all_in), dt)


## Men u's arrows put out of t this step, at chance c an arrow; and, for t's danger bar, what they
## will put out while the arrows last (at most the bar's 15 minutes: 8.5, 9.2).
func _arrows_on(u, t, c: float, dt: float) -> void:
	var per_min: float = u.men * Rules.SHOTS_PER_MIN * c
	_lose(t, per_min * dt / 60.0, Rules.DEAD_FRONT)
	t.arrow_exp += per_min * minf(Rules.BAR_HORIZON / 60.0, u.ammo)
	_under_arrows(t)


## The arrows used and got back this step (9.2).
func _arrows_left(u, dt: float) -> void:
	if u.shooting:
		u.ammo = maxf(u.ammo - dt / 60.0, 0.0)
		if u.ammo <= 0.0:
			u.ammo_lock = true
			u.fire_box = {}
			_add_event_about(u, "%%s are out of arrows: they can shoot again once a minute's worth is back (%s)." % Rules.mm_ss(Rules.AMMO_LOCK / Rules.AMMO_REFILL))
	elif u.touches.is_empty() and not u.fleeing and u.ammo < Rules.AMMO_FULL:
		u.ammo = minf(u.ammo + Rules.AMMO_REFILL * dt / 60.0, Rules.AMMO_FULL)
		if u.ammo_lock and u.ammo >= Rules.AMMO_LOCK - 1e-9:
			u.ammo_lock = false
			if u.is_active():
				_add_event_about(u, "%s have arrows again.")


# ---------------------------------------------------------------- arrows you can see (7.5, Part 5)
# Your words (13 Dec 2026): "spawn Live Archers × 0.10 visual arrow streaks per second ... flying from the live archers'
# positions to random landing points inside the target group's grid or active fire-box boundaries"; within 133 m the
# front 3 rows "launch low, fast, flat-arcing arrow streaks", rows 4+ "high-arcing arrows overhead"; 133-300 m all
# "tall, parabolic arcing"; they "stick briefly into the grass/shields for 3 to 5 seconds before fading out"; they show
# when shot by groups you see or landing where you see, "without revealing hidden enemy groups"; all on the battle's
# own clock. Only a picture: the arrows that put men out are worked out as before (_shoot_box), each fraction of a man
# carried over step to step, so none is lost on a short step. Their own dice, so the battle stays the same.

const FLAT_SPEED := 60.0     # m/s, an arrow shot straight (estimate)
const GRAVITY := 9.8
const STICK := Vector2(3.0, 5.0)   # seconds an arrow stays stuck, then fades
const FLIGHTS_MAX := 12000   # (a picture only: past this many in the air or stuck, the oldest go)
var flights: Array = []      # each: [from, to, t0, flight time, apex height, gone at, seen whole]
var _volley_rng := RandomNumberGenerator.new()
var _volley_acc := {}        # group id -> arrows owed to the picture
var _volley_view: Node2D = null


## The arrows loosed over dt by every group shooting: Live Archers × 0.10 a second.
func _spawn_volleys(dt: float) -> void:
	if dt <= 0.0:
		return
	if not flights.is_empty() and (float(flights[0][5]) <= time or flights.size() > FLIGHTS_MAX):
		flights = flights.filter(func(a): return float(a[5]) > time).slice(-FLIGHTS_MAX)
	for u in units:
		if not u.shooting or u.fire_box.is_empty() or u.state == "gone":
			_volley_acc.erase(u.id)
			continue
		var owed: float = float(_volley_acc.get(u.id, 0.0)) + u.men * Rules.SHOTS_PER_MIN / 60.0 * dt
		var n := int(owed)
		_volley_acc[u.id] = owed - n
		if n <= 0:
			continue
		var own: bool = u.side == me or u.spotted
		var box: Dictionary = u.fire_box
		var lands_seen: bool = own or _ground_seen(box["pos"])
		if not own and not lands_seen:
			continue
		var at: PackedFloat32Array = bodies.crowd.bodies(u.id) if bodies != null else PackedFloat32Array()
		var men: int = at.size() / 3
		var files: int = maxi(Rules.files_of(maxi(men, 1), u.shape()), 1)
		var f := Vector2.from_angle(float(box["angle"]))
		var s := Vector2(-f.y, f.x)
		var near: bool = u.pos.distance_to(box["pos"]) <= Rules.ARROW_NEAR   # (as the arrows that hit are worked out: arrow_chance)
		for k in n:
			var from: Vector2 = u.pos
			var row := 0
			if men > 0:
				var i := _volley_rng.randi_range(0, men - 1)
				from = Vector2(at[i * 3], at[i * 3 + 1])
				row = i / files
			var to: Vector2 = box["pos"] + f * (_volley_rng.randf() - 0.5) * float(box["d"]) + s * (_volley_rng.randf() - 0.5) * float(box["w"])
			var d: float = maxf(from.distance_to(to), 1.0)
			var tt: float
			var h: float
			if near and row < Rules.DIRECT_ROWS:
				# straight: the low way at the bow's speed
				var th := 0.5 * asin(minf(d * GRAVITY / (FLAT_SPEED * FLAT_SPEED), 1.0))
				tt = 2.0 * FLAT_SPEED * sin(th) / GRAVITY
				h = pow(FLAT_SPEED * sin(th), 2) / (2.0 * GRAVITY)
			else:
				# lobbed at 45°, falling from above
				tt = sqrt(2.0 * d / GRAVITY)
				h = d * 0.25
			var t0: float = time - _volley_rng.randf() * dt   # (loosed through the step, not all at its start)
			flights.append([from, to, t0, maxf(tt, 0.2), h, t0 + tt + _volley_rng.randf_range(STICK.x, STICK.y), own])
	if _volley_view != null and not flights.is_empty():
		_volley_view.queue_redraw()


## Can any of your groups see that spot on the ground?
func _ground_seen(p: Vector2) -> bool:
	for g in units:
		if g.side != me or g.state == "gone":
			continue
		if field == null or field.can_see(g.pos, Rules.EYE_HORSE if g.is_cav() else Rules.EYE_FOOT, p, 0.5):
			return true
	return false


func _volley_frame() -> void:
	if _volley_view == null:
		_volley_view = Node2D.new()
		_volley_view.name = "Arrows"
		add_child(_volley_view)
		_volley_view.draw.connect(_draw_volleys)
	if not flights.is_empty():
		_volley_view.queue_redraw()


## Each arrow a short dark streak along its way, lifted by its height in the tilted view; landed, a short shaft standing
## up from the ground, fading in its last second. From a group you can't see, only its fall is drawn, from its top.
func _draw_volleys() -> void:
	if flights.is_empty():
		return
	var v := _volley_view
	var z := _zoom()
	var t := _tilt()
	var lift: float = (sqrt(maxf(1.0 - t * t, 0.0)) / t if t < 0.999 else 0.0) * _flip()
	var view := get_viewport().get_canvas_transform().affine_inverse() * get_viewport().get_visible_rect()
	view = view.grow(60.0)
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	var ink := Color(0.12, 0.09, 0.06)
	var len_m := maxf(2.5, 16.0 / z)   # (an arrow is 0.8 m; drawn as the streak it makes in flight, longer when far off, so it shows)
	var wood := Color(0.93, 0.86, 0.66)
	for a in flights:
		var to: Vector2 = a[1]
		if not view.has_point(to) and not view.has_point(a[0]):
			continue
		var k: float = (time - float(a[2])) / float(a[3])
		if k < 0.0:
			continue
		if k < 1.0:
			if not a[6] and k < 0.5:
				continue   # (from a group you can't see: only its fall)
			var g0: Vector2 = (a[0] as Vector2).lerp(to, k)
			var hh: float = 4.0 * float(a[4]) * k * (1.0 - k)
			var p := Vector2(g0.x, g0.y - hh * lift)
			var dk := minf(len_m / maxf((a[0] as Vector2).distance_to(to), 1.0), k)
			var k1 := k - dk
			var g1: Vector2 = (a[0] as Vector2).lerp(to, k1)
			var q := Vector2(g1.x, g1.y - 4.0 * float(a[4]) * k1 * (1.0 - k1) * lift)
			if q.distance_to(p) > len_m:
				q = p + (q - p).normalized() * len_m
			var mid: Vector2 = q.lerp(p, 0.5)
			pts.append_array([q, mid, mid, p])   # (its tail faint, its head dark)
			cols.append(Color(wood, 0.55))   # (the pale shaft streaking behind)
			cols.append(Color(ink, 0.95))    # (the dark head)
		else:
			var left: float = float(a[5]) - time
			if left <= 0.0:
				continue
			var al: float = clampf(left, 0.0, 1.0)
			var st: float = maxf(0.6, 7.0 / z)
			var top: Vector2 = to + Vector2(0.3 * st, -st * maxf(lift, 0.35))
			pts.append_array([to, top.lerp(to, 0.25), top.lerp(to, 0.25), top])   # (the pale shaft standing, its fletching dark)
			cols.append(Color(wood, 0.95 * al))
			cols.append(Color(ink, 0.9 * al))
	if not pts.is_empty():
		v.draw_multiline_colors(pts, cols, maxf(1.6 / z, 0.07))


## Minutes till an emptied group may shoot again (9.2: a minute's worth back); 0 if it may now.
func ammo_wait(u) -> float:
	return maxf(Rules.AMMO_LOCK - u.ammo, 0.0) / Rules.AMMO_REFILL if u.ammo_lock else 0.0


## The chance one arrow of u's puts a man of t out, d metres off (9.2): within 133 m the first
## three rows shoot straight (0.5%) and the rows behind lob over them (0.25%); further off all
## lob. Shields from the front or left: lobbed ×0.10, straight ×0.25 (shield wall ×0.1 either
## way); from the right or behind, on men fighting or fleeing, and on archers (no shields): ×1.
## Riders ×2. Deeper targets catch more: Rules.depth_arrows.
func arrow_chance(u, t, d: float) -> float:
	var near_share := 0.0
	if d <= Rules.ARROW_NEAR:
		var n: int = u.count()
		var files: int = mini(Rules.files_of(n, u.shape()), n) if not u.col else mini(u.COL_FILES, n)
		near_share = minf(float(Rules.DIRECT_ROWS * files), float(n)) / float(n)
	var shielded := _shields_against(t, u.pos)
	var near_k: float = (Rules.SHIELD_ARROWS if t.shield else Rules.SHIELD_NEAR) if shielded else 1.0
	var far_k: float = (Rules.SHIELD_ARROWS if t.shield else Rules.SHIELD_FAR) if shielded else 1.0
	var c: float = near_share * Rules.ARROW_HIT * near_k + (1.0 - near_share) * Rules.ARROW_HIT_FAR * far_k
	# shield selections (7.4, Part 4): their men turned toward the archers hold their shields to them, as a front (x0.10 lobbed,
	# x0.25 straight), even while they fight; the rest as the group
	var sm: Dictionary = shield_men(t) if not t.fleeing else {}
	if not sm.is_empty():
		var to: float = (u.pos - t.pos).angle() - t.angle
		var facing := 0
		for i in sm:
			if absf(wrapf(to - float(sm[i]), -PI, PI)) <= Shell.CONE:
				facing += 1
		if facing > 0:
			var cs: float = near_share * Rules.ARROW_HIT * (Rules.SHIELD_ARROWS if t.shield else Rules.SHIELD_NEAR) + (1.0 - near_share) * Rules.ARROW_HIT_FAR * (Rules.SHIELD_ARROWS if t.shield else Rules.SHIELD_FAR)
			var sh: float = float(facing) / maxf(float(t.count()), 1.0)
			c = c * (1.0 - sh) + minf(cs, c) * sh
	if t.is_cav():
		c *= Rules.HORSE_ARROWS
	return c * Rules.depth_arrows(t.ranks)


## Do t's shields take arrows coming from point p (9.2)? Only on its front or left (the shield
## arm), not while it fights or flees, and never for archers, who carry none.
func _shields_against(t, p: Vector2) -> bool:
	if t.type == "archers" or t.fleeing or not t.touches.is_empty():
		return false
	var v: Vector2 = p - t.pos
	var fwd: float = v.dot(fight_facing(t))   # (the way its men face, 16 Dec 2026)
	var rt: float = v.dot(Vector2.from_angle(fight_angle(t) + PI / 2.0))
	if t.turn > 0.5:   # (turned about: their front is the other way)
		fwd = -fwd
		rt = -rt
	if fwd >= absf(rt):
		return true    # the front
	if -fwd >= absf(rt):
		return false   # behind
	return rt < 0.0    # the left side; the right has no shield


## The fire box's corners.
static func box_corners(box: Dictionary) -> PackedVector2Array:
	var f := Vector2.from_angle(float(box["angle"]))
	var s := Vector2(-f.y, f.x)
	var a: Vector2 = f * float(box["d"]) * 0.5
	var b: Vector2 = s * float(box["w"]) * 0.5
	var c: Vector2 = box["pos"]
	return PackedVector2Array([c + a - b, c + a + b, c - a + b, c - a - b])


## How far the far edge of the box is from u's front row: the furthest of its corners from that
## row (9.2: none of it past 300 m).
func box_reach(u, box: Dictionary) -> float:
	var f: Vector2 = u.facing()
	var s := Vector2(-f.y, f.x)
	var mid: Vector2 = u.pos + f * u.depth() * 0.5
	var h: float = u.width() * 0.5
	var far := 0.0
	for p in box_corners(box):
		var q: Vector2 = mid + s * clampf((p - mid).dot(s), -h, h)
		far = maxf(far, p.distance_to(q))
	return far


## How many of g's men stand inside the box, and of how many (x: inside, y: all its men). From
## the men themselves where they stand; without them, from the places of its block.
func men_in_box(g, box: Dictionary) -> Vector2:
	var c: Vector2 = box["pos"]
	var hd: float = float(box["d"]) * 0.5
	var hw: float = float(box["w"]) * 0.5
	if g.pos.distance_to(c) > g.radius() + Vector2(hd, hw).length() + 3.0:
		return Vector2(0.0, g.men)
	var ca := cos(-float(box["angle"]))
	var sa := sin(-float(box["angle"]))
	var m: PackedFloat32Array = bodies.crowd.bodies(g.id) if bodies != null else PackedFloat32Array()
	var n := m.size() / 3
	var inside := 0
	if n > 0:
		for i in n:
			var x: float = m[i * 3] - c.x
			var y: float = m[i * 3 + 1] - c.y
			if absf(x * ca - y * sa) <= hd and absf(x * sa + y * ca) <= hw:
				inside += 1
		return Vector2(inside, n)
	n = g.count()
	var files: int = mini(Rules.files_of(n, g.shape()), n)
	var sz: Vector2 = Rules.size_of(g.type, n, g.shape())
	var ranks: int = ceili(float(n) / files)
	for i in n:
		var l := Vector2((float(i % files) + 0.5) / files * sz.x - sz.x * 0.5, (float(i / files) + 0.5) / ranks * sz.y - sz.y * 0.5)
		var p: Vector2 = g.pos + l.rotated(g.angle + PI / 2.0)
		var x: float = p.x - c.x
		var y: float = p.y - c.y
		if absf(x * ca - y * sa) <= hd and absf(x * sa + y * ca) <= hw:
			inside += 1
	return Vector2(inside, n)


## A fire box fitted to the rules (9.2), from the two corners of a drag in u's frame: across at
## most the group's width and 15 m, at most 12 m² an archer, at least 10 m by 10 m; the far edge
## within 300 m of their front row (pulled back toward them if not). {} if it can't be had.
func fit_box(u, a: Vector2, b: Vector2) -> Dictionary:
	var ang: float = u.angle
	var f := Vector2.from_angle(ang)
	var s := Vector2(-f.y, f.x)
	var mid := (a + b) * 0.5
	var w := clampf(absf((b - a).dot(s)), Rules.BOX_MIN, maxf(u.width() + Rules.BOX_WIDER, Rules.BOX_MIN))
	var dd := maxf(absf((b - a).dot(f)), Rules.BOX_MIN)
	var most: float = maxf(u.men * Rules.BOX_AREA, Rules.BOX_MIN * Rules.BOX_MIN)
	if w * dd > most:
		dd = maxf(most / w, Rules.BOX_MIN)
		w = minf(w, most / dd)
	var box := {"pos": mid, "angle": ang, "w": w, "d": dd}
	var over: float = box_reach(u, box) - Rules.ARROW_FAR
	var tries := 0
	while over > 0.01 and tries < 40:
		# pull it in toward the archers' front row by what it overshoots
		var front: Vector2 = u.pos + f * u.depth() * 0.5
		var to: Vector2 = (front - box["pos"])
		if to.length() < 0.01:
			return {}
		box["pos"] = box["pos"] + to.normalized() * minf(over + 0.05, to.length())
		over = box_reach(u, box) - Rules.ARROW_FAR
		tries += 1
	if over > 0.01:
		return {}
	return box


## Arrows reaching a group on foot with shields: up go the shields, on their own (9.1); they go
## on with their orders under them (9.2). Riders and archers raise none.
func _under_arrows(u) -> void:
	if u.reforming():
		# shot at while re-forming: they stop re-forming and stand to (8.6, decided 13 Dec 2026: "or arrows
		# hit it before the 30-second re-form timer finishes, immediately abort the re-form walk")
		_end_reform(u, "%s are shot at while re-forming and stand to.")
	if u.is_cav() or u.type == "archers" or u.state == "routing" or not u.touches.is_empty():
		return
	u.arrow_quiet = 0.0
	if u.cover:
		return
	u.cover = true
	_add_event_about(u, "%s raise their shields under the arrows.")


## Distance from a point to the nearest edge of a group's block (0 inside it).
func _dist_to_block(p: Vector2, e) -> float:
	var l: Vector2 = (p - e.pos).rotated(-e.angle)
	var q := Vector2(clampf(l.x, -e.d * 0.5, e.d * 0.5), clampf(l.y, -e.w * 0.5, e.w * 0.5))
	return l.distance_to(q)


func _in_melee_with(e, side: int) -> bool:
	for x in e.engaged:
		if x.side == side:
			return true
	return false


## Takes men out of a group: dead_share of them are killed, the rest wounded. Both leave it.
func _lose(u, n: float, dead_share: float) -> void:
	n = minf(n, u.men)
	if n <= 0.0:
		return
	var had: int = u.count()
	u.men -= n
	u.dead += n * dead_share
	u.wounded += n * (1.0 - dead_share)
	u.fallen += had - u.count()   # (the bodies take away the men who were struck: bodies.gd)
	# a fallen man's place is taken by the man behind him: the group keeps its width and gets
	# shallower; with one rank left, it gets narrower (4.2)
	if u.count() < had and not u.col:
		if u.wide <= 0:
			u.wide = Rules.files_of(had, u.ranks)
		u.ranks = Rules.ranks_of(u.count(), u.shape())


# ---------------------------------------------------------------- running (8.5, 8.6)

## A group runs, out of its player's control, when the enemy men touching it reach a ratio
## of its own (R: front 3, side 2, rear 1.5, by the worst edge touched), or when its losses
## reach the setting. A running group rallies after 2 minutes with no enemy within 300 m.
const REGRID_EVERY := 2.0   # s: how often a group re-forming after falling back pairs its men with places again
const RUN_STALL := 4.0     # s without headway falling back: the way back is blocked (estimate)
const RUN_HEADWAY := 1.0   # m: headway that counts
const RUN_ROOM := 1.5      # m: running back, they stop this short of one of their own groups

## Run back far enough (or blocked): they stop and re-form (8.6). The block is laid clear of their own
## groups (decided 13 Dec 2026: re-forming "rather than ... overlapping into friendly grids"): a running crowd
## follows its men, and men pressed up against friends would otherwise draw places inside them that nobody
## can reach. Only the places move; each man then walks to the place nearest him (no man jumps).
func _stop_running(u) -> void:
	u.run_stop = true
	u.run_clear = 0.0
	if _overlaps_friend(u):
		var at: Vector2 = u.pos
		var f: Vector2 = u.facing()
		var ways: Array = [f, -f, Vector2(-f.y, f.x), Vector2(f.y, -f.x)]
		var best := INF
		var best_at: Vector2 = at
		for w in ways:
			var s := 0.25
			while s < minf(best, 60.0):
				u.pos = at + w * s
				if not _overlaps_friend(u) and not _run_blocked(u, u.pos, u.angle):
					best = s
					best_at = u.pos
					break
				s += 0.25
		u.pos = best_at
		if bodies != null:
			bodies.keep_place(u)
	_regrid_men(u, false)   # (each man to the place nearest him: 8.6, 13 Dec 2026)


## Does u stand in (or against) one of its own groups?
func _overlaps_friend(u) -> bool:
	for o in units:
		if o != u and o.side == u.side and o.is_active() and u.pos.distance_to(o.pos) < Vector2(u.w, u.d).length() + Vector2(o.w, o.d).length() and _depth(u, o) > -0.5:
			return true
	return false


func _update_running(dt: float) -> void:
	for u in units:
		if u.state == "gone":
			continue
		if u.men < 20.0:
			u.state = "gone"
			_add_event_about(u, "%s have been destroyed.")
			continue

		if u.state == "routing":
			# (8.6) back a bowshot, on while the enemy is on their heels, at most two, never
			# past their camp; then they stop, re-form, and take orders again
			if not u.can_rally or u.fleeing:
				continue
			if not u.run_stop and u.bar < Rules.BAR_FLEE:
				# the way back blocked (the edge of the field, or one of their own groups behind them): no
				# headway for RUN_STALL and they stop there and re-form (8.6, decided 13 Dec 2026: "stop the
				# backward movement at the obstacle and immediately start the 30-second re-form in place")
				var way: float = -u.pos.distance_to(u.run_to) if u.run_to != Vector2.INF else u.pos.distance_to(u.run_from)
				if u.run_stall < RUN_STALL:   # (at the edge of the field or a group of their own, it is RUN_STALL at once: _update_unit)
					if way > u.run_best + RUN_HEADWAY:
						u.run_best = way
						u.run_stall = 0.0
					else:
						u.run_stall += dt
				if u.run_stall >= RUN_STALL:
					# Slowed by the enemy, not walled in: on to their place while any way out is open (your words, 16 Dec
					# 2026, on a block that squeezed out a metre and re-formed between its two attackers: "They must first
					# choose a spot away from all enemies, go that distance and rearrange themselves"). Replaces "without
					# headway for 4 s for any other reason, they stop and re-form too" (my estimate, 13 Dec). With no way
					# out left, they stand (8.6: "No gap at all: they stand").
					if not u.run_walled and way_out_from(u) != Vector2.INF:
						u.run_stall = 0.0
						u.run_best = way
					else:
						_stop_running(u)
						if u.run_walled:
							_add_event_about(u, "%s can go back no further: they stop and re-form.")
						else:
							_add_event_about(u, "%s are hemmed in, no way out: they stand.")
						continue
			if u.bar >= Rules.BAR_FLEE:
				# cut down as they go back: past the end of the bar, they flee the field
				u.fleeing = true
				u.run_stop = false
				u.run_dir = Vector2.ZERO
				u.run_to = flee_place(u)
				_add_event_about(u, "%s break and flee the field.")
				continue
			if not u.run_stop and u.run_to != Vector2.INF:
				# to the place they gather at, re-checked as the enemy moves; there, once nearly all
				# are in, they stop and re-form (11 Dec 2026)
				u.run_check += dt
				if not _spot_free(u, u.run_to):
					# an enemy has reached the place they run to: another, not taken by enemies, at once (your words,
					# 16 Dec 2026: "If any enemy reaches the spot you're trying to reach find another spot not taken by
					# enemies and reach there")
					var via: Vector2 = u.run_out if u.run_out != Vector2.INF else u.pos
					u.run_to = safe_place(u, via, (u.run_to - u.run_from).normalized())
					u.run_check = 0.0
				elif u.run_check >= RUN_CHECK:
					u.run_check = 0.0
					var m_now: float = reach_margin(u, u.run_to)
					if m_now < 0.0:
						var other: Vector2 = safe_place(u, u.pos, (u.run_to - u.run_from).normalized())
						if reach_margin(u, other) > m_now + RUN_BETTER:
							u.run_to = other   # (a clearly better place: not one a few metres off)
				var at_camp2: bool = (u.pos - camp_front[u.side]).dot(camp_back[u.side]) >= -u.depth() * 0.5
				var inside: float = bodies.crowd.near(u.id, u.run_to.x, u.run_to.y, GATHER_R + sqrt(u.count() * 2.0))[0] if bodies != null else 0.0
				if at_camp2 or inside >= GATHERED * u.count():
					_stop_running(u)
					_add_event_about(u, "%%s stop %d m back and re-form." % roundi(u.pos.distance_to(u.run_from)))
			elif not u.run_stop:
				var run: float = u.pos.distance_to(u.run_from)
				var heels := false
				for e in units:
					if e.side != u.side and e.is_active() and _dist_to_block(e.pos, u) - e.radius() < Rules.ON_HEELS:
						heels = true
						break
				var at_camp: bool = (u.pos - camp_front[u.side]).dot(camp_back[u.side]) >= -u.depth() * 0.5
				if at_camp or run >= Rules.RUN_BACK_MAX or (run >= Rules.RUN_BACK and not heels):
					_stop_running(u)
					_add_event_about(u, "%%s stop %d m back and re-form." % roundi(run))
			else:
				if not u.touches.is_empty():
					# touched while re-forming: they stop re-forming where they stand and fight (8.6, decided 13 Dec
					# 2026: "If an enemy unit touches the group ... immediately abort the re-form walk")
					_end_reform(u, "%s are attacked while re-forming and turn to fight.")
					continue
				u.run_clear += dt
				# every 2 s while they re-form, and as it ends, each man is paired again with the place nearest
				# him, rank by rank, left to right (found 13 Dec 2026: a man one file off with a neighbour already
				# standing on his own place between him and his place could never get round him, the ranks before
				# and behind being full; your pictures, "some of them end up staying like this"). Paired again, he
				# takes the place where he stands and the neighbour steps a pace into the empty one.
				if floori(u.run_clear / REGRID_EVERY) != floori((u.run_clear - dt) / REGRID_EVERY) or u.run_clear >= Rules.REFORM_TIME:
					_regrid_men(u, false)
				if u.run_clear >= Rules.REFORM_TIME:
					u.run_clear = 0.0
					u.run_stop = false
					u.state = "idle"
					u.run_check = 0.0
					u.fight_n0 = 0.0   # (their next fight counts from the men they have then)
					_add_event_about(u, "%s have re-formed and take orders again.")
			continue

		# the danger bar (8.5): at its end they flee the field; at the mark they fall back a
		# bowshot, straight back, or out through an open side if the way back is blocked;
		# surrounded, they stand
		if not running_rules:
			continue
		# (11 Dec 2026, your words: "each man must run for the nearest gap and when they leave they
		# must still leave as a group and position elsewhere far enough from where any group could
		# reach them": a gap a man fits through is a way out; with none at all, they stand)
		# (surrounded, the way out is looked for again once a second, not every step)
		if u.bar >= Rules.BAR_BACK and u.run_check > 0.0:
			u.run_check -= dt
			continue
		if u.bar >= Rules.BAR_FLEE:
			var to := flee_place(u)
			var out_f := way_out_from(u)
			if out_f != Vector2.INF:
				_start_rout(u, "have lost heart (%d%% of their men put out or about to be)" % roundi(100.0 * u.bar))
				u.fleeing = true
				u.run_to = to
				u.run_out = out_f
				_add_event_about(u, "%s flee the field.")
			else:
				u.run_check = 1.0
		elif u.bar >= Rules.BAR_BACK:
			var out := way_out_from(u)
			if out != Vector2.INF:
				var go: Vector2 = (out - u.pos).normalized()
				var from: Vector2 = out
				var side: Vector2 = u.facing().rotated(PI / 2.0)
				if go.dot(side) < 0.0:
					side = -side
				if _way_blocked(u, -u.facing()) and not _way_blocked(u, side):
					# the way back blocked, they go out at a side: on from that side, not round the end of the enemy behind
					# them (your words, 16 Dec 2026: "they were bloody....already leaving through one side, so why... go
					# around the riders")
					go = side
					from = u.pos + side * (u.width() * 0.5 + SPOT_WAY_SKIP)
				var to := safe_place(u, from, go)
				_start_rout(u, "fall back (%d%% of their men put out or about to be)" % roundi(100.0 * u.bar))
				u.run_to = to
				u.run_out = out
			else:
				u.run_check = 1.0


## The danger bar of every group (8.5), each step: its present fight's losses so far and those
## coming over the next burst, as a share of its men when the fight began.
func _update_bars(dt: float) -> void:
	for u in units:
		if u.state == "gone":
			continue
		if not u.touches.is_empty() or u.arrow_exp > 0.0:
			u.clear_for = 0.0
			if u.fight_n0 <= 0.0:
				u.fight_n0 = u.men   # a new fight begins: its count starts from the men it has now
		else:
			u.clear_for += dt
			if u.clear_for >= Rules.FIGHT_OVER and u.state != "routing":
				u.fight_n0 = 0.0     # clear of the enemy for a pause's length: that fight is over
		if u.fight_n0 <= 0.0:
			u.bar = 0.0
		else:
			u.bar = (u.fight_n0 - u.men + expected_loss(u)) / u.fight_n0


## Men u will lose over the next burst (Rules.BAR_HORIZON) if what strikes it now goes on: each
## enemy group touching it, by its men in place on that edge and the edge's rate (8.1, 8.2),
## for as long as it will fight in that time on the burst-and-pause clock (8.4); and arrows.
func expected_loss(u) -> float:
	var e: float = u.arrow_exp
	# falling back, they are within his reach only until they have run their bowshot (two, with
	# him on their heels) and re-formed (8.6), not for a whole burst
	var run_secs: float = Rules.BAR_HORIZON
	if u.state == "routing" and not u.fleeing:
		if u.run_stop:
			run_secs = maxf(Rules.REFORM_TIME - u.run_clear, 0.0)
		else:
			var to_go: float = (Rules.RUN_BACK_MAX if not u.touches.is_empty() else Rules.RUN_BACK) - u.pos.distance_to(u.run_from)
			run_secs = maxf(to_go, 0.0) / Rules.RUN_SPEED + Rules.REFORM_TIME
		run_secs = minf(run_secs, Rules.BAR_HORIZON)
	for t in u.touches:
		var foe = t["foe"]
		if foe.state == "routing" or not _faces(foe, t["foe_edge"]):
			continue
		var k: float
		if u.state == "routing":
			k = Rules.BAR_REAR["rider" if foe.is_cav() else "foot"]   # (struck in the back: the forecast's rate)
		else:
			k = _kill(u, _edge_for(u, t["edge"]), true, foe, true, false, front_factor(u, foe, t))
		var secs: float = run_secs
		if u.feign and u.turn > 0.5 and u.state != "routing":
			# a feigned retreat (6.4): their backs are to him only until they reach the place and
			# turn about again; after that the same blows land on their front
			var turned: float = minf(u.pos.distance_to(u.feign_to) / maxf(u.feign_speed, 0.1) + Rules.TURN_TIME, secs)
			var k_after: float = _kill(u, "turned" if t["edge"] == "rear" and u.both else t["edge"], true, foe, true, false, rows_vs(foe, u) / maxf(rows_vs(u, foe), 0.01) * stance_out(foe) * stance_in(u) if t["foe_edge"] == "front" else 1.0)
			e += float(t["foe_men"]) * (k * turned + k_after * (secs - turned)) / 60.0
			continue
		e += float(t["foe_men"]) * k * secs / 60.0
	return minf(e, u.men)


## The danger bar t would have if `men` men of that kind, `ranks` deep, struck it on that edge
## with their front: the game's own sums, for the AI's plans. A blow on a side or the rear also
## ends its pauses (8.4), so its other fights then go on without a break.
func bar_if_struck(t, kind: String, men: float, ranks: int, edge: String) -> float:
	var n0: float = t.fight_n0 if t.fight_n0 > 0.0 else t.men
	var trapped: bool = t.trapped or _edge_for(t, edge) != "front"
	var e: float = t.arrow_exp
	for x in t.touches:
		var foe = x["foe"]
		if foe.state == "routing" or not _faces(foe, x["foe_edge"]):
			continue
		var secs: float = Rules.BAR_HORIZON
		e += float(x["foe_men"]) * _kill(t, _edge_for(t, x["edge"]), true, foe, true, false, front_factor(t, foe, x)) * secs / 60.0
	var m := maxi(int(men), 1)
	var w: float = Rules.size_of(kind, m, ranks).x
	var edge_len: float = t.depth() if edge == "side" else t.width()
	var striking: float = float(Rules.files_of(m, ranks)) * minf(w, edge_len) / maxf(w, 0.01)
	var ff: float = m / float(maxi(Rules.files_of(m, ranks), 1)) / maxf(eff_rows(t), 0.01) * stance_in(t)   # (struck front to front: his rows over its, it in its stance; he neutral)
	e += striking * _kill(t, _edge_for(t, edge), true, null, true, Rules.KINDS[kind]["cav"], ff) * Rules.BAR_HORIZON / 60.0
	return (n0 - t.men + minf(e, t.men)) / n0


## The way a group falling back can go: straight back if no enemy stands there, else out through
## the open side nearer to home; ZERO if every way is blocked (surrounded: they stand).
## Where a group that breaks gathers (8.6; your words, 11 Dec 2026: "position elsewhere far enough
## from where any group could reach them"): the nearest place, toward home on a tie, that the men
## reach and re-form at before any enemy group could be on them there. An enemy is that far off
## when he would need longer than they do, at his charge pace, after the time an order takes him
## (none, if he is on the move already); one fighting another of ours can't come. With no such
## place on the field, the one that leaves them the most room. Never past their own camp.
const RUN_CHECK := 3.0      # s: how often the place is checked again as the enemy moves
const GATHER_R := 15.0      # m: round the place, plus the room the men stand in, they count as there
const GATHERED := 0.9       # the share of the men there when they stop and re-form
const RUN_BETTER := 50.0    # m: a new place only if it leaves this much more room than the one they run to
const SAFE_DIRS := 24
const SAFE_STEPS := [0.5, 1.0, 1.5, 2.0, 3.0, 4.0, 6.0]   # bowshots out
const SAFE_ON := 0.7   # the way on from where they come out: within about 45 degrees of it (estimate)

func safe_place(u, from: Vector2 = Vector2.INF, outward: Vector2 = Vector2.ZERO) -> Vector2:
	# from: where they come out (the gap's far side); outward: on from there, never back across
	var o: Vector2 = u.pos if from == Vector2.INF else from
	var home: Vector2 = camp_back[u.side]
	var best := Vector2.INF
	var best_score := INF
	var roomiest := Vector2.INF
	var most := -INF
	var foes := _foes_near(u)   # (each enemy group's reach worked out once, not at every place looked at: the same sums)
	var any_free := false
	# (a place on along the way they come out, free of enemies and of enemies on the way there; failing that, any free
	# place on that side; only if there is none at all, any. Your words, 16 Dec 2026, on men out at the side of the
	# riders who then turned round the riders' end toward home: "they were bloody....already leaving through one side,
	# so why... go around the riders")
	for pass_n in 3:
		for k in SAFE_DIRS:
			var d := Vector2.from_angle(TAU * k / SAFE_DIRS)
			if outward != Vector2.ZERO and d.dot(outward) < (SAFE_ON if pass_n == 0 else 0.0):
				continue
			for s in SAFE_STEPS:
				var dist: float = Rules.BOWSHOT * float(s)
				var p: Vector2 = o + d * dist
				if not field.in_bounds(p) or (p - camp_front[u.side]).dot(home) > 0.0:
					continue
				if pass_n < 2 and not _spot_free(u, p, o):
					continue
				any_free = true
				var m: float = _margin_of(u, p, o, foes)
				if m >= 0.0:
					var score: float = dist * (1.0 - 0.25 * d.dot(home))
					if score < best_score:
						best_score = score
						best = p
				if m > most:
					most = m
					roomiest = p
		if any_free:
			break
	if best != Vector2.INF:
		return best
	return roomiest if roomiest != Vector2.INF else o + home * Rules.RUN_BACK


## A place to gather that no enemy has taken (your words, 16 Dec 2026: "Pick a damn spot on the map where they're
## no enemies, bloody follow each other until you reach there"): no enemy group standing where the men would
## stand there, and (from: where they come out of the gap) none standing on the straight way there.
const SPOT_WAY_CLEAR := 2.0   # m: an enemy's ranks this near the way there stand on it (a pace or so; estimate)
const SPOT_WAY_SKIP := 15.0   # m: the start of the way, still beside the enemy they got out past, not looked at
func _spot_free(u, p: Vector2, from: Vector2 = Vector2.INF) -> bool:
	var room: float = u.radius() + GATHER_R
	var way: float = 0.0 if from == Vector2.INF else from.distance_to(p)
	for e in units:
		if e.side == u.side or not e.is_active() or e.state == "routing":
			continue
		if _dist_to_block(p, e) < room:
			return false
		var a := SPOT_WAY_SKIP
		while a < way:
			if _dist_to_block(from + (p - from) * (a / way), e) < SPOT_WAY_CLEAR:
				return false
			a += 5.0
	return true


## Room to spare (m) at p before the nearest enemy group could reach them there: < 0, it can.
## (via: the way they go, through the gap's far side)
func reach_margin(u, p: Vector2, via: Vector2 = Vector2.INF) -> float:
	return _margin_of(u, p, via, _foes_near(u))


## The enemy groups free to come at u: [where, its radius, its charge, on the move already], with u's own
## radius last. Worked out once for many places (13 Dec 2026, 3.6: each group's size worked out again at
## every place looked at took 10 ms the step a group fell back).
func _foes_near(u) -> Array:
	var out: Array = []
	for e in units:
		if e.side == u.side or not e.is_active() or e.state == "routing":
			continue
		if not e.engaged.is_empty() and not (u in e.engaged):
			continue   # fighting another of ours: not free to come
		var on_move: bool = e.has_move or e.attack_target != null or e.feign or e.col or e.join_with != null or e.chasing or e in u.engaged
		out.append([e.pos, e.radius(), Rules.pace_speed(e.type, "charge"), on_move])
	out.append(u.radius())
	return out


func _margin_of(u, p: Vector2, via: Vector2, foes: Array) -> float:
	var spd: float = Rules.RUN_SPEED * (4.0 if u.is_cav() else 1.0)
	var run: float = u.pos.distance_to(p) if via == Vector2.INF else u.pos.distance_to(via) + via.distance_to(p)
	var t: float = run / spd + Rules.REFORM_TIME
	var react: float = 6.0 / WORDS_PER_SEC + Rules.ORDER_DELAY
	var least := INF
	var ur: float = foes[foes.size() - 1]
	for k in foes.size() - 1:
		var f: Array = foes[k]
		var reach: float = f[2] * maxf(t - (0.0 if f[3] else react), 0.0)
		least = minf(least, (f[0] as Vector2).distance_to(p) - f[1] - ur - CONTACT_REACH - reach)
	return least


## Fleeing the field: home, off the field's edge behind their camp.
func flee_place(u) -> Vector2:
	return u.pos + camp_back[u.side] * 10000.0


## Where the way out for its men comes out, past the enemy, by the nearest gap a man fits
## through; INF: none (surrounded, they stand).
func way_out_from(u) -> Vector2:
	if bodies == null:
		var w := _way_out(u)
		return Vector2.INF if w == Vector2.ZERO else u.pos + w * u.radius()
	var r: PackedFloat32Array = bodies.crowd.way_out(u.id)
	return Vector2(r[1], r[2]) if r[0] >= 0.5 else Vector2.INF


func _way_out(u) -> Vector2:
	var back: Vector2 = -u.facing()
	var right := Vector2(-back.y, back.x)
	var home: Vector2 = camp_back[u.side]
	var ways: Array = [back]
	if right.dot(home) >= 0.0:
		ways.append_array([right, -right])
	else:
		ways.append_array([-right, right])
	for d in ways:
		if not _way_blocked(u, d):
			return d
	return Vector2.ZERO


## Does an enemy group (still fighting) stand against u's edge on side d?
func _way_blocked(u, d: Vector2) -> bool:
	# an enemy in contact on that edge (the same contact the fighting uses) blocks it
	for t in u.touches:
		if t["foe"].is_active() and (t["foe"].pos - u.pos).normalized().dot(d) > 0.5:
			return true
	var along: bool = absf(d.dot(u.facing())) > 0.5
	var reach: float = (u.depth() if along else u.width()) * 0.5 + WAY_REACH
	var span: float = (u.width() if along else u.depth()) * 0.3
	var across := Vector2(-d.y, d.x)
	for e in units:
		if e.side == u.side or not e.is_active():
			continue
		for s in [-1.0, 0.0, 1.0]:
			if _dist_to_block(u.pos + d * reach + across * span * s, e) < 2.0:
				return true
	return false


## The orders that can be cancelled (6.7): those still under way some time after they are
## given. Shield wall, facing both ways and the slider switch at once; their own buttons
## switch them back.
const CANCELLABLE := ["move", "attack", "feign", "backstep", "wings", "arrange", "route", "join"]
const ORDER_NAMES := {"move": "Move", "attack": "Attack", "feign": "Feigned retreat", "backstep": "Backstep U", "wings": "Wings forward", "arrange": "Arrangement", "route": "Charge along a route", "join": "Join"}


## The order a Cancel would undo, or "": the last one still under way, or still on its way to
## the group by messenger.
func cancellable(u) -> String:
	if u == null or not u.is_active():
		return ""
	for k in CANCELLABLE:
		if order_on_way(u, k) != null:
			return k
	match u.last_order:
		"move":
			return "move" if u.has_move else ""
		"attack":
			return "attack" if u.attack_target != null else ""
		"feign", "backstep", "wings":
			return u.last_order if u.feign or u.bend > 0.0 else ""
		"arrange":
			return "arrange" if u.reform_t < 1.0 else ""
		"route":
			return "route" if u.col else ""
		"join":
			return "join" if u.join_with != null else ""
	return ""


## Cancel (6.7): the group stops what the order had it doing and goes back to the formation it
## had before: no march, no attack, a U straightened, the old depth, shields and facing.
## Like any order it comes by messenger, so it undoes an order sent before it, even one that
## arrived after it was sent.
func _cancel(u) -> void:
	var k: String = u.last_order
	if k == "":
		_add_event_for(u.side, "%s have no order to cancel." % u.name)
		return
	u.has_move = false
	u.attack_target = null
	u.chasing = false
	u.fast = false
	u.join_with = null
	if u.col:
		_stop_column(u)   # (they stop as they stand: no forming line, 12 Dec 2026)
		return
	if u.feign and u.feign_kind == "feign":
		# riders feigning flight: they pull up where they are and turn to face him again
		u.feign_to = u.pos
		u.feign_there = true
	elif u.feign or u.bend > 0.0:
		u.feign = false
		u.withdrawing = false
		u.straighten = true
		u.turn = 0.0
	var was: Dictionary = u.before
	if not was.is_empty():
		if int(was["ranks"]) != u.ranks:
			if u.reform_t < 1.0 and int(was["ranks"]) == u.reform_from:
				# still on their way to the new places: each man turns and walks back from
				# where he is (smoothstep(1 - t) = 1 - smoothstep(t), so nobody jumps)
				u.reform_from = u.ranks
				u.ranks = int(was["ranks"])
				u.wide = 0
				u.w = u.width()
				u.d = u.depth()
				u.reform_t = 1.0 - u.reform_t
			else:
				_arrange(u, int(was["ranks"]))
		u.shield = bool(was["shield"])
		u.both = bool(was["both"])
	u.last_order = ""
	u.before = {}
	_add_event_for(u.side, "%s cancel the %s and go back to the formation they had." % [u.name, String(ORDER_NAMES.get(k, k)) if k == "backstep" else String(ORDER_NAMES.get(k, k)).to_lower()])


# ---------------------------------------------------------------- routes, split and join (6.5, 6.6)

## The men's places as they stand now are kept, and each rides from there to his place in
## the group's new shape (men_view.gd draws them on the way). See ride.gd match_men.
func _begin_shift(u, from: PackedVector3Array, mode: String, axis: Vector2, centre: Vector2) -> void:
	u.form_at.clear()   # (a new change of shape: _arrivals sets it again for a column forming line)
	u.shift_from = from
	u.shift_mode = mode
	u.shift_axis = axis
	u.shift_centre = centre
	u.shift_start = time
	u.shift_serial += 1
	_arrivals(u)   # each man in his new place only once he has ridden there


## Charge along a route (6.5): the riders file off into a column from the middle of their line
## and ride the path the head takes, at the trot, charging over the last stretch.
func _start_route(u, path: Array) -> void:
	if path.size() < 2:
		return
	if not u.engaged.is_empty():
		_add_event_for(u.side, "%s are fighting: they must get clear before they can ride a route." % u.name)
		return
	# A route drawn from the riders starts among them: its points inside their own block don't count,
	# the column leaves toward the first one outside it (found 13 Dec 2026: drawn from their middle, the
	# way out pointed back into their own ranks, the back rank led and stood boxed in behind the ranks
	# waiting before it, and the column never drew out; your words: "Why can't the men on the rows
	# closest to the direction route you've drawn start first and the other behind follow?")
	if not u.col:
		while path.size() > 2 and _dist_to_block(path[0], u) < 1.0:
			path = path.slice(1)
		if _dist_to_block(path[0], u) < 1.0 and _dist_to_block(path[1], u) >= 1.0:
			path = path.slice(1)
			path.push_front(u.pos)   # (one point left inside: the way out runs from their middle toward the next)
	var from := Ride.men_of(u, time)
	var start: Vector2 = u.pos + u.facing() * u.depth() * 0.5 if not u.col else u.pos + u.facing() * u.d * 0.5
	if not u.col:
		# the head files off from the edge of the block the route leaves by: the middle of the
		# front for a route ahead, of the rear for one behind, the end for one to the side (play,
		# 9 Dec: always from the front, a route behind them took the head back through its own
		# men while the rest rode out past the front to wait)
		var to0: Vector2 = (path[0] if path[0].distance_to(u.pos) > 1.0 else path[1]) - u.pos
		if to0.length() > 1.0:
			to0 = to0.normalized()
			var af := absf(to0.dot(u.facing()))
			var aside := absf(to0.dot(u.facing().orthogonal()))
			var reach := minf(u.width() * 0.5 / aside if aside > 0.001 else INF, u.depth() * 0.5 / af if af > 0.001 else INF)
			start = u.pos + to0 * reach
	var dir: Vector2 = path[0] - start
	if dir.length() < 1.0 or (not u.col and _dist_to_block(path[0], u) < 1.0):
		dir = path[1] - path[0]
	dir = dir.normalized()
	if path.size() > 1 and _dist_to_block(path[0], u) < 1.0 and not u.col:
		path = path.slice(1)   # (the head doesn't ride back into its own ranks for it)
	u.col = true
	u.col_stopped = false
	u.route = path.duplicate()
	u.trail = PackedVector2Array([start - dir, start])
	u.angle = dir.angle()
	u.w = u.width()
	u.d = u.depth()
	u.pos = start - dir * u.d * 0.5
	u.has_move = false
	u.attack_target = null
	u.chasing = false
	u.fast = true
	_begin_shift(u, from, "lead", dir, start)
	_add_event_for(u.side, "%s form a column and ride along the route." % u.name)


## The column forms line again (6.5), its front where the head is, facing the way it rode:
## the head rides to the middle of the front, the rest to either side and the ranks behind.
## deep: it stays a column, as wide as it rode, and goes straight in at an enemy (12 Dec 2026):
## a block COL_FILES across behind its head, each rank following the one before.
## Not where one of its own groups stands in the way (an enemy, it fights). True if it did.
func _form_line(u, deep := false) -> bool:
	if not u.col:
		return true
	var others: Array = []
	var was := {}
	for o in units:
		if o != u and o.side == u.side and o.state != "gone" and o.state != "routing":
			others.append(o)
			was[o.id] = _depth(u, o)
	var from := Ride.men_of(u, time)
	var head: Vector2 = u.pos + u.facing() * u.d * 0.5
	var old_pos: Vector2 = u.pos
	var old_ranks: int = u.ranks
	var old_wide: int = u.wide
	var old_stopped: bool = u.col_stopped
	if deep:
		u.ranks = ceili(float(u.count()) / mini(Ride.COL_FILES, u.count()))
		u.wide = 0
		u.deep_col = true   # (once it touches the enemy it spreads along his line: 13 Dec 2026)
		u.spread_t = 0.0
	u.col = false
	u.col_stopped = false
	u.pos = head - u.facing() * u.depth() * 0.5
	if not _clear(u, others, was):
		u.col = true
		u.pos = old_pos
		u.ranks = old_ranks
		u.col_stopped = old_stopped
		u.wide = old_wide
		return false
	u.route.clear()
	u.w = u.width()
	u.d = u.depth()
	_begin_shift(u, from, "fan", u.facing(), u.pos)
	# (the riders still back along its way ride on along it, at the canter, to the front, and only then to
	# their places: found 13 Dec 2026, riding straight there the tail cut the corner of the route and
	# stuck against our own foot on the way; 6.5, "the rest follow behind it")
	u.trail_ride = deep
	if deep and bodies != null:
		bodies.trail_reset(u)
	# (its middle moved on purpose, a column's length at once: each man rides to his place from where he
	# is, none put there; found 13 Dec 2026, every rider of a column that stopped at the enemy jumped
	# up to 80 m in one frame)
	if bodies != null:
		bodies.keep_place(u)
	_add_event_for(u.side, ("%s keep their column, facing the way they rode." if deep else "%s form line, facing the way they rode.") % u.name)
	return true


## Men sent at an enemy who is not before them turn their line to face him, foot and riders alike
## (your choice, 10 Dec 2026: "option (a)": each man turns toward the enemy he is sent at and walks
## to him face first, so the line arrives facing him; before, foot kept their facing and crept
## sideways at a fifth of the pace, over 30 s with their side open. A plain move still never turns
## the line, 4.5). Checked again on the way, so a group re-faces an enemy who moved off its front.
## Riders first (4.5: "riders who (4.5: "riders who
## ride round behind an enemy line arrive facing it"): each rides to his place in the line facing
## the new way, the men nearest the new front filling it, none crossing. Found in play (Playtest
## notes, 9 Dec): kept facing the old way, they reached a group's side or rear and stood off it,
## for a rider rides up only to an enemy before him (3.4a). Not while fighting, nor in a column.
const FACE_TURN := deg_to_rad(45.0)

## How fast men go to new places when their group changes shape: riders at a canter (6.5), foot at
## the pace they were sent at.
func form_speed(u) -> float:
	if u.is_cav():
		return Ride.FORM_SPEED
	return Rules.pace_speed(u.type, "quick" if u.fast else "walk")


func _face_target(u, t) -> void:
	if u.col or not u.engaged.is_empty() or u.state == "routing":
		return
	var want: float = (t.pos - u.pos).angle()
	if absf(angle_difference(u.angle, want)) <= FACE_TURN:
		return
	var others: Array = []
	var was := {}
	for o in units:
		if o != u and o.side == u.side and o.state != "gone" and o.state != "routing":
			others.append(o)
			was[o.id] = _depth(u, o)
	var from := Ride.men_of(u, time)
	var old_angle: float = u.angle
	u.angle = want
	if not _clear(u, others, was):
		u.angle = old_angle   # (no room to turn here: they ride on as they face)
		return
	u.w = u.width()
	u.d = u.depth()
	_begin_shift(u, from, "face", u.facing(), u.pos)
	_add_event_for(u.side, "%s turn to face %s." % [u.name, t.name])


## A column gone straight in spreads along the enemy's line once it touches him (decided 13 Dec 2026,
## 6.5). Your words: "they should attack as a column, touch as a column and then spread out", "use
## existing grid logic to make it as smooth as possible", and on your picture of a column touching
## a back line: "from here they must spread across the backline, not going further than the width
## of the backline, the extra men arranging themselves in ranks behind one after the other."
## Its grid grows a file on each side of the head as fast as a rider rides out to it at the charge he came in at, along his edge, never past
## it; ranks as many as its men need; each rider goes to the place of his rank, front first, and
## of his file, left to right (_regrid_men), so they come up from the column and out to the sides
## without crossing, riding up to the enemy the moment they are near (3.4c).
func _spread_columns(dt: float) -> void:
	for u in units:
		if not u.deep_col or u.col or not u.is_active() or u.state == "routing":
			continue
		var e = null
		for t in u.touches:
			if t["foe"].is_active() and t["foe"].state != "routing":   # (its front met his line: touching, or within the step up)
				e = t["foe"]
				break
		if e == null:
			continue   # (not touching yet: in it goes as a column)
		# (as fast as a rider rides out to the side at the charge: a file each side every frontage / charge)
		u.spread_t += dt * float(Rules.KINDS[u.type]["charge"]) / float(Rules.KINDS[u.type]["frontage"])
		var add := int(u.spread_t)
		if add < 1:
			continue
		u.spread_t -= add
		if not _widen(u, e, add):
			u.deep_col = false   # (as wide as his edge, or no room to grow: done)


## The column's grid a file wider each side along e's edge that its front touches; false if it
## can't grow (as wide as that edge already, or another group in the way).
func _widen(u, e, add := 1) -> bool:
	var head: Vector2 = u.pos + u.facing() * u.depth() * 0.5
	var ef: Vector2 = e.facing()
	var es := Vector2(-ef.y, ef.x)
	var l := Vector2((head - e.pos).dot(es), (head - e.pos).dot(ef))
	var hw: float = e.width() * 0.5
	var hd: float = e.depth() * 0.5
	var out: Vector2
	var along: Vector2
	var half: float
	var off: float
	var mid: Vector2
	if absf(l.y) / maxf(hd, 0.1) >= absf(l.x) / maxf(hw, 0.1):
		out = ef if l.y > 0.0 else -ef   # (his front or his back)
		along = es
		half = hw
		off = l.x
		mid = e.pos + out * hd
	else:
		out = es if l.x > 0.0 else -es   # (one of his sides)
		along = ef
		half = hd
		off = l.y
		mid = e.pos + out * hw
	var n: int = u.count()
	var now_files: int = Rules.files_of(n, u.shape())
	var most: int = clampi(int(2.0 * half / float(Rules.KINDS[u.type]["frontage"])), 1, n)
	if now_files >= most:
		return false
	var others: Array = []
	var was := {}
	for o in units:
		if o != u and o != e and o.state != "gone" and o.state != "routing":
			others.append(o)
			was[o.id] = _depth(u, o)
	var old := [u.pos, u.angle, u.ranks, u.wide, u.w, u.d]
	var gap := maxf((head - mid).dot(out), 0.0)   # (its front stays as near his edge as it is)
	u.angle = (-out).angle()
	var f: int = mini(now_files + 2 * add, most)
	while true:
		u.wide = f
		u.ranks = ceili(float(n) / f)
		if f <= now_files or u.width() <= 2.0 * half + 0.01:
			break
		f -= 1
	var w: float = u.width()
	var c: float = clampf(off, -half + w * 0.5, half - w * 0.5) if w < 2.0 * half else 0.0
	u.pos = mid + along * c + out * (gap + u.depth() * 0.5)
	# (the room checked for the new shape, not the column's: found 16 Dec 2026, a 1,500-rider column 300 m
	# long was measured turned square to his back, reaching our own line beyond him, so it never spread)
	u.w = u.width()
	u.d = u.depth()
	if f <= now_files or not _clear(u, others, was):
		u.pos = old[0]
		u.angle = old[1]
		u.ranks = old[2]
		u.wide = old[3]
		u.w = old[4]
		u.d = old[5]
		return false
	u.w = u.width()
	u.d = u.depth()
	# men of the line from now on (no change of shape that holds every rider back till the last is
	# in place): each rides to his place in the grid and up to his enemy as soon as he is near
	u.shift_from = PackedVector3Array()
	u.form_at.clear()
	_regrid_men(u)
	u.spread_end = time + 1.0
	return true


## Men left off their places in a group on foot out of any fight, standing or marching in a plain block
## (found 13 Dec 2026: re-forming cut short by a march, or men pressed against a friendly group, left a
## few two to a place with a gap beside them): every 2 s each man is paired again with the place nearest
## him, rank by rank, left to right, as while re-forming (your spec, 4.1: "if steering around a friend
## puts Man A closer to Man B's assigned place than Man B is ... swap their assigned places"). Men on
## their places keep them.
func _mend_ranks() -> void:
	if bodies == null:
		return
	for u in units:
		if u.is_cav() or not (u.state == "idle" or u.state == "moving") or not u.touches.is_empty() or not u.engaged.is_empty():
			continue
		if u.col or u.deep_col or u.feign or u.bend != 0.0 or u.join_with != null or u.loose or u.regroup or u.reform_t < 1.0 or not u.shift_from.is_empty() or (u.formation != "line" and u.formation != "column"):
			continue
		var n: int = u.count()
		var at: PackedFloat32Array = bodies.men_now(u)
		if at.size() != n * 3 or n == 0:
			continue
		var slots := Ride.line_men(u.type, n, u.shape(), u.pos, u.angle)
		var off := false
		for i in n:
			if Vector2(at[i * 3], at[i * 3 + 1]).distance_squared_to(Vector2(slots[i].x, slots[i].y)) > 0.25:
				off = true
				break
		if off:
			_regrid_men(u, false)


## Re-forming cut short (8.6, decided 13 Dec 2026): by an enemy touching them, arrows, or a new order.
## The men stand in their ranks as far as they have got, each paired with the place nearest him, and
## the group takes orders again; nobody jumps to his place.
func _end_reform(u, why: String) -> void:
	u.run_clear = 0.0
	u.run_stop = false
	u.state = "idle"
	u.run_check = 0.0
	u.fight_n0 = 0.0   # (as at the end of re-forming: their next fight counts from the men they have then)
	_regrid_men(u, false)
	_add_event_about(u, why)


## Each man of u to a place in its grid as it stands now: the men furthest forward to the front
## rank, the next to the rank behind, and so on; in each rank left to right as they stand. Nobody
## crosses another.
## Also when a group stops falling back and re-forms (8.6; your words, 13 Dec 2026: "they fall back and
## arrange themselves but some of them end up staying like this"): each man had run out his own way, and
## the place with his number could be across the block, so the men walked across each other and jammed.
func _regrid_men(u, keep_strikers := true) -> void:
	if bodies == null or (u.formation != "line" and u.formation != "column"):
		return
	var n: int = u.count()
	var at: PackedFloat32Array = bodies.men_now(u)
	if at.size() != n * 3:
		return
	var slots := Ride.line_men(u.type, n, u.shape(), u.pos, u.angle)
	var f: Vector2 = u.facing()
	var s := Vector2(-f.y, f.x)
	var files: int = Rules.files_of(n, u.shape())
	var men: Array = range(n)
	var kf := PackedFloat64Array()
	var ks := PackedFloat64Array()
	kf.resize(n)
	ks.resize(n)
	for i in n:
		kf[i] = Vector2(at[i * 3], at[i * 3 + 1]).dot(f)
		ks[i] = Vector2(at[i * 3], at[i * 3 + 1]).dot(s)
	# (a column that ended at the enemy and still coming on along its way: the riders furthest on along the way to the
	# front rank, the last to come to the back one. Found 17 Dec 2026: taken by how far forward each stood, the riders
	# still out beside his flank, round the way's bend, were "forward" of those just behind the head, so they were given
	# the front rank and the riders who had come up were given the back ranks, in the middle, across the way the rest
	# came in by: the column jammed there, piled behind the middle of his back, and his back was never covered)
	if u.trail_ride:
		var tb: PackedFloat32Array = bodies.trail_back(u)
		if tb.size() == n:
			for i in n:
				kf[i] = -tb[i]
	var quick = _order_by(kf, men, true)
	if quick != null:
		men = quick
	else:
		men.sort_custom(func(a: int, b: int) -> bool: return kf[a] > kf[b])   # (by the same key: two equal keys left the quick order to this)
	var order := PackedFloat32Array()
	order.resize(n)
	var r := 0
	while r * files < n:
		var band: Array = men.slice(r * files, mini((r + 1) * files, n))
		var sl: Array = range(r * files, mini((r + 1) * files, n))
		var kb := PackedFloat64Array()
		kb.resize(band.size())
		for k in band.size():
			kb[k] = ks[band[k]]
		quick = _order_by(kb, band, false)
		if quick != null:
			band = quick
		else:
			band.sort_custom(func(a: int, b: int) -> bool: return Vector2(at[a * 3], at[a * 3 + 1]).dot(s) < Vector2(at[b * 3], at[b * 3 + 1]).dot(s))
		var kl := PackedFloat64Array()
		kl.resize(sl.size())
		for k in sl.size():
			kl[k] = Vector2(slots[sl[k]].x, slots[sl[k]].y).dot(s)
		quick = _order_by(kl, sl, false)
		if quick != null:
			sl = quick
		else:
			sl.sort_custom(func(i: int, j: int) -> bool: return Vector2(slots[i].x, slots[i].y).dot(s) < Vector2(slots[j].x, slots[j].y).dot(s))
		if r == 0 and keep_strikers and _keep_strikers(at, band, sl, slots, f, s, order):
			r += 1
			continue
		for j in band.size():
			order[sl[j]] = band[j]
		r += 1
	bodies.permute(u.id, order)
	bodies.keep_place(u)



## `idx` in the order of `keys` (one key each, in the same order), largest first if `down`: worked
## out by the engine's own sort when no two keys are equal, for then there is one such order only
## and sort_custom gives it too (a speed-up that leaves the battle the same, 3.6). Null when two are
## equal: sort as before.
static func _order_by(keys: PackedFloat64Array, idx: Array, down: bool):
	var at := {}
	for k in keys.size():
		var key: float = keys[k] + 0.0   # (-0 and 0 are one key)
		if at.has(key):
			return null
		at[key] = idx[k]
	var s := keys.duplicate()
	for k in s.size():
		s[k] = s[k] + 0.0
	s.sort()
	var out: Array = []
	out.resize(s.size())
	var m := s.size()
	for k in m:
		out[m - 1 - k if down else k] = at[s[k]]
	return out


## The front rank as the line widens: the riders at the enemy now (within 2 m of the foremost) keep
## the places beside them, in their order across; the new places either side go to the riders
## coming up behind, those on the left to the left. So nobody striking is sent away along his line
## (found 13 Dec 2026: each widening gave the outer places to the men at the enemy, and only 2 to 9
## ever struck). `band`, `sl`: the rank's men and places, both left to right. False if there is
## nobody to keep or nobody coming up.
func _keep_strikers(at: PackedFloat32Array, band: Array, sl: Array, slots: PackedVector3Array, f: Vector2, s: Vector2, order: PackedFloat32Array) -> bool:
	var top := -INF
	for m in band:
		top = maxf(top, Vector2(at[m * 3], at[m * 3 + 1]).dot(f))
	var front: Array = []
	var rest: Array = []
	for m in band:
		if Vector2(at[m * 3], at[m * 3 + 1]).dot(f) > top - 2.0:
			front.append(m)
		else:
			rest.append(m)
	var k := front.size()
	if k == 0 or rest.is_empty():
		return false
	var best_o := 0
	var best_c := INF
	for o in range(0, sl.size() - k + 1):
		var c := 0.0
		for j in k:
			c += absf(Vector2(at[front[j] * 3], at[front[j] * 3 + 1]).dot(s) - Vector2(slots[sl[o + j]].x, slots[sl[o + j]].y).dot(s))
		if c < best_c:
			best_c = c
			best_o = o
	for j in k:
		order[sl[best_o + j]] = front[j]
	for j in rest.size():
		order[sl[j if j < best_o else j + k]] = rest[j]
	return true


## At the end of a route the riders charge whatever enemy stands before them, near enough.
func _charge_what_is_there(u) -> void:
	var best = null
	var best_d := 250.0
	for e in units:
		if e.side == u.side or not e.is_active() or not e.seen[u.side]:
			continue
		var to: Vector2 = e.pos - (u.pos + u.facing() * u.depth() * 0.5)   # (from its front: a column is deep, 12 Dec 2026)
		var d: float = to.length() - e.radius() * 0.5
		if d < best_d and to.dot(u.facing()) > 0.0:
			best = e
			best_d = d
	if best != null:
		u.attack_target = best
		u.fast = true
		_add_event_for(u.side, "%s charge %s." % [u.name, best.name])


## Is an enemy group within r of p?
func _enemy_near(side: int, p: Vector2, r: float) -> bool:
	for e in units:
		if e.side != side and e.is_active() and p.distance_to(e.pos) - e.radius() < r:
			return true
	return false


## The column rides on along its route: the head follows the path, the rest the head.
## A column stops where it stands, as it stands: Cancel or Halt (your words, 12 Dec 2026: "Just stop
## them moving, since you cancelled. Whatever position they are in, let them stay in that position.").
func _stop_column(u) -> void:
	u.route.clear()
	u.col_stopped = true
	u.speed_now = 0.0
	u.fast = false
	u.state = "idle"
	_add_event_for(u.side, "%s stop where they are." % u.name)


func _ride_route(u, dt: float) -> void:
	if u.col_stopped:
		u.speed_now = 0.0
		u.pace = "still"
		return
	u.state = "moving"
	if u.route.is_empty():
		u.speed_now = 0.0
		u.pace = "still"
		return
	var front: Vector2 = u.pos + u.facing() * u.d * 0.5
	var left: float = Ride.path_len([front] + u.route)
	var p := "quick"
	if left < float(Rules.KINDS[u.type]["charge_from"]) and _enemy_near(u.side, u.route.back(), 150.0):
		p = "charge"
	var spd: float = Rules.pace_speed(u.type, p) * field.ground_mult(front, u.facing(), true)
	u.speed_now = move_toward(u.speed_now, spd, 2.0 * dt) if spd > u.speed_now else spd
	var go: float = u.speed_now * dt
	while go > 0.0 and not u.route.is_empty():
		var to: Vector2 = u.route[0] - front
		var l := to.length()
		if l <= go:
			front = u.route[0]
			go -= l
			u.route.pop_front()
		else:
			front += to / l * go
			go = 0.0
	var last: Vector2 = u.trail[u.trail.size() - 1]
	var heading: Vector2 = front - last
	if heading.length() >= 1.0:
		u.trail.append(front)
		u.angle = heading.angle()
	elif heading.length() > 0.05:
		u.angle = lerp_angle(u.angle, heading.angle(), 0.5)
	u.pos = front - u.facing() * u.d * 0.5
	u.pace = p
	# the trail need only reach the column's tail
	var keep: int = int(Ride.column_length(u)) + 40
	if u.trail.size() > keep + 20:
		u.trail = u.trail.slice(u.trail.size() - keep)


## Split (6.6): the riders part across their front, the left `men` riders one part and the
## rest the other, each with its own general and name, a shade apart in colour.
func _split(u, men: int) -> void:
	var n: int = u.count()
	if men < Ride.MIN_SPLIT or n - men < Ride.MIN_SPLIT:
		_add_event_for(u.side, "%s can't split like that: each part must have at least %d riders." % [u.name, Ride.MIN_SPLIT])
		return
	if not u.engaged.is_empty():
		_add_event_for(u.side, "%s are fighting: they can't split now." % u.name)
		return
	var from := Ride.men_of(u, time)
	var side := Vector2.from_angle(u.angle + PI / 2.0)
	var whole: float = u.width()
	var share := float(men) / float(n)
	var p := Unit.new()
	var num := 2
	for o in units:
		if o.side == u.side and o.type == u.type:
			num = maxi(num, int(o.name.get_slice(" ", o.name.get_slice_count(" ") - 1)) + 1)
	p.setup(units.size(), u.side, u.type, "%s %d" % [UnitTypes.TYPES[u.type]["label"], num], UnitTypes.TYPES, 1.0)
	if not u.name.ends_with(" 1") and u.name == UnitTypes.TYPES[u.type]["label"]:
		u.name = "%s 1" % u.name
	p.lead = u.lead   # the new part has the same commander
	p.ranks = u.ranks
	p.wide = 0
	u.wide = 0
	p.angle = u.angle
	p.max_men = u.max_men * share
	p.men = float(men)
	p.dead = u.dead * share
	p.wounded = u.wounded * share
	p.stance = u.stance
	p.force = u.force
	p.tint = 0.18 if u.tint == 0.0 else 0.0
	p.seen = u.seen.duplicate()
	p.known = u.known.duplicate()
	u.max_men -= p.max_men
	u.men -= float(men)
	u.dead -= p.dead
	u.wounded -= p.wounded
	# each part stands where its men stood: the new one on the left, the old on the right
	var left_edge: Vector2 = u.pos - side * whole * 0.5
	var right_edge: Vector2 = u.pos + side * whole * 0.5
	p.pos = left_edge + side * (p.width() * 0.5 - 0.5)
	u.pos = right_edge - side * (u.width() * 0.5 - 0.5)
	p.gen_pos = u.gen_pos
	p.has_move = false
	units.append(p)
	var fl := PackedVector3Array()
	var fr := PackedVector3Array()
	var order: Array = range(from.size())
	order.sort_custom(func(a: int, b: int) -> bool: return Vector2(from[a].x, from[a].y).dot(side) < Vector2(from[b].x, from[b].y).dot(side))
	for k in order.size():
		if k < men:
			fl.append(from[order[k]])
		else:
			fr.append(from[order[k]])
	_begin_shift(p, fl, "side", side, p.pos)
	_begin_shift(u, fr, "side", side, u.pos)
	for x in [u, p]:
		x.w = x.width()
		x.d = x.depth()
	_add_event_for(u.side, "%s split: %d riders stay, %d form %s with their own general." % [u.name, u.count(), p.count(), p.name])


## Joining (6.6): the part rides up beside the other, level with it, and they become one.
func _ride_to_join(u, dt: float) -> bool:
	var t = u.join_with
	if t == null or not t.is_active() or u.col:
		u.join_with = null
		return false
	var side := Vector2.from_angle(t.angle + PI / 2.0)
	var sgn: float = 1.0 if (u.pos - t.pos).dot(side) >= 0.0 else -1.0
	var spot: Vector2 = t.pos + side * sgn * (t.width() * 0.5 + u.width() * 0.5 + Ride.JOIN_GAP)
	spot += t.facing() * (u.depth() - t.depth()) * 0.5   # level fronts
	if u.pos.distance_to(spot) > 2.0 or absf(angle_difference(u.angle, t.angle)) > 0.05:
		if absf(angle_difference(u.angle, t.angle)) > 0.05:
			# facing another way: the riders turn their horses and form up facing as the other does
			var from := Ride.men_of(u, time)
			u.angle = t.angle
			_begin_shift(u, from, "side", side, u.pos)
		_move_to(u, spot, "quick", dt, true)
		u.state = "moving"
		return true
	# beside it: one group, the joining men keeping their side of the line
	var from_t := Ride.men_of(t, time)
	var from_u := Ride.men_of(u, time)
	from_t.append_array(from_u)
	var whole: float = t.width() + u.width() + Ride.JOIN_GAP
	var mid: Vector2 = t.pos + side * sgn * (whole * 0.5 - t.width() * 0.5)
	t.men += u.men
	t.max_men += u.max_men
	t.dead += u.dead
	t.wounded += u.wounded
	t.pos = mid
	t.w = t.width()
	t.d = t.depth()
	_begin_shift(t, from_t, "side", side, t.pos)
	u.men = 0.0
	u.max_men = 0.0
	u.state = "gone"
	u.join_with = null
	_add_event_for(t.side, "%s join %s: %d riders in one group." % [u.name, t.name, t.count()])
	return true


## Group u goes after an enemy group it was fighting that has turned and run, a rout or a
## feigned retreat (10): every group does, until its player orders Halt (or another order).
## To go after him again after a Halt, Move them up to him: there is no Pursue order.
func _chase(u, foe) -> void:
	if u.shield or not u.is_active():
		return   # (a shield wall holds its ground)
	u.attack_target = foe
	u.chasing = true
	u.has_move = false
	u.fast = false
	_add_event_for(u.side, "%s go after the enemy as he runs (Halt stops them)." % u.name)


func _start_rout(u, why: String) -> void:
	# (nobody chases a rout: your words, 12 Dec 2026, "Never chase". A feigned retreat is still
	# followed: drawing the enemy after it is what it is for, 10)
	if u.col:
		# a column put to flight: its block is its whole body again, where its head was
		u.pos += u.facing() * u.d * 0.5
		u.col = false
		u.col_stopped = false
		u.route.clear()
		u.pos -= u.facing() * u.depth() * 0.5
	end_manoeuvre(u, "they fall back")
	if shape_walking(u):
		_give_up_shape(u)
	u.join_with = null
	u.state = "routing"
	u.face_q = 0   # (out of its ranks: when it forms again its men face its front)
	u.has_move = false
	u.attack_target = null
	u.withdrawing = false
	u.run_clear = 0.0
	u.run_from = u.pos
	u.run_stop = false
	u.run_to = Vector2.INF
	u.run_best = -INF
	u.run_stall = 0.0
	u.run_walled = false
	u.run_check = 0.0
	u.run_out = Vector2.INF
	u.run_dir = Vector2.ZERO
	_add_event_about(u, "%%s %s and are running!" % why.replace("%", "%%"))


## What each side can see, checked once a second of battle time. A side sees an enemy
## formation if any of its own formations has a clear line of sight to it: no hill in
## the way, no wood more than 100 m deep, not beyond the horizon (scripts/rules/rules.gd).
## Within 1,500 m they can also make out what it is and roughly how many.
func _update_visibility(now := false) -> void:
	if not now and posmod(roundi(time / Rules.STEP), 10) != 1:
		return
	for e in units:
		if e.state == "gone":
			continue
		var watcher: int = 1 - e.side
		e.seen[e.side] = true
		e.known[e.side] = true
		var seen := false
		var known := false
		var e_h: float = Rules.EYE_HORSE if e.is_cav() else 2.0
		for p in units:
			if p.side != watcher or p.state == "gone":
				continue
			var d: float = p.pos.distance_to(e.pos)
			if seen and (known or d > Rules.IDENTIFY):
				continue
			var eye: float = Rules.EYE_HORSE if p.is_cav() else Rules.EYE_FOOT
			if field.can_see(p.pos, eye, e.pos, e_h):
				seen = true
				if d <= Rules.IDENTIFY:
					known = true
					break
		e.seen[watcher] = seen
		e.known[watcher] = known
		if watcher == me:
			e.spotted = seen
			e.identified = known


## The battle ends only when every group of one side has been forced to run (or is gone),
## each by its own numbers: there is no army-wide collapse (your decision, Game Design 8.7).
func _check_victory() -> void:
	if not victory_rules or winner != -1:
		return
	for side in 2:
		var standing := false
		for u in units:
			if u.side == side and u.is_active():
				standing = true
				break
		if not standing:
			winner = 1 - side
			_add_event_for(winner, "VICTORY! Every enemy group is running.")
			_add_event_for(1 - winner, "DEFEAT. Every one of your groups is running.")
			return


# ================================================================ queries (used by AI and HUD)

func units_of(side: int, active_only: bool) -> Array:
	var out := []
	for u in units:
		if u.side == side and u.state != "gone" and (not active_only or u.is_active()):
			out.append(u)
	return out


func _nearest_of(u, list: Array):
	var best = null
	var bd := INF
	for e in list:
		var d: float = u.pos.distance_to(e.pos)
		if d < bd:
			bd = d
			best = e
	return best


func _nearest_enemy(u):
	var best = null
	var bd := INF
	for e in units:
		if e.side != u.side and e.is_active():
			var d: float = u.pos.distance_to(e.pos)
			if d < bd:
				bd = d
				best = e
	return best


func _nearest_enemy_dist(u) -> float:
	var e = _nearest_enemy(u)
	return INF if e == null else u.pos.distance_to(e.pos)


func men_total(side: int) -> int:
	var n := 0.0
	for u in units:
		if u.side == side and u.state != "gone":
			n += u.men
	return int(n)



## The end screen (8.7, 15 Dec 2026): each side's men by kind, infantry (foot with shields), archers and
## the mobile unit (riders).
func kind_of(u) -> String:
	if u.is_cav():
		return "cav"
	return "arch" if u.type == "archers" else "inf"


func _roster(side: int) -> Dictionary:
	var r := {"inf": 0, "arch": 0, "cav": 0}
	for u in units:
		if u.side == side:
			r[kind_of(u)] += roundi(u.men)
	return r


var battle_seed := 0
## The end (8.7, 15 Dec 2026): once one side has no group standing, the battle slows smoothly to a stop over
## END_SLOW real seconds, then the end screen. _end_t: real seconds since.
const END_SLOW := 1.5
var _end_t := 0.0
func ended() -> bool:
	return winner != -1 and _end_t >= END_SLOW
var deployed: Array = [{"inf": 0, "arch": 0, "cav": 0}, {"inf": 0, "arch": 0, "cav": 0}]   # men of each kind at the start, a side


## One side at the end, by kind: deployed, surviving (standing, falling back or fled, alive), fallen (dead and
## wounded), and dead and wounded apart. Every group counts, those split off and those gone.
func force_summary(side: int) -> Dictionary:
	var out := {}
	for k in ["inf", "arch", "cav"]:
		out[k] = {"deployed": int(deployed[side][k]), "dead": 0.0, "wounded": 0.0}
	for u in units:
		if u.side == side:
			out[kind_of(u)]["dead"] += u.dead
			out[kind_of(u)]["wounded"] += u.wounded
	var tot := {"deployed": 0, "dead": 0.0, "wounded": 0.0}
	for k in ["inf", "arch", "cav"]:
		var r: Dictionary = out[k]
		r["fallen"] = mini(roundi(r["dead"] + r["wounded"]), r["deployed"])
		r["surviving"] = r["deployed"] - r["fallen"]
		for x in ["deployed", "dead", "wounded"]:
			tot[x] += r[x]
	tot["fallen"] = out["inf"]["fallen"] + out["arch"]["fallen"] + out["cav"]["fallen"]
	tot["surviving"] = tot["deployed"] - tot["fallen"]
	out["total"] = tot
	return out


## The spoils (8.7, your formula, 15 Dec 2026): from the beaten side's men at the start, I infantry, A archers,
## C riders, T all; each floored. The winner's spoils of war; the loser sees the same as baggage lost.
static func spoils_of(roster: Dictionary) -> Array:
	var i: int = roster["inf"]
	var a: int = roster["arch"]
	var c: int = roster["cav"]
	var t: int = i + a + c
	var horses := floori(c * 0.18)
	var mules := floori(t / 450.0)
	return [["Coin (Silver)", floori(t * 0.20), ""], ["Recovered Arrows", floori(a * 18.0), ""], ["Serviceable Weapons", floori(i * 0.20), ""],
		["Intact Shields", floori(i * 0.15), ""], ["Captured Mounts", horses + mules, "%d horses, %d mules" % [horses, mules]], ["Rations (Man-Days)", floori(t * 2.0), ""]]

## Dead (x) and wounded (y) of one side so far.
func dead_wounded(side: int) -> Vector2:
	var v := Vector2.ZERO
	for u in units:
		if u.side == side:
			v += Vector2(u.dead, u.wounded)
	return v


func men_start(side: int) -> int:
	var n := 0.0
	for u in units:
		if u.side == side:
			n += u.max_men
	return int(n)


func selected_units() -> Array:
	var out := []
	for u in units:
		if u.selected and u.state != "gone":
			out.append(u)
	return out


func time_text() -> String:
	var t := int(time)
	return "%d:%02d:%02d" % [t / 3600, (t / 60) % 60, t % 60]


## What the player knows about an enemy formation: only what can be seen from their own
## lines. Close enough to make out (1,500 m), what kind of troops and roughly how many;
## further off, only that a body of troops is there. Never its losses or how close it is to running.
func enemy_status(u) -> String:
	var doing := "Standing"
	match u.state:
		"fighting":
			doing = "Fighting"
		"routing":
			doing = "FLEEING"
		"moving":
			doing = "Moving"
	if not u.identified:
		return "A body of troops, too far off to make out\n%s" % doing
	var about := maxi(roundi(u.men / 100.0) * 100, 50)
	return "Enemy %s, about %d men\n%s" % [u.name, about, doing]


func unit_status(u) -> String:
	if u.side != me:
		return enemy_status(u)
	var doing := "Holding position"
	match u.state:
		"fighting":
			doing = _fight_text(u)
		"routing":
			if not u.can_rally:
				doing = "RUNNING"
			elif u.run_stop:
				doing = "RE-FORMING (%s)" % Rules.time_text(Rules.REFORM_TIME - u.run_clear)
			else:
				doing = "RUNNING BACK (%d of %d m)" % [roundi(u.pos.distance_to(u.run_from)), roundi(Rules.RUN_BACK)]
		"moving":
			if u.pace == "charge":
				doing = "Galloping" if u.is_cav() else "Running"
			elif u.pace == "quick":
				doing = "Trotting" if u.is_cav() else "Marching at the full step"
			else:
				doing = "Walking" if u.is_cav() else "Marching"
	if not u.pending.is_empty() and u.state == "idle":
		doing = "Order received"
	if u.shooting:
		doing = "Shooting into the marked ground"
	elif u.ammo_lock:
		doing = "Out of arrows (%s till they can shoot)" % Rules.mm_ss(ammo_wait(u))
	var text := "%s  (%s)\n%d of %d men   Dead %d   Wounded %d\n%s   %.1f km/h" % [
		u.name, u.label(), int(u.men), int(u.max_men), int(u.dead), int(u.wounded), doing, u.speed_now * 3.6]
	if float(u.stats["range"]) > 0.0:
		text += "   " + ArrowsBar.line(u)
	if u.state != "gone" and not u.fleeing:
		if u.fight_n0 > 0.0:
			text += "\nDanger %d%%: %d of %d put out in this fight, %d more coming in %d min. Falls back at %d%%, flees at %d%%" % [
				roundi(100.0 * u.bar), roundi(u.fight_n0 - u.men), roundi(u.fight_n0), roundi(expected_loss(u)),
				roundi(Rules.BAR_HORIZON / 60.0), roundi(100.0 * Rules.BAR_BACK), roundi(100.0 * Rules.BAR_FLEE)]
		else:
			text += "\nDanger 0%%: not fighting. Falls back at %d%%, flees at %d%%" % [roundi(100.0 * Rules.BAR_BACK), roundi(100.0 * Rules.BAR_FLEE)]
	text += "\nIts general: %d m behind, %d of %d messengers with him" % [
		roundi(u.gen_back), u.msg_free, Rules.MESSENGERS]
	if not u.msg_queue.is_empty():
		text += ", %d order%s waiting" % [u.msg_queue.size(), "" if u.msg_queue.size() == 1 else "s"]
	return text


## What a fighting group is doing: on which edges it is hit, and its fighting burst or pause.
func _fight_text(u) -> String:
	var worst := "front"
	for t in u.touches:
		if not _threatens(t):
			continue
		if t["edge"] == "rear" or (t["edge"] == "side" and worst == "front"):
			worst = t["edge"]
	if worst == "rear":
		return "Fighting, ATTACKED FROM THE REAR"
	if worst == "side":
		return "Fighting, ATTACKED IN THE SIDE"
	return "Fighting"


## How the side `viewer` names a group in its log.
func _who(u, viewer: int) -> String:
	if u.side == viewer:
		return "Your %s" % u.name
	return "Enemy %s" % u.name if u.known[viewer] else "Enemy troops"


## News about one group, told to each side that can see it ("%s" is the group's name).
func _add_event_about(u, text: String) -> void:
	for v in 2:
		if u.side == v or u.seen[v]:
			_add_event_for(v, text % _who(u, v))


## News for both sides.
func _add_event(text: String) -> void:
	for v in 2:
		_add_event_for(v, text)


func _add_event_for(viewer: int, text: String) -> void:
	var log: Array = events_for[viewer]
	log.append("[%s] %s" % [time_text(), text])
	if log.size() > 7:
		log.remove_at(0)


# ================================================================ input

func _zoom() -> float:
	return get_viewport().get_canvas_transform().get_scale().x


func _unit_at(p: Vector2, side: int):
	# on the map: the symbol as it is drawn (lifted in the tilted view, or nudged off a neighbour)
	for e in map_shapes:
		var mu = e[2]
		if (side == -1 or mu.side == side) and (e[1] as Rect2).has_point(p) and Geometry2D.is_point_in_polygon(p, e[0]):
			return mu
	var pad := 8.0 / _zoom()
	var best = null
	var bd := INF
	for u in units:
		if u.state == "gone" or (side != -1 and u.side != side) or not u.spotted:
			continue
		if u.col and u.trail.size() >= 2:
			# riding a route (6.5): anywhere along the column, head to tail
			var d := _col_dist(u, p)
			if d < maxf(u.width() * 0.5, 6.0 / _zoom()) + pad and d < bd:
				bd = d
				best = u
			continue
		var local: Vector2 = (p - u.pos).rotated(-u.angle)
		if absf(local.x) < maxf(u.depth(), 6.0 / _zoom()) * 0.5 + pad and absf(local.y) < maxf(u.width(), 14.0 / _zoom()) * 0.5 + pad:
			var d: float = p.distance_to(u.pos)
			if d < bd:
				bd = d
				best = u
		# or its general (clicking him is the same as clicking his group: Game Design 5)
		var dg: float = p.distance_to(u.gen_pos)
		if dg < 10.0 / _zoom() and dg < bd:
			bd = dg
			best = u
	return best


## How far p is from a column riding a route: from the nearest point of its length on the ground.
func _col_dist(u, p: Vector2) -> float:
	var s := Ride.samples(u.trail, 0.0, 3.0, int(Ride.column_length(u) / 3.0) + 1)
	if s.size() < 2:
		return p.distance_to(u.pos)
	var best := INF
	for i in range(0, s.size() - 2, 2):   # (places only: every other entry is the way it rides)
		best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, s[i], s[i + 2])))
	return best


func _update_hover() -> void:
	hovered = _unit_at(get_global_mouse_position(), -1)


func _unhandled_input(event: InputEvent) -> void:
	if not order_mode.is_empty() and _order_mode_input(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and popup != null and popup.visible:
			popup.close()   # a click anywhere else closes the pop-up
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_left_down = true
				_box_start = mb.position
			elif _left_down:
				_left_down = false
				_finish_select(mb.position, mb.shift_pressed)
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				_right_down = true
				_right_start = get_global_mouse_position()
			elif _right_down:
				_right_down = false
				# a right-click on one of your groups (or its general) opens its orders (6.1)
				var own = _own_at(get_global_mouse_position())
				if popup != null and own != null and own.takes_orders() and (get_global_mouse_position() - _right_start).length() * _zoom() < 20.0:
					if not own.selected:   # (one of several selected: they stay selected, for its Shield tab, 16 Dec 2026)
						for o in units:
							o.selected = o == own
					popup.open(own, mb.position, _screen_rect(own))
				else:
					_finish_order(get_global_mouse_position(), mb.ctrl_pressed)
	elif event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		match key.keycode:
			KEY_SPACE:
				# two players: either can pause; the friend asks the host (Game Design 14a)
				if net != null:
					net.set_paused(not paused)
				else:
					paused = not paused
			KEY_1, KEY_2, KEY_3, KEY_4:
				if not remote:   # the host sets the speed
					speed = SPEEDS[key.keycode - KEY_1]
			KEY_H:
				for u in selected_units():
					command({"kind": "halt", "unit": u.id})
			KEY_N:
				Rules.set_show_names(not Rules.show_names())
			KEY_B:
				banners = not banners
			KEY_M:
				set_messengers(not messengers)
			KEY_R:
				if net != null:
					net.new_battle()   # (the host only: both start again on a new field)
				else:
					start(randi())
			KEY_ESCAPE:
				for u in units:
					u.selected = false
			KEY_A:
				if key.ctrl_pressed:
					for u in units:
						u.selected = mine(u) and u.takes_orders()


func _finish_select(end_screen: Vector2, add: bool) -> void:
	if not add:
		for u in units:
			u.selected = false
	if end_screen.distance_to(_box_start) < 6.0:
		var u = _own_at(get_global_mouse_position())
		if u != null:
			u.selected = not u.selected if add else true
		return
	var inv := get_viewport().get_canvas_transform().affine_inverse()
	var box := Rect2(inv * _box_start, Vector2.ZERO).expand(inv * end_screen)
	for u in units:
		if mine(u) and u.state != "gone" and box.has_point(u.pos):
			u.selected = true


func _finish_order(end_world: Vector2, go_fast: bool) -> void:
	var sel := []
	for u in selected_units():
		if u.is_active():
			sel.append(u)
	if sel.is_empty():
		return
	# Only a right-click on an enemy group gives an order (attack him). A right-click or a right-drag on the ground
	# gives none: a move is given only from the card, Move, and a click where the rectangle stands. Your words,
	# 17 Dec 2026: "randomly clicking on the damn maps makes movement orders. Make sure that movement orders can
	# only be done when right clicking and selecting move." ... "even random right clicks on the map shouldn't give
	# move orders. Random clicking and dragging."
	if (end_world - _right_start).length() * _zoom() >= 20.0:
		return
	var target = _unit_at(end_world, 1 - me)
	if target != null:
		for u in sel:
			if u.type != "archers":   # (archers shoot only into a box you drag, 9.2: no order from a click on a group)
				command({"kind": "attack", "unit": u.id, "target": target.id, "fast": go_fast})


## A move refused because its straight way runs into an enemy (4.5): said in the log.
func _way_refused(u, dest: Vector2, ang: float) -> bool:
	var foe = way_blocked_by(u, dest, ang)
	if foe == null:
		return false
	_add_event_for(u.side, "%s can't go there: the straight way runs into %s. Stop against him to attack, or send a route round him." % [u.name, _who(foe, u.side)])
	return true


# ================================================================ drawing

var dbg_draw_us := 0.0   # (tests: time spent in _draw, smoothed)
func _draw() -> void:
	var t_start := Time.get_ticks_usec()
	_draw_all()
	dbg_draw_us = lerpf(dbg_draw_us, float(Time.get_ticks_usec() - t_start), 0.1)


func _draw_all() -> void:
	var z := _zoom()

	for u in units:
		if u.col and u.side == me and u.is_active() and not u.route.is_empty() and not film:
			# your column's route still ahead of it (6.5), with an arrow at its end
			var ahead := PackedVector2Array([u.pos + u.facing() * u.d * 0.5])
			ahead.append_array(PackedVector2Array(u.route))
			draw_polyline(ahead, Color(0.95, 0.82, 0.45, 0.6), 2.0 / z)
			if ahead.size() >= 2:
				var tip: Vector2 = ahead[ahead.size() - 1]
				var k := ahead.size() - 2
				while k > 0 and ahead[k].distance_to(tip) < 0.01:
					k -= 1   # (the last points can fall on the same spot: aim the arrow from the one before)
				var bk: Vector2 = (ahead[k] - tip).normalized() * 12.0 / z
				if bk != Vector2.ZERO:
					# (a plain triangle: one so small, so far out on the map, fails to triangulate as a polygon)
					draw_primitive(PackedVector2Array([tip, tip + bk.rotated(0.45), tip + bk.rotated(-0.45)]), PackedColorArray([Color(0.95, 0.82, 0.45, 0.6)]), PackedVector2Array())
		if not u.selected or not u.takes_orders():
			continue
		if u.attack_target != null:
			draw_line(u.pos, u.attack_target.pos, Color(1, 0.3, 0.2, 0.7), 2.0 / z)

	for u in units:
		if not u.fire_box.is_empty() and u.side == me:
			# (your archers' fire box, 9.2: the ground they rain arrows on)
			_draw_box(u.fire_box, z)
			draw_dashed_line(u.pos, u.fire_box["pos"], Color(0.15, 0.1, 0.05, 0.55), 1.5 / z, 6.0 / z)

	_draw_move_marks(z)   # (on the ground, under the groups)

	# far groups first, so a nearer group's raised block stands in front of one behind it
	var far_first: Array = units.duplicate()
	var fl0 := _flip()
	# (and groups falling back over all: drawn flat on the ground, they would be lost under the
	# raised blocks they run past)
	far_first.sort_custom(func(a, b): return [a.state == "routing", a.pos.y * fl0] < [b.state == "routing", b.pos.y * fl0])
	for u in far_first:
		if u.state != "gone" and u.spotted:
			_draw_unit(u, z)
	# (the symbols are drawn on their own layer under this one: _draw_symbol_layer)
	if _sym_layer == null:
		_make_symbol_layer.call_deferred()
	for u in units:
		if u.side == me and u.has_move and u.is_active() and not film and not move_marks:
			_draw_move_arrow(u, z)   # (with the marks on, their way shows it instead)
	# (drawn before the banners: a messenger leaving or coming back passes behind his general's
	# flag, not over it; Playtest notes, 9 Dec)
	# your messengers riding out and back (Game Design 5): close in, each a rider of his own
	# (men_view.gd); further out, a token of his own; gone once he is back with his general
	for c in couriers:
		if c["side"] == me:
			c["draw_off"] = Vector2.ZERO
			if z < MEN_ZOOM:
				_draw_messenger(c, z)
			else:
				# close in his rider is only a few pixels: his token rides on a short staff above
				# him, as the generals' banners do
				var hi := Vector2(0.0, -30.0 / z * _flip())
				draw_line(c["pos"], c["pos"] + hi, Color(INK, 0.85), 1.6 / z)
				var cc: Dictionary = c.duplicate()
				cc["pos"] = c["pos"] + hi
				c["draw_off"] = hi
				_draw_messenger(cc, z, true)
	# the generals and their banners, the nearer (lower on the screen) over the further
	_banner_frame()
	var gens: Array = units.filter(func(g): return g.state != "gone" and g.spotted)
	gens.sort_custom(func(a, b): return a.gen_pos.y < b.gen_pos.y)
	for u in gens:
		_draw_general(u, z)
	_bn_flush()   # the Solid look's banners, all in one draw
	if banners and commander_names and not see_through:   # their plaques over them
		for u in gens:
			_draw_general(u, z, true)
	# every group's danger bar always; its name over it only with the setting (start screen, off
	# by default)
	var t_lbl := Time.get_ticks_usec()
	_draw_labels(z, Rules.show_names())
	dbg_lbl_us = lerpf(dbg_lbl_us, float(Time.get_ticks_usec() - t_lbl), 0.1)

	if not order_mode.is_empty():
		_draw_order_mode(z)

	if _left_down:
		var mouse_screen := get_viewport().get_mouse_position()
		if mouse_screen.distance_to(_box_start) >= 6.0:
			var inv := get_viewport().get_canvas_transform().affine_inverse()
			var box := Rect2(inv * _box_start, Vector2.ZERO).expand(inv * mouse_screen)
			draw_rect(box, Color(1, 1, 1, 0.12))
			draw_rect(box, Color(1, 1, 1, 0.7), false, 1.5 / z)


## A group's general and his banner (Game Design 4.8.8), after the user's picture: a pole
## with a finial, a crossbar carrying a parchment plaque with the group's name, and the
## cloth hanging below in his side's colour. The Mobile Unit's commander carries a big
## banner with streamers, every other commander a small one with a swallowtail. Banners are
## drawn at a fixed size on the screen, within limits, so they read from far and never grow
## huge close in. So that they never hide the battle: a banner fades where it lies over men,
## almost vanishes under the mouse, and B hides them all (the pole and his piece stay).
const BANNER_PX := {true: [130.0, 190.0], false: [64.0, 96.0]}   # big / small: least and most height in pixels

## (settings, kept between battles: Game Design 15)
var banners: bool = Rules.Settings.get_v("battle", "banners"):
	set(v):
		banners = v
		Rules.Settings.put("battle", "banners", v)
var commander_names: bool = Rules.Settings.get_v("battle", "commander_names"):   # the plaques on the banners
	set(v):
		commander_names = v
		Rules.Settings.put("battle", "commander_names", v)
var _men_rects: Array[Rect2] = []   # screen rectangles of the groups in view, this frame


func _banner_frame() -> void:
	_men_rects.clear()
	var ct := get_viewport().get_canvas_transform()
	var screen := get_viewport().get_visible_rect().grow(150.0)
	for u in units:
		if u.state == "gone" or not u.spotted:
			continue
		var r := Rect2(ct * u.pos, Vector2.ZERO)
		for q in u.poly():
			r = r.expand(ct * q)
		if r.intersects(screen):
			_men_rects.append(r)


## How tall a general's banner stands on the screen, in pixels (for his words above it).
func banner_px(u) -> float:
	if not banners:
		return 14.0
	var z := _zoom()
	var t := _tilt()
	var lift := sqrt(maxf(1.0 - t * t, 0.0)) / t if t < 0.999 else 0.0
	var big: bool = u.type == "mobile"
	var lim: Array = BANNER_PX[big]
	var hb := clampf((5.5 if big else 3.2) * maxf(lift, 0.8) * z, lim[0], lim[1]) * clampf(z / 1.6, 0.5, 1.0)
	return hb * FINE_POLE + maxf(16.0, 0.28 * hb) * 1.36 if not see_through else hb   # the gold head above the pole (_draw_banner_fine)


func _draw_general(u, z: float, plaque_only := false) -> void:
	if dbg_skip == "generals":
		return
	var big: bool = u.type == "mobile"
	var t := _tilt()
	var lift := sqrt(maxf(1.0 - t * t, 0.0)) / t if t < 0.999 else 0.0
	var p: Vector2 = u.gen_pos
	if z >= MEN_ZOOM and lift > 0.0:
		p.y -= 0.8 * lift * _flip()   # from the top of his piece, 0.8 m up (men_view.gd)
	# from here on, one unit is one screen pixel, upright whatever the tilt
	draw_set_transform(p, _turn(), Vector2(1.0 / z, 1.0 / (z * t)))
	var lim: Array = BANNER_PX[big]
	var h := clampf((5.5 if big else 3.2) * maxf(lift, 0.8) * z, lim[0], lim[1]) * clampf(z / 1.6, 0.5, 1.0)   # smaller as the whole army comes into view
	var k := h / 100.0
	var ink := Color("2a1a0a")
	var col: Color = side_colors[u.side].lerp(Color(0.9, 0.9, 0.85), u.tint * 1.5)
	if u.state == "routing":
		col = col.lerp(Color(0.9, 0.9, 0.85), 0.55)
	# how much it shows: faint under the mouse, half where it covers men
	var ct := get_viewport().get_canvas_transform()
	var sp: Vector2 = ct * p
	var tall := FINE_POLE if banners and not see_through else 1.0   # (the Solid look's pole is taller)
	var box := Rect2(sp.x - 40.0 * k, sp.y - h * tall - 8.0 * k, 80.0 * k, h * 0.75 * (1.15 if tall > 1.0 else 1.0))   # the cloth and plaque (not the bare pole below)
	var a := 1.0
	if box.grow(6.0).has_point(get_viewport().get_mouse_position()):
		a = 0.15
	else:
		for r in _men_rects:
			if r.intersects(box.grow(-4.0 * k)):
				a = 0.5
				break
	var fine := banners and not see_through   # the Solid look: the new banners (_draw_banner_fine)
	var pole_w := maxf(1.5, 2.6 * k)
	if fine:
		if not plaque_only:
			_draw_banner_fine(u, big, h, k, a, Transform2D(_turn(), Vector2(1.0 / z, 1.0 / (z * t)), 0.0, p))
	elif not plaque_only:
		# the pole and its finial: a plain spearhead, the same on both sides (no faith symbols)
		var top := Vector2(0, -h)
		draw_line(Vector2.ZERO, top, Color(ink, a), pole_w)
		draw_primitive(PackedVector2Array([top + Vector2(0, -13) * k, top + Vector2(3.5, -3) * k, top + Vector2(-3.5, -3) * k]),
			PackedColorArray([Color("c9c2b0", a), Color("8c8576", a), Color("8c8576", a)]), PackedVector2Array())
	if banners and not fine and not plaque_only:
		var bar_y := -h * (0.8 if big else 0.76)
		var half := (34.0 if big else 30.0) * k
		var cw := (29.0 if big else 25.0) * k   # half the cloth's width
		var c0 := bar_y + 1.5 * k
		var c1 := bar_y + (60.0 if big else 46.0) * k
		var wave: float = Time.get_ticks_msec() / 1000.0 * 2.2 + u.id * 1.7
		# the cloth: one shape whose bottom edge ripples, shaded fold by fold (one draw, not
		# a strip at a time: frame rate)
		var n := 6
		var cloth := PackedVector2Array()
		var shades := PackedColorArray()
		var band := PackedVector2Array()
		var fringe := PackedVector2Array()
		var bottom := PackedVector2Array()
		for i in n + 1:
			var x := -cw + 2.0 * cw * i / n
			var b := c1 + sin(wave + i * 0.9) * 1.6 * k
			if not big:   # swallowtail: the bottom cut in a V
				b -= (1.0 - absf(x) / cw) * 9.0 * k
			bottom.append(Vector2(x, b))
		for i in n + 1:   # along the top, left to right
			cloth.append(Vector2(-cw + 2.0 * cw * i / n, c0))
		for i in range(n, -1, -1):   # back along the rippling bottom
			cloth.append(bottom[i])
		for i in cloth.size():
			var fold := i if i <= n else 2 * n + 1 - i
			var shade := 0.88 + 0.12 * sin(wave + fold * 0.9 + 1.2)
			shades.append(Color(col.r * shade, col.g * shade, col.b * shade, a))
		draw_polygon(cloth, shades)
		if big:   # a dark band and a fringe along the bottom
			for i in n + 1:
				band.append(bottom[i] - Vector2(0, 6.0 * k))
			for i in range(n, -1, -1):
				band.append(bottom[i])
			draw_colored_polygon(band, Color(col.r * 0.45, col.g * 0.45, col.b * 0.45, a))
			for i in n:
				fringe.append(bottom[i] + Vector2(2.0 * k, 0))
				fringe.append(bottom[i] + Vector2(2.0 * k, 4.0 * k))
			draw_multiline(fringe, Color("d8b15a", a), maxf(1.0, k))
		# a pale border inside the cloth, and for the big banner a pale ring at its heart
		var pale := Color(0.95, 0.9, 0.76, a * 0.85)
		draw_rect(Rect2(-cw + 3.0 * k, c0 + 3.0 * k, 2.0 * cw - 6.0 * k, (c1 - c0) - (16.0 if not big else 12.0) * k), pale, false, maxf(1.0, 1.4 * k))
		if big:
			draw_arc(Vector2(0, (c0 + c1) / 2.0 - 3.0 * k), 9.0 * k, 0.0, TAU, 20, pale, maxf(1.0, 2.0 * k))
			# streamers from the crossbar's ends
			for sx in [-1.0, 1.0]:
				var s0: Vector2 = Vector2(sx * half, bar_y)
				var s1: Vector2 = s0 + Vector2(sx * 2.0 * k + sin(wave + sx) * 2.0 * k, 30.0 * k)
				draw_line(s0, s1, Color(col, a), maxf(1.5, 3.0 * k))
		# the crossbar and the name plaque
		draw_line(Vector2(-half, bar_y), Vector2(half, bar_y), Color(ink, a), pole_w)
		for sx in [-1.0, 1.0]:
			draw_circle(Vector2(sx * half, bar_y), pole_w, Color("d8b15a", a))
	if banners and commander_names and (plaque_only or not fine):   # the commander's name on a plaque on the crossbar (a setting; off at first)
		var bar_y := -h * (FINE_POLE if fine else (0.8 if big else 0.76))
		var who: String = u.name + " commander"
		var fs := clampi(roundi(12.0 * k), 10, 17)
		if fine:   # on the cloth, just under the crossbar (the finial stands above it)
			bar_y += fs + 14.0
		var font := ThemeDB.fallback_font
		var tw := font.get_string_size(who, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var plaque := Rect2(-tw / 2.0 - 6.0, bar_y - fs - 9.0, tw + 12.0, fs + 7.0)   # on the crossbar, as in the picture
		draw_rect(plaque, Color(0.94, 0.89, 0.75, a))
		draw_rect(plaque, Color("6b4a24", a), false, 1.0)
		draw_string(font, Vector2(-tw / 2.0, bar_y - 6.0 - fs * 0.22), who, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color("3b2611", a))
	if u.selected and not plaque_only:
		draw_arc(Vector2(0, -4), 9.0, 0.0, TAU, 24, Color(1, 1, 1, 0.9), 1.5, true)
	draw_set_transform(Vector2.ZERO)


## The banner in the Solid look (Game Design 4.8.8): a long cloth of woven jacquard, deep green
## or deep crimson, edged and banded in raised gold with a gold rosette, hung from a crossbar
## with gold knobs on a tall dark pole carved in a twist; on top a gold blade over scroll wings
## curled like ram's horns, an orb and a socket. No sign of any faith. The big banner has a
## gold braid and fringe at its hem and streamers; the others are cut in a swallowtail edged
## in gold. All of it is baked and lit beforehand on one sheet (tools/bake_banner.gd), and
## every banner on the field is gathered into one draw (frame rate): _bn_* below.
const B_SHEET := preload("res://assets/banner/baked/banner.png")
const B_AT := {"cloth": [Rect2(0, 0, 160, 320), Rect2(168, 0, 160, 320)], "pole": Rect2(336, 0, 32, 512),
	"finial": Rect2(376, 0, 128, 192), "knob": Rect2(376, 200, 48, 48), "trim": Rect2(376, 256, 128, 40),
	"bar": Rect2(376, 304, 256, 32)}   # where each piece lies on the sheet (as tools/bake_banner.gd's ATLAS)
const FINE_POLE := 1.2   # the pole this much taller than the plain banner's, so it shows under the long cloth
var _bn_v := PackedVector2Array()
var _bn_u := PackedVector2Array()
var _bn_c := PackedColorArray()
var _bn_i := PackedInt32Array()


func _bn_uv(src: Rect2, f: Vector2) -> Vector2:
	return (src.position + src.size * f) / Vector2(B_SHEET.get_size())


## A quad of the sheet: four corners on the screen (in the banner's frame) and the piece's part.
func _bn_quad(xf: Transform2D, c: Array, src: Rect2, col: Color) -> void:
	var q := _bn_v.size()
	for j in 4:
		_bn_v.append(xf * (c[j] as Vector2))
		_bn_u.append(_bn_uv(src, [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)][j]))
		_bn_c.append(col)
	_bn_i.append_array([q, q + 1, q + 2, q, q + 2, q + 3])


func _bn_rect(xf: Transform2D, r: Rect2, src: Rect2, col: Color) -> void:
	_bn_quad(xf, [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)], src, col)


## A band along a line of points, w wide, the piece stretched along it.
func _bn_strip(xf: Transform2D, line: PackedVector2Array, w0: float, w1: float, src: Rect2, col: Color) -> void:
	var q := _bn_v.size()
	var n := line.size()
	for i in n:
		_bn_v.append(xf * (line[i] + Vector2(0, w0)))
		_bn_v.append(xf * (line[i] + Vector2(0, w1)))
		var f := float(i) / (n - 1)
		_bn_u.append(_bn_uv(src, Vector2(f, 0)))
		_bn_u.append(_bn_uv(src, Vector2(f, 1)))
		_bn_c.append(col)
		_bn_c.append(col)
	for i in n - 1:
		var j := q + i * 2
		_bn_i.append_array([j, j + 2, j + 1, j + 1, j + 2, j + 3])


func _bn_flush() -> void:
	if not _bn_i.is_empty():
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), _bn_i, _bn_v, _bn_c, _bn_u, PackedInt32Array(), PackedFloat32Array(), B_SHEET.get_rid())
	_bn_v.clear()
	_bn_u.clear()
	_bn_c.clear()
	_bn_i.clear()


func _draw_banner_fine(u, big: bool, h: float, k: float, a: float, xf: Transform2D) -> void:
	var m := Color(1, 1, 1, a)
	h *= FINE_POLE
	var pw := maxf(3.0, 4.4 * k)
	var bar_y := -h
	var half := (27.0 if big else 21.0) * k
	var cw := (22.0 if big else 17.0) * k   # half the cloth's width
	var c0 := bar_y + 0.5 * k
	var c1 := bar_y + (82.0 if big else 74.0) * k   # long: near twice as long as wide
	var wave: float = Time.get_ticks_msec() / 1000.0 * 2.2 + u.id * 1.7
	var fleeing: bool = u.state == "routing"
	var cl: Rect2 = B_AT["cloth"][u.side]
	# the pole, only where it shows (under the hem): drawn whole it shows through a faded cloth
	var under := c1 - (4.0 if big else 18.0) * k
	var po: Rect2 = B_AT["pole"]
	_bn_rect(xf, Rect2(-pw / 2.0, under, pw, -under), Rect2(po.position + Vector2(0, (under + h) / h * po.size.y), Vector2(po.size.x, -under / h * po.size.y)), m)
	# the cloth: columns of three points each (top, middle, hem), shaded fold by fold, the hem
	# swinging a little
	const N := 8
	var hem := PackedVector2Array()
	var q0 := _bn_v.size()
	for i in N + 1:
		var f := float(i) / N
		var x := -cw + 2.0 * cw * f
		var b := c1 + sin(wave + i * 0.9) * 2.0 * k
		if not big:   # swallowtail: the hem cut in a deep V
			b -= (1.0 - absf(x) / cw) * 16.0 * k
		var sway := sin(wave * 0.8 + i * 0.7) * 1.6 * k
		var shade := 0.70 + 0.30 * (0.5 + 0.5 * sin(wave + i * 0.9 + 1.2))
		if fleeing:
			shade *= 1.45   # paled, as the plain banner
		for r in 3:
			var t := r / 2.0
			var y := lerpf(c0, b, t)
			var p := Vector2(x + sway * t * t, y)
			_bn_v.append(xf * p)
			var s := lerpf(lerpf(1.0, shade, 0.35), shade, t)
			_bn_c.append(Color(s, s, s, a))
			_bn_u.append(_bn_uv(cl, Vector2(f, clampf((y - c0) / (c1 - c0), 0.0, 1.0))))
			if r == 2:
				hem.append(p)
	for i in N:
		for r in 2:
			var q := q0 + i * 3 + r
			_bn_i.append_array([q, q + 3, q + 1, q + 1, q + 3, q + 4])
	var tr: Rect2 = B_AT["trim"]
	var kn: Rect2 = B_AT["knob"]
	if big:
		_bn_strip(xf, hem, -2.5 * k, 10.0 * k, tr, m)   # the gold braid and fringe along the hem
		# streamers from the crossbar's ends, each with a gold tip
		var plain := Rect2(cl.position + Vector2(60, 240), Vector2(6, 60))   # plain cloth
		for sx in [-1.0, 1.0]:
			var s0: Vector2 = Vector2(sx * half, bar_y)
			var s1: Vector2 = s0 + Vector2(sx * 2.0 * k + sin(wave + sx) * 2.5 * k, 40.0 * k)
			var side := (s1 - s0).orthogonal().normalized() * maxf(0.75, 1.5 * k)
			_bn_quad(xf, [s0 - side, s0 + side, s1 + side, s1 - side], plain, m)
			var tip := maxf(1.0, 1.6 * k)
			_bn_rect(xf, Rect2(s1 - Vector2(tip, tip), Vector2(tip, tip) * 2.0), kn, m)
	else:
		var braid := Rect2(tr.position, Vector2(tr.size.x, 12))
		var e := maxf(0.6, 0.7 * k)
		_bn_strip(xf, hem, -e, e, braid, m)   # a gold edge along the cut
	# the crossbar, its gold knobs, and the gold head of the pole
	var bh := maxf(2.0, 3.2 * k)
	_bn_rect(xf, Rect2(-half, bar_y - bh / 2.0, 2.0 * half, bh), B_AT["bar"], m)
	var kr := maxf(2.0, 3.4 * k)
	for sx in [-1.0, 1.0]:
		_bn_rect(xf, Rect2(sx * half - kr, bar_y - kr, 2.0 * kr, 2.0 * kr), kn, m)
	var fw := maxf(16.0, 28.0 * k)
	var fh := fw * 1.5
	_bn_rect(xf, Rect2(-fw / 2.0, bar_y - fh + fw * 0.14, fw, fh), B_AT["finial"], m)


## Every man as a dot at his true size and place in the ranks (the same shapes the
## deployment screen uses), on the formation's faint outline, with its front edge marked.
## Too small to see from far away, a man is a pixel made fainter by how much of it he
## really covers. A fleeing formation has lost its ranks: the men scatter.
func _draw_unit(u, z: float) -> void:
	if dbg_skip == "units":
		return
	var col: Color = side_colors[u.side].lerp(Color(0.9, 0.9, 0.85), u.tint * 1.5)
	var routing: bool = u.state == "routing"
	if routing:
		col = col.lerp(Color(0.9, 0.9, 0.85), 0.55)
	var n: int = u.count()
	var rot: float = u.angle + PI / 2.0   # the rules' shapes face up (-y); turn them to face u.angle
	var px := 1.0 / z
	var poly: PackedVector2Array = u.poly()
	var pieces := z >= MEN_ZOOM   # the men are drawn as solid pieces (men_view.gd)
	# the ground it truly covers, faint, under its symbol: shown only as the symbol fades out (zoomed
	# in); once the symbol is whole it would only show through where its front is bitten
	var under := 1.0 - _map_amount(u, z)
	if u.col and not routing and not pieces:
		# a column on a route (6.5): a band along the ground it rides over, the head marked
		# no longer than the way its head has ridden: the rows behind are still standing where they were,
		# let go one by one as the head goes on (found 13 Dec 2026: the band was the whole column the moment
		# the order came, reaching back past the riders still in their block)
		var ridden := 0.0
		for i in range(1, u.trail.size()):
			ridden += u.trail[i].distance_to(u.trail[i - 1])
		var s := Ride.samples(u.trail, 0.0, 3.0, int(minf(Ride.column_length(u), ridden) / 3.0) + 1)
		var line := PackedVector2Array()
		for i in range(0, s.size(), 2):
			line.append(s[i])
		if line.size() >= 2:
			draw_polyline(line, col.darkened(0.2), maxf(u.width(), 2.0 * px))
		draw_line(poly[0], poly[1], col.lightened(0.5), 2.0 * px)
		if u.selected:
			draw_arc(u.pos, maxf(u.radius(), 8.0 * px) + 12.0 * px, 0.0, TAU, 48, Color(1, 1, 1, 0.9), 2.0 * px, true)
		return
	if not routing and not pieces and under > 0.0:
		var fill := col
		fill.a = 0.18 * under
		draw_colored_polygon(poly, fill)

	var k: Dictionary = Rules.KINDS[u.type]
	var dot := minf(float(k["frontage"]), float(k["rank_depth"])) * 0.55
	if not pieces:
		# Men closer together than a pixel and a half can't be told apart: the block is shaded
		# by how much of the ground the men cover, which is what all their pixels add up to.
		var cover := (dot * dot) / (float(k["frontage"]) * float(k["rank_depth"]))
		var c := col.darkened(0.35)
		if routing:
			c.a *= cover / 6.25   # spread over 2.5 x 2.5 the ground
			var spread := PackedVector2Array()
			for q in poly:
				spread.append(u.pos + (q - u.pos) * 2.5)
			draw_colored_polygon(spread, c)
		else:
			c.a *= cover * under
			draw_colored_polygon(poly, c)
	elif not pieces and _view_rect().grow(u.radius() * (3.0 if routing else 1.0)).has_point(u.pos):
		var c := col.darkened(0.35)
		if dot < px:
			c.a *= maxf((dot / px) * (dot / px), 0.02)
			dot = px
		var half := Vector2(dot, dot) / 2.0
		for i in n:
			var p := Rules.slot_local(u.type, n, u.shape(), i)
			if routing:
				var jitter := Vector2(fposmod(i * 12.9898, 1.0) - 0.5, fposmod(i * 78.233, 1.0) - 0.5)
				p = p * 2.5 + jitter * float(k["frontage"]) * 12.0
			draw_rect(Rect2(u.pos + p.rotated(rot) - half, Vector2(dot, dot)), c)

	if not routing:
		if not pieces:
			draw_line(poly[0], poly[1], Color(col.lightened(0.5), under), 2.0 * px)   # the front
	var ring := maxf(u.radius(), 8.0 * px) + 12.0 * px
	if u.selected:
		draw_arc(u.pos, ring, 0.0, TAU, 48, Color(1, 1, 1, 0.9), 2.0 * px, true)
	elif u == hovered:
		draw_arc(u.pos, ring, 0.0, TAU, 48, Color(1, 1, 1, 0.4), 1.5 * px, true)


# ---------------------------------------------------------------- map view (Game Design 4.7)

const MEN_ZOOM := 3.2       # as men_view.gd: pixels per metre at which the men are pieces
const MAP_PX := 24.0       # map view when a group's true depth would be under this many pixels
const MAP_FADE_PX := 12.0  # it fades in over this many pixels below that (no jump)
const MAP_STEPS := 10      # a symbol box is a bar of its men in tenths
const SIDE_STRONG := [Color("2e8b3a"), Color("b3203f")]   # strong side colours for the symbols

## Worn paint (Settings, The map: "Group look"): the pieces painted as old, chipped painted
## metal, deep green for us and deep maroon for them, instead of the plain colours. Both looks
## stay: the plain one is one click away. (assets/map/paint/SOURCES.txt: both CC0.)
const WORN_TEX := ["res://assets/map/paint/worn_green.png", "res://assets/map/paint/worn_red.png"]   # baked by tools/bake_paint.gd
const PIECE_SHADER := preload("res://shaders/piece.gdshader")
var worn: bool = Rules.Settings.get_v("battle", "worn", true):
	set(v):
		worn = v
		Rules.Settings.put("battle", "worn", v)
		if _sym_layer != null:
			(_sym_layer.material as ShaderMaterial).set_shader_parameter("worn", v)
var see_through: bool = Rules.Settings.get_v("battle", "see_through", false):   # symbols fade over the men as you zoom in
	set(v):
		see_through = v
		Rules.Settings.put("battle", "see_through", v)
		queue_redraw()
## Rounded (Settings, The map: "Piece edges"): the pieces' corners and edges smoothed into soft,
## noticeably curved shapes; sharp, the crisp blocks. (Your words: "try another type to change to,
## with edges smoothed out. Basically noticeably curved edges.")
var rounded: bool = Rules.Settings.get_v("battle", "rounded", false):
	set(v):
		rounded = v
		Rules.Settings.put("battle", "rounded", v)
		if _sym_layer != null:
			(_sym_layer.material as ShaderMaterial).set_shader_parameter("rounded", v)
		_piece_cache.clear()
		_mesh_cache.clear()
		_sym_sig = PackedFloat64Array()

## The pieces are drawn on a layer of their own, through the piece shader, under everything
## else the battle draws (arrows, banners, bars, names) and over the ground.
var _sym_layer: Node2D = null
var dbg_settle_us := 0.0   # (time spent, for the frame-rate checks)
var dbg_sym_us := 0.0
var _cv: CanvasItem = self   # where the symbol functions draw: the pieces' layer while it draws

func _make_symbol_layer() -> void:
	if _sym_layer != null or not is_inside_tree():
		return
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS   # the banners' baked pieces, small on screen
	_sym_layer = Node2D.new()
	_sym_layer.name = "Pieces"
	_sym_layer.show_behind_parent = true
	var m := ShaderMaterial.new()
	m.shader = PIECE_SHADER
	m.set_shader_parameter("paint_green", load(WORN_TEX[0]))
	m.set_shader_parameter("paint_red", load(WORN_TEX[1]))
	m.set_shader_parameter("plain_green", SIDE_STRONG[0])
	m.set_shader_parameter("plain_red", SIDE_STRONG[1])
	m.set_shader_parameter("worn", worn)
	m.set_shader_parameter("rounded", rounded)
	_sym_layer.material = m
	add_child(_sym_layer)
	move_child(_sym_layer, 0)
	_sym_layer.draw.connect(_draw_symbol_layer)
	get_tree().process_frame.connect(_sym_layer_check)


## The pieces are drawn again only when something they show has changed (Godot keeps what was
## drawn): the view, a group moving, turning, losing men, fighting (the shake), seen or not,
## the look. A still or paused field costs nothing here (frame rate).
var _sym_sig := PackedFloat64Array()

func _sym_layer_check() -> void:
	if not is_inside_tree():
		return   # (the battle closing: the host has left)
	var ct := get_viewport().get_canvas_transform()
	var view := PackedFloat64Array([ct.x.x, ct.x.y, ct.y.x, ct.y.y, ct.origin.x, ct.origin.y, 1.0 if see_through else 0.0, 1.0 if worn else 0.0, me, units.size()])
	var now := Time.get_ticks_msec()
	if view == _sym_view and now - _sym_at < 16:
		return   # (the view unchanged: the pieces redrawn at most 60 times a second)
	var sig := view.duplicate()
	sig.append(floorf(_shake_t * 30.0))
	for u in units:
		sig.append_array([u.pos.x, u.pos.y, u.angle, u.men, 1.0 if u.spotted else 0.0, float(u.state.hash()), 1.0 if u.col else 0.0, u.ranks, u.tint, 1.0 if u.identified else 0.0, u.move_target.x, u.move_target.y, u.touches.size(), u.trail.size()])
	if sig != _sym_sig:
		_sym_sig = sig
		_sym_view = view
		_sym_at = now
		_sym_layer.queue_redraw()


func _draw_symbol_layer() -> void:
	var z := _zoom()
	var t0 := Time.get_ticks_usec()
	_cv = _sym_layer
	var far_first: Array = units.duplicate()
	var fl0 := _flip()
	far_first.sort_custom(func(a, b): return [a.state == "routing", a.pos.y * fl0] < [b.state == "routing", b.pos.y * fl0])
	# map view (Game Design 4.7.2): shadows first, then every group's pieces
	_settle_symbols(z)
	var t1 := Time.get_ticks_usec()
	for u in far_first:
		if u.state != "gone" and u.spotted:
			_draw_symbol(u, z, true)
	for u in far_first:
		if u.state != "gone" and u.spotted:
			_draw_symbol(u, z, false)
	_cv = self
	dbg_settle_us = lerpf(dbg_settle_us, float(t1 - t0), 0.1)
	dbg_sym_us = lerpf(dbg_sym_us, float(Time.get_ticks_usec() - t1), 0.1)


const INK := Color("1c120a")


## How much the camera squashes the land top to bottom: 1 straight down, less when tilted
## (camera_rig.gd).
func _tilt() -> float:
	var sc := get_viewport().get_canvas_transform().get_scale()
	return clampf(sc.y / maxf(sc.x, 0.0001), 0.05, 1.0)


## How much of the map view shows for this group: 0 = true view only, 1 = full symbol.
func _map_amount(u, z: float) -> float:
	# Every group switches at the same zoom (Game Design 4.8.2): once the men are pieces, no
	# group is a symbol; the symbols fade in as you zoom out from there.
	# Solid (the default; your words: "They're not supposed to look transparent. That's the whole
	# point. The transparent look can be toggled to when needed."): whole until the men are pieces.
	if not see_through:
		return 1.0 if z < MEN_ZOOM else 0.0
	return clampf((MEN_ZOOM - z) / (MEN_ZOOM * 0.3), 0.0, 1.0)


## The symbol's boxes: square boxes along the group's width as it started (as many as fit, at
## least one), each as deep as the symbol: never under MAP_PX on screen, never under the true
## depth. Its front edge is the group's own front. In the group's frame: x forward, y along the line.
## The box is eaten as its men fall (your words, of your picture: "it's almost as if the groups are
## slowly being eaten as they lose men... I prefer this one. Make it mathematically consistent."):
## it keeps its full length as it started, and is eaten away from the front (the enemy's side) a
## tenth of its depth for every tenth of its men lost: what is left is always the men left.
var _boxes_held := {}   # group id -> [frame, zoom, men, its boxes]: asked for many times a frame

func _boxes(u, z: float) -> Dictionary:
	var fr := Engine.get_process_frames()
	var held: Array = _boxes_held.get(u.id, [])
	if not held.is_empty() and held[0] == fr and held[1] == z and held[2] == u.men:
		return held[3]
	var out := _boxes_now(u, z)
	_boxes_held[u.id] = [fr, z, u.men, out]
	return out


## A group deeper than one box (a Column, a deep block, a shape) has rows of boxes, each about as deep as it is wide, so
## every block is the same size and height on the screen whatever the group's depth; a shape's boxes are cut to the
## shape's own outline (your words, 17 Dec 2026, of a Wedge drawn as three huge blocks: "fix the shadows as well, so they
## adapt to every scenario. also makin arrangements causes the zoomed out to look like this"). "s" is the whole
## symbol's depth, "bs" one row's, "mask" the shape's outline (empty for the Line and the Column).
func _boxes_now(u, z: float) -> Dictionary:
	var foot := _full_footprint(u)
	var w: float
	var dep: float
	if foot.is_empty():
		w = maxf(u.width(), Rules.size_of(u.type, maxi(roundi(u.max_men), 1), u.shape()).x)
		dep = u.depth()
	else:
		w = foot["size"].x
		dep = foot["size"].y
	# never under 20 m on the ground: closer in, the symbols are only fading out over the men,
	# and more, smaller boxes cost frames (Game Design 3.6)
	var b0: float = MAP_PX / minf(z, 1.2)
	var s: float = maxf(b0, dep)
	var rows: int = 1 if Rules.KINDS[u.type]["cav"] else maxi(1, roundi(s / b0))
	var bs: float = s / rows
	var n: int = maxi(1, roundi(w / bs))
	var bw: float = (maxf(w / n, s) if n == 1 else w / n) if rows == 1 else w / n
	var front: float = dep * 0.5
	var tenths := clampi(ceili(u.men / maxf(u.max_men, 1.0) * MAP_STEPS - 0.001), 1, MAP_STEPS)
	return {"s": s, "n": n, "bw": bw, "front": front, "d": s * tenths / MAP_STEPS, "fill": float(tenths) / MAP_STEPS,
		"rows": rows, "bs": bs, "mask": foot.get("mask", [])}


## A shape's outline as it was built (all its men), in the symbol's frame (x forward, y along the line), centred: strips
## of the ground its men stand on, 1 m apart front to back, as rectangles (the same strips one after another joined).
## {} for the Line, the Column and riders.
var _foot_held := {}

func _full_footprint(u) -> Dictionary:
	if not Shapes.listed(u.formation) or Rules.KINDS[u.type]["cav"]:
		return {}
	var nf: int = (u.free["pos"] as PackedVector2Array).size() if u.formation == "free" and u.free.has("pos") else 0
	var key := [u.formation, u.shape_n, u.shape_ranks, u.type, nf]
	var held: Array = _foot_held.get(u.id, [])
	if not held.is_empty() and held[0] == key:
		return held[1]
	var sh: Dictionary
	if u.formation == "free":
		if nf == 0:
			return {}
		sh = Shapes.cut(u.free, PackedInt32Array(range(nf)), u.type, false)
	else:
		var built := maxi(u.shape_n, 1)
		sh = Shapes.listed_from(u.formation, u.type, built, PackedInt32Array(range(built)), u.shape_ranks)
	var kd: Dictionary = Rules.KINDS[u.type]
	var hx: float = float(kd["rank_depth"]) * 0.5 + 0.3   # each man's ground, forward (a little over, so no gaps)
	var hy: float = float(kd["frontage"]) * 0.5 + 0.3
	var pts := PackedVector2Array()
	var lo := Vector2(INF, INF)
	var hi := -lo
	for p in sh["pos"]:
		var q := Vector2(-(p as Vector2).y, (p as Vector2).x)   # (places: x right, y back; the symbol: x forward, y right)
		pts.append(q)
		lo = Vector2(minf(lo.x, q.x - hx), minf(lo.y, q.y - hy))
		hi = Vector2(maxf(hi.x, q.x + hx), maxf(hi.y, q.y + hy))
	var g := 1.0
	var nx := maxi(1, ceili((hi.x - lo.x) / g))
	var ny := maxi(1, ceili((hi.y - lo.y) / g))
	var cells := PackedByteArray()
	cells.resize(nx * ny)
	for q in pts:
		var x0 := clampi(floori((q.x - hx - lo.x) / g), 0, nx - 1)
		var x1 := clampi(ceili((q.x + hx - lo.x) / g) - 1, 0, nx - 1)
		var y0 := clampi(floori((q.y - hy - lo.y) / g), 0, ny - 1)
		var y1 := clampi(ceili((q.y + hy - lo.y) / g) - 1, 0, ny - 1)
		for ix in range(x0, x1 + 1):
			for iy in range(y0, y1 + 1):
				cells[ix * ny + iy] = 1
	var mid := (lo + hi) * 0.5
	var mask: Array = []
	var open: Array = []   # [the strip's runs, where it starts] while the same runs go on
	var start := 0
	for ix in nx + 1:
		var runs: Array = []
		if ix < nx:
			var iy := 0
			while iy < ny:
				if cells[ix * ny + iy] == 1:
					var j := iy
					while j < ny and cells[ix * ny + j] == 1:
						j += 1
					runs.append(Vector2i(iy, j))
					iy = j
				else:
					iy += 1
		if ix == 0:
			open = runs
			start = 0
		elif runs != open or ix == nx:
			for r in open:
				mask.append(Rect2(Vector2(lo.x + start * g, lo.y + (r as Vector2i).x * g) - mid, Vector2((ix - start) * g, ((r as Vector2i).y - (r as Vector2i).x) * g)))
			open = runs
			start = ix
	var out := {"size": Vector2(hi.y - lo.y, hi.x - lo.x), "mask": mask}
	_foot_held[u.id] = [key, out]
	return out


## A box cut to a shape's outline: the parts of it the shape covers, each one polygon (strips side by side joined).
func _clip_to_mask(sq: Rect2, mask: Array) -> Array:
	var bits: Array = []
	for m in mask:
		var r: Rect2 = sq.intersection(m)
		if r.size.x > 0.01 and r.size.y > 0.01:
			bits.append(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]))
	var out: Array = []
	for b in bits:
		var merged: Array = [b]
		var rest: Array = []
		for o in out:
			var joined: Array = Geometry2D.merge_polygons(merged[0], o)
			if joined.size() == 1:
				merged = joined
			else:
				rest.append(o)
		rest.append(merged[0])
		out = rest
	# (a hole left in a box, the middle of a Hollow Square bigger than a box can be: drawn filled)
	var kept: Array = []
	for p in out:
		var hole := false
		for o in out:
			if not is_same(o, p) and _poly_area(o) > _poly_area(p) and Geometry2D.is_point_in_polygon((p as PackedVector2Array)[0], o):
				hole = true
				break
		if not hole:
			kept.append(p)
	return kept


func _poly_area(p: PackedVector2Array) -> float:
	var a := 0.0
	for k in p.size():
		var p0: Vector2 = p[k]
		var p1: Vector2 = p[(k + 1) % p.size()]
		a += p0.x * p1.y - p1.x * p0.y
	return absf(a) * 0.5


## Map view: where the symbols are drawn, nudged from where the groups stand so no two overlap
## (your words: "they must look like they're touching each other but not fusing or getting on top
## of each other"). Each symbol is measured as it is drawn: its boxes on the ground and, seen
## through the tilted camera, the block's top lifted up the screen above them, so a block in front
## can no more cover the one behind it than their feet can overlap. Overlapping pairs are pushed
## apart the shortest way until they just touch: a group standing behind another, the same way,
## is drawn back (the front keeps its true front edge); any other pair each steps half aside.
## Only the drawing moves, never the group. Enemies are never pushed apart: riders on a group's rear
## face the same way as it, and were being drawn back off it, leaving a gap where they fight.
var map_off := {}   # group id -> how far its symbol is drawn from its place

func _symbol_shape(u, z: float, lift: float) -> PackedVector2Array:
	var b := _boxes(u, z)
	var s: float = b["s"]
	var half: float = b["bw"] * b["n"] * 0.5
	var front: float = b["front"]
	var pts := PackedVector2Array()
	var up := Vector2(0.0, lift * _flip())
	# (a shape: round what it covers, so a Wedge's empty corners don't hold its neighbours off; 17 Dec 2026)
	var corners: Array = [Vector2(front, -half), Vector2(front, half), Vector2(front - s, half), Vector2(front - s, -half)]
	if not (b["mask"] as Array).is_empty():
		corners = []
		for m in b["mask"]:
			var r: Rect2 = m
			corners.append_array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
		var hull := Geometry2D.convex_hull(PackedVector2Array(corners))
		corners = Array(hull).slice(0, hull.size() - 1)
		var pts2 := PackedVector2Array()
		for c in corners:
			var p: Vector2 = u.pos + (c as Vector2).rotated(u.angle)
			pts2.append(p)
			if lift > 0.0:
				pts2.append(p - up)
		var h2 := Geometry2D.convex_hull(pts2)
		return h2.slice(0, h2.size() - 1)
	for c in corners:
		var p: Vector2 = u.pos + c.rotated(u.angle)
		pts.append(p)
		if lift > 0.0:
			pts.append(p - up)
	return Geometry2D.convex_hull(pts) if lift > 0.0 else pts


## How far B must move (and which way) so the two shapes only touch: the shortest of the
## separating directions. Zero when they do not overlap.
func _push_apart(pa: PackedVector2Array, pb: PackedVector2Array) -> Vector2:
	var best := INF
	var dir := Vector2.ZERO
	for poly in [pa, pb]:
		var n: int = poly.size()
		for i in n:
			var e: Vector2 = poly[(i + 1) % n] - poly[i]
			if e.length_squared() < 1e-6:
				continue
			var ax := e.orthogonal().normalized()
			var amin := INF
			var amax := -INF
			for p in pa:
				var d := ax.dot(p)
				amin = minf(amin, d)
				amax = maxf(amax, d)
			var bmin := INF
			var bmax := -INF
			for p in pb:
				var d := ax.dot(p)
				bmin = minf(bmin, d)
				bmax = maxf(bmax, d)
			var o := minf(amax, bmax) - maxf(amin, bmin)
			if o <= 0.01:
				return Vector2.ZERO
			if o < best:
				best = o
				dir = ax if (bmin + bmax) >= (amin + amax) else -ax
	return dir * best


var map_shapes: Array = []   # each settled symbol as drawn, [shape, its box]: messengers keep off them
var _settled_sig := PackedFloat64Array()   # what the last settling was worked out from

func _settle_symbols(z: float) -> void:
	# nothing moved, turned, lost men or zoomed since last time: the same answer (a paused battle
	# costs nothing here)
	var sig := PackedFloat64Array([z, _tilt(), units.size()])
	for u in units:
		sig.append_array([u.pos.x, u.pos.y, u.angle, u.men, 1.0 if u.spotted else 0.0, float(u.state.hash()), 1.0 if u.col else 0.0, u.ranks])
	if sig == _settled_sig:
		if _circles_at != time and _map_amount(null, z) > 0.0:
			_settle_circles(z)   # (the men drawn as circles move on while their group stands: only they, once a step)
		return
	_settled_sig = sig
	map_off.clear()
	map_shapes.clear()
	map_circles.clear()
	if _map_amount(null, z) <= 0.0:
		return
	var tilt := _tilt()
	var list: Array = []   # [group, shape, its box round it]
	for u in units:
		if u.state != "gone" and u.spotted and not u.col and not _standing_column(u) and not _riders_strung_out(u):   # (riders drawn where their men are, a circle a small group, are not nudged either: their circles meet the enemy's symbol and stop at its edge, so they touch at every zoom; 13 Dec 2026. Running groups too: an enemy is never drawn inside one. A column is drawn at its true size: nothing to nudge)
			var lift := 0.0
			if tilt < 0.999:
				lift = float(_boxes(u, z)["bs"]) * 0.45 / tilt   # (one block's height, whatever the group's depth)
			var sh := _symbol_shape(u, z, lift)
			var r := Rect2(sh[0], Vector2.ZERO)
			for p in sh:
				r = r.expand(p)
			list.append([u, sh, r])
	for k in 8:
		var moved := false
		for i in list.size():
			for j in range(i + 1, list.size()):
				var A = list[i][0]
				var B = list[j][0]
				var same_way := absf(angle_difference(A.angle, B.angle)) <= 0.35
				var oa: Vector2 = map_off.get(A.id, Vector2.ZERO)
				var ob: Vector2 = map_off.get(B.id, Vector2.ZERO)
				var ra: Rect2 = list[i][2]
				var rb: Rect2 = list[j][2]
				if not Rect2(ra.position + oa, ra.size).intersects(Rect2(rb.position + ob, rb.size)):
					continue
				if A.side != B.side:
					# enemies: drawn touching, never one inside the other (your words, 9 Dec: "Some boxes
					# in the zoomed out view fuse. Make sure that never happens"). The whole block as drawn
					# is kept apart, half each way: where they fight they touch with no gap, and neither
					# block's raised top lies over the other (play, 9 Dec: keeping only their ground apart,
					# the nearer block still covered the foot of the further). A loose group is drawn at the
					# middle of its men, which can lie on the enemy's ground though no man stands inside another.
					var fm := _push_apart(_moved(list[i][1], oa), _moved(list[j][1], ob))
					if fm != Vector2.ZERO:
						moved = true
						map_off[B.id] = ob + fm * 0.5
						map_off[A.id] = oa - fm * 0.5
					continue
				if A.state == "routing" or B.state == "routing":
					continue   # (friends running through their own lines: as before)
				var pa: PackedVector2Array = list[i][1]
				var pb: PackedVector2Array = list[j][1]
				var mv := _push_apart(_moved(pa, oa), _moved(pb, ob))
				if mv == Vector2.ZERO:
					continue
				moved = true
				var fw := Vector2.from_angle(A.angle)
				var behind: float = (B.pos - A.pos).dot(fw)
				if same_way and absf(mv.normalized().dot(fw)) > 0.7 and absf(behind) > 0.5:
					# one close behind the other: the rear one is drawn back
					if behind < 0.0:
						map_off[B.id] = ob + mv
					else:
						map_off[A.id] = oa - mv
				else:
					map_off[B.id] = ob + mv * 0.5
					map_off[A.id] = oa - mv * 0.5
		if not moved:
			break
	for e in list:
		var o: Vector2 = map_off.get(e[0].id, Vector2.ZERO)
		map_shapes.append([_moved(e[1], o), Rect2(e[2].position + o, e[2].size), e[0]])
	_settle_circles(z)


## Riders drawn where their men are (a circle a small group of 50) are kept clear of every other group's
## drawing, as the symbols are of each other: a circle that would lie on another group's symbol or circle
## goes back the way its group came till it is right up against it (your words, 13 Dec 2026: "add
## invisible barriers every scale consistently so drawings don't overlap ... These barriers are for drawings
## only"; "it must seem like they are touching the enemy but not phasing over them"). Only the drawing moves.
var map_circles := {}   # group id -> [its circles, their radius]
var _circles_at := -1.0   # the battle time they were placed at
func _settle_circles(z: float) -> void:
	map_circles.clear()
	_circles_at = time
	if bodies == null:
		return
	for u in units:
		if u.state == "gone" or u.state == "routing" or not u.spotted or not (u.col or _standing_column(u) or _riders_strung_out(u)):
			continue
		var n: int = u.count()
		var men: PackedFloat32Array = _men_shown(u)
		if n == 0 or men.size() != n * 3:
			continue
		var s: float = float(_boxes(u, z)["s"]) if u.col else maxf(MAP_PX / minf(z, 1.2), Ride.HEAD_ROWS * float(Rules.KINDS[u.type]["rank_depth"]))
		var rad: float = s * 0.5 * 0.46
		var back: Vector2 = -u.facing()   # (the way it came)
		var placed := PackedVector2Array()
		for c0 in _mark_spots(u, men, n):
			var c: Vector2 = c0
			var tries := 0
			while tries < 100 and _circle_blocked(c, rad, u.id):
				c += back * rad
				tries += 1
			if tries > 0:
				var on: Vector2 = c - back * rad
				var off: Vector2 = c
				for it in 8:
					var mid: Vector2 = (on + off) * 0.5
					if _circle_blocked(mid, rad, u.id):
						on = mid
					else:
						off = mid
				c = off
			placed.append(c)
		map_circles[u.id] = [placed, rad]


## Would a circle here lie on another group's symbol or circle?
func _circle_blocked(c: Vector2, rad: float, own: int) -> bool:
	if _on_any_symbol(c, rad):
		return true
	for id in map_circles:
		if id == own:
			continue
		var r2: float = map_circles[id][1]
		for q in map_circles[id][0]:
			if c.distance_squared_to(q) < (rad + r2) * (rad + r2):
				return true
	return false


func _moved(poly: PackedVector2Array, by: Vector2) -> PackedVector2Array:
	if by == Vector2.ZERO:
		return poly
	var out := PackedVector2Array()
	out.resize(poly.size())
	for i in poly.size():
		out[i] = poly[i] + by
	return out


var dbg_skip := ""   # (tests: "symbols", "units" or "generals" to time the drawing without it)
func _draw_symbol(u, z: float, shadow: bool) -> void:
	if dbg_skip == "symbols":
		return
	var a := _map_amount(u, z)
	if a <= 0.0 or not _view_rect().grow(u.radius() + 300.0 / z).has_point(u.pos):   # off screen: not drawn
		return
	var px := 1.0 / z
	var b := _boxes(u, z)
	var s: float = b["s"]
	var n: int = b["n"]
	var bw: float = b["bw"]
	var front: float = b["front"]
	var d: float = b["d"]
	var fill: float = b["fill"]
	var at: Vector2 = u.pos + map_off.get(u.id, Vector2.ZERO)
	at += _shake(u, px)
	var routing: bool = u.state == "routing"
	var col: Color = SIDE_STRONG[u.side].lerp(Color(0.95, 0.95, 0.88), u.tint * 2.2)   # (a part split off: paler, 6.6)
	if routing:
		col = col.lerp(Color(0.85, 0.83, 0.78), 0.5)
	if u.col and not routing:
		_draw_column_symbol(u, shadow, s, col, a, px)
		return
	if (_standing_column(u) or _riders_strung_out(u)) and not routing:
		# riders standing as a column (the end of a route, Cancel, Halt): the same stream of rider
		# marks as when they ride, along their true length, straight back from the head (found
		# 12 Dec 2026: drawn by their depth, a column 100 m long became one drum 100 m across)
		var head: Vector2 = at + u.facing() * u.depth() * 0.5
		var sm: float = maxf(MAP_PX / minf(z, 1.2), Ride.HEAD_ROWS * float(Rules.KINDS[u.type]["rank_depth"]))
		_draw_column_symbol(u, shadow, sm, col, a, px, PackedVector2Array([head - u.facing(), head]))
		return
	# Seen through the tilted camera each box is a block standing on the ground: its top is
	# lifted by its height on the screen and the side facing the camera shows below it.
	var tilt := _tilt()
	var lift := 0.0   # the block's height, in world units along y (screen up)
	if tilt < 0.999:
		lift = float(b["bs"]) * 0.45 / tilt   # (a block's height is its own size, never the whole group's depth: 17 Dec 2026)
	var total := bw * n
	var known: bool = u.side == me or u.identified
	var cav: bool = Rules.KINDS[u.type]["cav"] and known   # (riders not yet made out: plain boxes)
	if routing:
		_draw_symbol_running(u, shadow, at, s, n, bw, front, total, col, a, px)
		return
	_draw_pieces(u, shadow, at, lift, s, n, bw, front, total, fill, col, a, px, cav, known, b)


## The symbol as real pieces (7 Dec 2026; your words: "they don't look real. They just look
## stained. Your job is to make them look like actual pieces. The marks on them should look like
## they're engraved into them", and "Maybe you should remove their outlines and make the
## realistic 3d look do all the work"): each box its own block and each riders' circle its own
## drum, drawn through shaders/piece.gdshader, which lights them from the upper left: bevelled
## edges, the side in shade and darker towards the ground, the sign cut into the top, a soft
## shadow under it. No ink outlines. Nearer pieces are drawn over further ones.
##
## A group that has lost men (your words: "The entire front straight edge of the box looks like
## it's been bitten into", "make it mathematical", "Bites in real life don't look like that", and
## "Are the two edges immune to being bitten"): the group's whole front is bitten, as one thing:
## a few round bites of uneven size, depth and spacing, overlapping where they meet, the ends
## bitten as well as the middle. What is bitten away is exactly the men lost (to the tenth) of
## the whole symbol: the bites deepen until they are as deep as they are round (about a third of
## its depth), and past that the whole front gives way behind them; they never go through its
## back. Each piece keeps what of it is inside the bitten shape; through the tilted camera the
## bites go down the whole block. Every sign stays whole and as big as it was (your words: "The
## marks itself must still be floating even though the box or cylinders have been eaten. They
## must always be in their original size."): cut into what is left, and where its piece is eaten
## away, the rest of it floats over the gap as before.
func _draw_pieces(u, shadow: bool, at: Vector2, lift: float, s: float, n: int, bw: float, front: float, total: float, fill: float, col: Color, a: float, px: float, cav: bool, known: bool, b: Dictionary) -> void:
	var back := front - s
	var pieces: Array = _piece_shapes(u, s, n, bw, back, total, fill, cav, b["rows"], b["bs"], b["mask"])
	var fl := _flip()
	var rot: float = u.angle
	var base: Color = SIDE_STRONG[u.side]
	var tint := Color(col.r / base.r, col.g / base.g, col.b / base.b, a)
	var sgn := 0
	if known:
		sgn = 3 if cav else (2 if u.type == "archers" else 1)
	var mesh := _piece_mesh(u, pieces, rot, lift * fl, sgn)
	var ci := _cv.get_canvas_item()
	if shadow:
		# on the ground, a little down and to the right of the pieces, away from the light
		var off := (Vector2(3.0, 4.0) * px + Vector2(lift * 0.5, 0.0)) * fl
		var sv: PackedVector2Array = Transform2D(rot, at + off) * (mesh["sv"] as PackedVector2Array)
		var sc := PackedColorArray()
		sc.resize(sv.size())
		sc.fill(Color(1, 1, 1, a))
		RenderingServer.canvas_item_add_triangle_array(ci, mesh["si"], sv, sc, mesh["su"])
		return
	var v: PackedVector2Array = Transform2D(rot, at) * (mesh["v"] as PackedVector2Array)
	var c := PackedColorArray()
	c.resize(v.size())
	c.fill(tint)
	RenderingServer.canvas_item_add_triangle_array(ci, mesh["i"], v, c, mesh["u"])
	if fill < 0.999 and known:
		_draw_floating_signs(u, pieces, at - Vector2(0.0, lift * fl), rot, s, n, bw, back, total, cav, a, px, b["rows"], b["bs"], b["mask"])


## A group's pieces as one mesh in its own frame, ready for the piece shader: each piece's side
## (only the walls facing the camera) and then its top, the further pieces first; and the
## shadows. Built again only when the group's pieces, its facing or the camera's tilt change, so
## a battle costs one call a group a frame.
var _mesh_cache := {}

func _piece_mesh(u, pieces: Array, rot: float, up_y: float, sgn: int) -> Dictionary:
	var bucket := posmod(roundi((rot + (PI if _flip() < 0.0 else 0.0)) / TAU * 64.0), 64)
	var key := [pieces, rot, up_y, sgn, bucket]
	var held: Array = _mesh_cache.get(u.id, [])
	if not held.is_empty() and is_same(held[0][0], pieces) and held[0][1] == rot and held[0][2] == up_y and held[0][3] == sgn and held[0][4] == bucket:
		return held[1]
	var up := Vector2(0.0, up_y).rotated(-rot)   # the lift, in the group's own frame
	var v := PackedVector2Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	var sv := PackedVector2Array()
	var su := PackedVector2Array()
	var si := PackedInt32Array()
	# far pieces first (by where they stand on the screen), so a nearer one stands in front
	var order: Array = range(pieces.size())
	var ys: Array = []
	for pc in pieces:
		ys.append((pc[1] as Rect2).get_center().rotated(rot).y * signf(up_y if up_y != 0.0 else 1.0))
	order.sort_custom(func(i, j): return ys[i] < ys[j])
	for i in order:
		var pc: Array = pieces[i]
		var poly: PackedVector2Array = pc[0]
		var sq: Rect2 = pc[1]
		var round_top: bool = pc[2]
		var pack: int = (u.id * 7 + int(pc[3]) * 5) % 16 + 16 * bucket + 1024 * u.side
		var tri := Geometry2D.triangulate_polygon(poly)
		if tri.is_empty():
			continue
		# the shadow
		var b := sv.size()
		sv.append_array(poly)
		su.append_array(_piece_uvs(poly, sq, 5 if round_top else 4, 0, 0))
		for t in tri:
			si.append(b + t)
		if up_y != 0.0:
			_piece_side(v, uv, idx, poly, up, 3 if round_top else 1, pack, rot)
			var top := PackedVector2Array()
			top.resize(poly.size())
			for k in poly.size():
				top[k] = poly[k] - up
			b = v.size()
			v.append_array(top)
		else:
			b = v.size()
			v.append_array(poly)
		uv.append_array(_piece_uvs(poly, sq, 2 if round_top else 0, sgn, pack))
		for t in tri:
			idx.append(b + t)
	var mesh := {"v": v, "u": uv, "i": idx, "sv": sv, "su": su, "si": si}
	_mesh_cache[u.id] = [key, mesh]
	return mesh


## A piece's side, in the group's frame, from its foot (poly) up to its top: only the walls that
## face the camera (the others are behind it). Across: where along the screen; up: from the
## ground (0) to the top (1).
func _piece_side(v: PackedVector2Array, uv: PackedVector2Array, idx: PackedInt32Array, poly: PackedVector2Array, up: Vector2, face: int, pack: int, rot: float) -> void:
	var nw := poly.size()
	var area := 0.0
	var x_lo := INF
	var x_hi := -INF
	var sx := PackedFloat32Array()
	sx.resize(nw)
	for k in nw:
		var p0: Vector2 = poly[k]
		var p1: Vector2 = poly[(k + 1) % nw]
		area += p0.x * p1.y - p1.x * p0.y
		sx[k] = p0.rotated(rot).x   # where it is across the screen
		x_lo = minf(x_lo, sx[k])
		x_hi = maxf(x_hi, sx[k])
	var sg := 1.0 if area > 0.0 else -1.0
	var span := maxf(x_hi - x_lo, 0.0001)
	var x0 := 8.0 + face + 0.01
	var y0 := float(pack) + 0.01
	for k in nw:
		var k1 := (k + 1) % nw
		var p0: Vector2 = poly[k]
		var p1: Vector2 = poly[k1]
		var e := p1 - p0
		if Vector2(e.y, -e.x).dot(up) * sg <= 0.0:
			continue
		var b := v.size()
		v.append_array([p0, p1, p1 - up, p0 - up])
		var u0 := x0 + (sx[k] - x_lo) / span * 0.98
		var u1 := x0 + (sx[k1] - x_lo) / span * 0.98
		uv.append_array([Vector2(u0, y0), Vector2(u1, y0), Vector2(u1, y0 + 0.98), Vector2(u0, y0 + 0.98)])
		idx.append_array([b, b + 1, b + 2, b, b + 2, b + 3])


## Each piece of a group, in the group's frame: [its shape, the square its top is measured in
## (the box, or the circle's own square), round, which piece]. Kept while nothing changes.
var _piece_cache := {}

func _piece_shapes(u, s: float, n: int, bw: float, back: float, total: float, fill: float, cav: bool, rows := 1, bs := -1.0, mask: Array = []) -> Array:
	if bs < 0.0:
		bs = s
	# a drum's outline has as many corners as it needs on the screen (fewer far out)
	var segs := 2 * clampi(roundi(minf(bs, bw) * 0.46 * _zoom() * 0.45), 5, 14)
	var key := [s, n, bw, back, total, fill, cav, segs, rounded, rows, bs, mask.size(), u.formation, u.shape_n]
	var held: Array = _piece_cache.get(u.id, [])
	if not held.is_empty() and held[0] == key:
		return held[1]
	var out: Array = []
	var shape := PackedVector2Array()
	if fill < 0.999:
		shape = _bitten_group(back, s, total, n, _shape_fill(u, back, s, total, n, fill, mask), u.id)
	if rows > 1 or not mask.is_empty():
		# rows of blocks, each cut to the shape's outline; slivers too small to see left out
		for r in rows:
			for i in n:
				var sq := Rect2(back + bs * r, -total * 0.5 + bw * i, bs, bw)
				var whole: Array
				if mask.is_empty():
					whole = [_round_rect(sq, minf(bs, bw) * ROUND_R, maxi(segs / 4, 3)) if rounded else PackedVector2Array([sq.position, Vector2(sq.end.x, sq.position.y), sq.end, Vector2(sq.position.x, sq.end.y)])]
				else:
					whole = _clip_to_mask(sq, mask)
				for poly in whole:
					if _poly_area(poly) < sq.get_area() * 0.04:
						continue
					if shape.is_empty():
						out.append([poly, sq, false, r * n + i])
					else:
						for part in Geometry2D.intersect_polygons(poly, shape):
							if part.size() >= 3:
								out.append([part, sq, false, r * n + i])
		_piece_cache[u.id] = [key, out]
		return out
	for i in n:
		var y := -total * 0.5 + bw * i
		var poly := PackedVector2Array()
		var sq: Rect2
		if cav:
			var r := Rect2(back - _drum_back(u, i, s), y, s, bw)
			var rad := minf(s, bw) * 0.46
			var c := r.get_center()
			sq = Rect2(c - Vector2(rad, rad), Vector2(rad, rad) * 2.0)
			for j in segs:
				poly.append(c + Vector2.from_angle(TAU * j / segs) * rad)
		else:
			sq = Rect2(back, y, s, bw)
			if rounded:   # its corners rounded off (the shader rounds its top to match)
				poly = _round_rect(sq, minf(s, bw) * ROUND_R, maxi(segs / 4, 3))
			else:
				poly = PackedVector2Array([sq.position, Vector2(sq.end.x, sq.position.y), sq.end, Vector2(sq.position.x, sq.end.y)])
		if shape.is_empty():
			out.append([poly, sq, cav, i])
		else:
			for part in Geometry2D.intersect_polygons(poly, shape):
				if part.size() >= 3:
					out.append([part, sq, cav, i])
	_piece_cache[u.id] = [key, out]
	return out


## How deep to bite a shape's symbol so that what is left of its outline is `fill` of it (the bites are measured on the
## box round it, and a Wedge's narrow tip loses less than a Line's front would): the men left, exactly, as the Line.
func _shape_fill(u, back: float, s: float, total: float, n: int, fill: float, mask: Array) -> float:
	if mask.is_empty() or fill >= 0.999:
		return fill
	var whole := 0.0
	for m in mask:
		whole += (m as Rect2).get_area()
	var lo := 0.0
	var hi := 1.0
	for it in 14:
		var mid := (lo + hi) * 0.5
		var bite := _bitten_group(back, s, total, n, mid, u.id)
		var kept := 0.0
		for m in mask:
			var r: Rect2 = m
			for part in Geometry2D.intersect_polygons(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]), bite):
				kept += _poly_area(part)
		if kept / maxf(whole, 0.001) < fill:
			lo = mid
		else:
			hi = mid
	return (lo + hi) * 0.5


const ROUND_R := 0.26   # a rounded piece's corner radius, of its size (as ROUND in shaders/piece.gdshader)

func _round_rect(r: Rect2, rad: float, k: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var cs := [r.position + Vector2(rad, rad), Vector2(r.end.x - rad, r.position.y + rad), r.end - Vector2(rad, rad), Vector2(r.position.x + rad, r.end.y - rad)]
	for c in 4:
		for j in k + 1:
			var ang := PI + c * PI / 2.0 + (PI / 2.0) * j / k
			out.append(cs[c] + Vector2.from_angle(ang) * rad)
	return out


## The corners' UVs as shaders/piece.gdshader reads them: what face and sign, the seed, the way it
## faces and the side packed into the whole parts; where on the piece's square, in the fractions.
func _piece_uvs(poly: PackedVector2Array, sq: Rect2, face: int, sgn: int, pack: int) -> PackedVector2Array:
	var uv := PackedVector2Array()
	uv.resize(poly.size())
	var x0 := 8.0 + face + 6.0 * sgn + 0.01
	var y0 := float(pack) + 0.01
	for k in poly.size():
		var q: Vector2 = (poly[k] - sq.position) / sq.size
		uv[k] = Vector2(x0 + clampf(q.x, 0.0, 1.0) * 0.98, y0 + clampf(q.y, 0.0, 1.0) * 0.98)
	return uv


## Where a piece has been eaten away, the rest of its sign floats over the gap, light, as big as
## it was on the whole piece.
func _draw_floating_signs(u, pieces: Array, top: Vector2, rot: float, s: float, n: int, bw: float, back: float, total: float, cav: bool, a: float, px: float, rows := 1, bs := -1.0, mask: Array = []) -> void:
	if bs < 0.0:
		bs = s
	var light := Color(0.97, 0.94, 0.85, a * 0.85)
	_cv.draw_set_transform(top, rot, Vector2.ONE)
	if cav:
		for i in n:
			var r := Rect2(back - _drum_back(u, i, s), -total * 0.5 + bw * i, s, bw)
			var c := r.get_center()
			var kept := false
			for pc in pieces:
				if int(pc[3]) == i and Geometry2D.is_point_in_polygon(c, pc[0]):
					kept = true
					break
			if not kept:
				_cv.draw_circle(c, minf(s, bw) * 0.46 * 0.30, light)
		_cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
	var lw := maxf(2.0 * px, minf(bs, bw) * 0.124)
	for k in rows * n:
		var i := k   # (the piece: its row times n, and its place along the row)
		var r := Rect2(back + bs * (k / n), -total * 0.5 + bw * (k % n), bs, bw)
		var inset := r.grow(-minf(r.size.x, r.size.y) * 0.22)
		var strokes: Array = []
		if u.type == "archers":
			var mid := inset.get_center().y
			var h := minf(inset.size.x * 0.3, inset.size.y * 0.3)
			strokes = [[Vector2(inset.position.x, mid), Vector2(inset.end.x, mid)],
				[Vector2(inset.end.x, mid), Vector2(inset.end.x - h, mid - h)],
				[Vector2(inset.end.x, mid), Vector2(inset.end.x - h, mid + h)]]
		else:
			strokes = [[inset.position, inset.end], [Vector2(inset.position.x, inset.end.y), Vector2(inset.end.x, inset.position.y)]]
		var mine: Array = []
		for pc in pieces:
			if int(pc[3]) == i:
				mine.append(pc[0])
		var whole: Array = []   # (a shape: the sign only where the box is on the shape's ground)
		if not mask.is_empty():
			for wp in _clip_to_mask(r, mask):
				if _poly_area(wp) >= r.get_area() * 0.04:
					whole.append(wp)
			if whole.is_empty():
				continue
		for st in strokes:
			var parts: Array = [PackedVector2Array(st)]
			if not whole.is_empty():
				var inside: Array = []
				for wp in whole:
					inside.append_array(Geometry2D.intersect_polyline_with_polygon(PackedVector2Array(st), wp))
				parts = inside
			for poly in mine:
				var outside: Array = []
				for part in parts:
					outside.append_array(Geometry2D.clip_polyline_with_polygon(part, poly))
				parts = outside
			for part in parts:
				if part.size() >= 2:
					_cv.draw_polyline(part, light, lw)
	_cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## The whole symbol with its front bitten, in the group's frame (x forward, y along the line):
## its back straight, its front bitten so that exactly `fill` of it is left.
func _bitten_group(back: float, s: float, total: float, n: int, fill: float, id: int) -> PackedVector2Array:
	var y0 := -total * 0.5
	var k := maxi(2, roundi(n * 0.75 + _bite_rand(id, 0, 0) * 1.5))
	var cover := lerpf(0.75, 1.15, clampf((1.0 - fill) * 2.0, 0.0, 1.0))   # bites overlap as more is eaten
	var bites: Array = []   # [centre, half width, depth 0..1, teeth]
	for j in k:
		var cy := y0 + total * (j + 0.5 + (_bite_rand(id, j, 1) - 0.5) * 0.7) / k
		var hw := total * cover / k * 0.5 * (0.7 + 0.6 * _bite_rand(id, j, 2))
		bites.append([cy, hw, 0.55 + 0.45 * _bite_rand(id, j, 3), 3 + int(_bite_rand(id, j, 4) * 2.999)])
	# how deep the front is bitten along it (0 to 1), sampled evenly
	var m := n * 14
	var prof := PackedFloat32Array()
	prof.resize(m + 1)
	var mean := 0.0
	for q in m + 1:
		var y := y0 + total * q / m
		var p := 0.0
		for b in bites:
			var t: float = (y - b[0]) / b[1]
			if absf(t) < 1.0:
				var d: float = b[2] * sqrt(1.0 - t * t) * (1.0 - 0.07 * absf(sin((t + 1.0) * 0.5 * PI * b[3])))
				p = maxf(p, d)
		prof[q] = p
		mean += p * (0.5 if q == 0 or q == m else 1.0)
	mean /= m
	var pmax := 0.0
	for p in prof:
		pmax = maxf(pmax, p)
	var lost := s * (1.0 - fill)
	var deep := minf(minf(s * 0.35, total / k * 0.45), lost / maxf(mean, 1e-3))   # round bites, never deeper than wide
	deep = maxf(minf(deep, (s * 0.97 - lost) / maxf(pmax - mean, 1e-3)), 0.0)
	var base := lost - deep * mean
	var pts := PackedVector2Array([Vector2(back, y0), Vector2(back, -y0)])
	for q in range(m, -1, -1):
		pts.append(Vector2(back + s - base - deep * prof[q], y0 + total * q / m))
	return pts


## A shape standing on the ground, raised by `up` on the screen: its whole body (the footprint
## swept up to its top) in one colour, outlined along the walls that face the camera.
func _draw_swept(w: PackedVector2Array, up: Vector2, side: Color, ink: Color, px: float) -> void:
	var pts := PackedVector2Array(w)
	var idx := PackedInt32Array(Geometry2D.triangulate_polygon(w))
	var nw := w.size()
	var area := 0.0
	for k in nw:
		var p0: Vector2 = w[k]
		var p1: Vector2 = w[(k + 1) % nw]
		area += p0.x * p1.y - p1.x * p0.y
		var b := pts.size()
		pts.append_array([p0, p1, p1 - up, p0 - up])
		idx.append_array([b, b + 1, b + 2, b, b + 2, b + 3])
	var cols := PackedColorArray()
	cols.resize(pts.size())
	cols.fill(side)
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), idx, pts, cols)
	# the walls facing the camera: their foot drawn, and an upright line where one turns away
	var sgn := 1.0 if area > 0.0 else -1.0
	var seen := PackedByteArray()
	seen.resize(nw)
	for k in nw:
		var e: Vector2 = w[(k + 1) % nw] - w[k]
		seen[k] = 1 if Vector2(e.y, -e.x).dot(up) * sgn > 0.0 else 0
	var lines := PackedVector2Array()
	for k in nw:
		if seen[k] == 1:
			lines.append_array([w[k], w[(k + 1) % nw]])
		if seen[k] != seen[(k + nw - 1) % nw]:
			lines.append_array([w[k], w[k] - up])
	if not lines.is_empty():
		draw_multiline(lines, ink, 1.5 * px)


## The bite along a front from y0 to y1: points (y, how deep, 0 to 1) from one end to the other.
## One wide round bite, as a mouth takes from a loaf: the old edge left at both corners, faint
## tooth marks along its curve, a little off centre and its own size, the same for the same box
## every time. `open` (0 to 1) widens it as more is eaten.
func _bite_profile(y0: float, y1: float, id: int, i: int, open: float = 0.5) -> PackedVector2Array:
	var W := y1 - y0
	var span := W * lerpf(0.66, 0.9, clampf(open, 0.0, 1.0)) * (0.92 + 0.08 * _bite_rand(id, i, 1))
	var start := y0 + (W - span) * (0.3 + 0.4 * _bite_rand(id, i, 2))
	var teeth := 4 + int(_bite_rand(id, i, 3) * 2.999)
	var out := PackedVector2Array([Vector2(y0, 0.0), Vector2(start, 0.0)])
	for m in range(1, 24):
		var t := -1.0 + 2.0 * m / 24.0
		var p := sqrt(1.0 - t * t)
		p *= 1.0 - 0.07 * absf(sin((t + 1.0) * 0.5 * PI * teeth))   # the tooth marks
		out.append(Vector2(start + span * (t + 1.0) * 0.5, p))
	out.append(Vector2(start + span, 0.0))
	out.append(Vector2(y1, 0.0))
	return out


func _bite_rand(id: int, i: int, j: int) -> float:
	return fposmod(sin(id * 12.9898 + i * 78.233 + j * 37.719) * 43758.5453, 1.0)


## How deep the bites go on average along their front (exact for the drawn shape).
func _bite_mean(prof: PackedVector2Array) -> float:
	var sum := 0.0
	for k in prof.size() - 1:
		sum += (prof[k + 1].x - prof[k].x) * (prof[k].y + prof[k + 1].y) * 0.5
	return sum / maxf(prof[prof.size() - 1].x - prof[0].x, 1e-6)


## A box with `fill` of its men left: its back where it was, its front bitten, its area exactly
## `fill` of the box.
func _bitten_box(r: Rect2, fill: float, id: int, i: int) -> PackedVector2Array:
	var back := r.position.x
	var s := r.size.x
	var prof := _bite_profile(r.position.y, r.end.y, id, i, (1.0 - fill) * 2.0)
	var mean := _bite_mean(prof)
	# the bites go into the old front, taking exactly the men lost: as deep as needed up to
	# 0.6 of the box, and past that the whole front gives way behind them; never through the back
	var lost := s * (1.0 - fill)
	var deep := minf(s * 0.6, lost / maxf(mean, 1e-3))
	deep = maxf(minf(deep, (s * 0.97 - lost) / maxf(1.0 - mean, 1e-3)), 0.0)
	var base := lost - deep * mean
	var pts := PackedVector2Array([Vector2(back, r.position.y), Vector2(back, r.end.y)])
	for k in range(prof.size() - 1, -1, -1):
		pts.append(Vector2(back + s - base - deep * prof[k].y, prof[k].x))
	return pts


var _disc_cut := {}   # fill -> where the cut goes across a circle for that much of it left

## A riders' circle with `fill` of its men left: the back of it, cut across where exactly `fill`
## of the circle's area is behind the cut, and that cut bitten.
func _bitten_disc(r: Rect2, fill: float, id: int, i: int) -> PackedVector2Array:
	var rad := minf(r.size.x, r.size.y) * 0.46
	var c := r.get_center()
	var key := snappedf(fill, 0.001)
	if not _disc_cut.has(key):
		# the area behind x = q (circle of radius 1) is 1 - (acos q - q sqrt(1 - q^2)) / pi of it
		var lo := -1.0
		var hi := 1.0
		for it in 40:
			var q := (lo + hi) * 0.5
			var kept := 1.0 - (acos(q) - q * sqrt(1.0 - q * q)) / PI
			if kept < fill:
				lo = q
			else:
				hi = q
		_disc_cut[key] = (lo + hi) * 0.5
	var q: float = _disc_cut[key]
	var al := acos(q)
	var pts := PackedVector2Array()
	for j in 17:
		var t := al + (TAU - 2.0 * al) * j / 16.0
		pts.append(c + Vector2(cos(t), sin(t)) * rad)
	var wy := rad * sqrt(1.0 - q * q)
	if wy < rad * 0.15:
		return pts
	var prof := _bite_profile(c.y - wy, c.y + wy, id, i)
	var mean := _bite_mean(prof)
	var h := minf(rad * 0.35, rad * (q + 0.85) / maxf(1.0 - mean, 1e-3))
	h = maxf(h, 0.0)
	for k in range(1, prof.size() - 1):
		var y: float = prof[k].x
		var x := c.x + q * rad + h * (mean - prof[k].y)
		var dy := y - c.y
		x = minf(x, c.x + sqrt(maxf(rad * rad - dy * dy, 0.0)))   # never outside the circle
		pts.append(Vector2(x, y))
	return pts


## A running group: its boxes break apart and drift back, faded.
func _draw_symbol_running(u, shadow: bool, at: Vector2, s: float, n: int, bw: float, front: float, total: float, col: Color, a: float, px: float) -> void:
	if shadow:
		_cv.draw_set_transform(at + Vector2(3.0, 4.0) * px * _flip(), u.angle, Vector2.ONE)
	else:
		_cv.draw_set_transform(at, u.angle, Vector2.ONE)
	var fa := a * 0.55
	for i in n:
		var r := Rect2(front - s, -total * 0.5 + bw * i, s, bw)
		var j := Vector2(-s * (0.3 + 0.25 * fposmod(i * 0.618, 1.0)), (fposmod(i * 0.37, 1.0) - 0.5) * s * 0.6)
		r = Rect2(r.position + j, r.size * 0.8)
		if shadow:
			_cv.draw_rect(r, Color(0, 0, 0, 0.35 * a * 0.5))
		else:
			_cv.draw_rect(r, Color(col, fa))
			_cv.draw_rect(r, Color(INK, fa), false, 1.5 * px)
	_cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## The sign inside a box: an X for foot, an arrow (pointing at the enemy) for archers.
func _draw_sign(type: String, r: Rect2, a: float, px: float) -> void:
	var c := Color(0.97, 0.94, 0.85, a)
	var inset := r.grow_individual(-r.size.x * 0.22, -r.size.y * 0.22, -r.size.x * 0.22, -r.size.y * 0.22)
	var w := maxf(2.0 * px, minf(r.size.x, r.size.y) * 0.08)
	if type == "archers":
		var mid := inset.get_center().y
		draw_line(Vector2(inset.position.x, mid), Vector2(inset.end.x, mid), c, w)
		var h := inset.size.x * 0.35
		draw_line(Vector2(inset.end.x, mid), Vector2(inset.end.x - h, mid - h), c, w)
		draw_line(Vector2(inset.end.x, mid), Vector2(inset.end.x - h, mid + h), c, w)
	else:
		draw_line(inset.position, inset.end, c, w)
		draw_line(Vector2(inset.position.x, inset.end.y), Vector2(inset.end.x, inset.position.y), c, w)


## Riders: a circle in place of each box, so the group is a row of circles.
## Riders on a route in map view (6.5): a stream of rider marks along the ground the column
## rides over, two or three abreast and a little out of step, like horsemen surging round a
## flank (after your picture of Khalid's horse, 6 Dec 2026).
## One dot stands for MEN_PER_DOT riders (your words: "the number of dots is the total number of
## soldiers divided by another number"), so losses take dots away. Where the column is too short
## on screen to show them all apart, the stream of dots runs on back along its way (map marks are
## larger than life, as the boxes are).
const MEN_PER_DOT := 25

## Riders standing as a column, not riding: narrower than deep (a line of riders is never so).
## Riders many of whom are still well outside their block (a column stopped at the enemy, the men behind
## still riding up; a line widening along his): on the map they are drawn where their men are, a circle a
## small group, not as one symbol at the block (found 13 Dec 2026: the moment the column stopped, the map
## snapped to one rider symbol at the enemy with 150 m of riders still coming). Worked out once a step.
var _strung := {}   # group id -> [battle time, strung out]
func _riders_strung_out(u) -> bool:
	if not u.is_cav() or u.col or bodies == null:
		return false
	var had = _strung.get(u.id)
	if had != null and had[0] == time:
		return had[1]
	var men: PackedFloat32Array = _men_shown(u)
	var n: int = men.size() / 3
	var out := 0
	for i in range(0, n, 4):
		if _dist_to_block(Vector2(men[i * 3], men[i * 3 + 1]), u) > 5.0:
			out += 1
	var strung: bool = n > 0 and out * 4 > n * 0.05
	_strung[u.id] = [time, strung]
	return strung


func _standing_column(u) -> bool:
	return not u.col and not u.loose and Rules.KINDS[u.type]["cav"] and u.depth() > u.width() * 2.0


func _draw_column_symbol(u, shadow: bool, s: float, col: Color, a: float, px: float, trail := PackedVector2Array()) -> void:
	var rd := float(Rules.KINDS[u.type]["rank_depth"])
	var length: float = ceilf(float(u.count()) / mini(Ride.COL_FILES, u.count())) * rd
	var count := maxi(ceili(u.men / MEN_PER_DOT), 1)
	var dot := s * 0.5
	var step := maxf(dot * 0.32, length / count)   # three abreast, a little out of step
	var n: int = u.count()
	var men: PackedFloat32Array = _men_shown(u)
	if n > 0 and men.size() == n * 3:
		# one mark for each small group of men standing together, at its middle: it goes where they go (your
		# words, 13 Dec 2026: "it snaps into this look. these green circles must slowly form a column based
		# on the how the men are moving"; "One circle per small group of soldiers"). Drawn along the route,
		# the column stood finished the moment the order came, while its men were still forming it.
		# (each circle placed once a step clear of every other group's drawing, right up against it where
		# they meet: _settle_circles. Found 13 Dec 2026: put at the nearest edge of a symbol it lay on, the
		# head was drawn through the enemy and past him)
		var settled = map_circles.get(u.id)
		var spots: PackedVector2Array = settled[0] if settled != null else _mark_spots(u, men, n)
		for c0 in spots:
			var c: Vector2 = c0
			if shadow:
				_cv.draw_circle(c + Vector2(3.0, 4.0) * px * _flip(), dot * 0.46, Color(0, 0, 0, 0.3 * a))
				continue
			_cv.draw_circle(c, dot * 0.46, Color(col, a))
			_cv.draw_arc(c, dot * 0.46, 0.0, TAU, 14, Color(INK, a), 1.5 * px)
		return
	var way: PackedVector2Array = u.trail if trail.is_empty() else trail
	# the stream begins where its head comes out of any other symbol, back along its own way (found 13 Dec
	# 2026: at the enemy, the head lay deep in his symbol, drawn larger than life, and its marks were put at
	# the nearest edge of it, his far side: the column was drawn reaching through him and past)
	var first := dot * 0.5
	while first < dot * 0.5 + 400.0:
		var hp := Ride.samples(way, first, 1.0, 1)
		if hp.is_empty() or not _on_any_symbol(hp[0], dot * 0.46):
			break
		first += dot * 0.25
	var pts := Ride.samples(way, first, step, count)
	var seed: float = u.id * 1.618
	for i in count:
		var p: Vector2 = pts[i * 2]
		var dir: Vector2 = pts[i * 2 + 1]
		var h := fposmod(i * 0.7548777 + seed, 1.0) - 0.5
		var lane := float(i % 3 - 1) * 0.95 + h * 0.35
		var c: Vector2 = _clear_of_symbols(p + dir.orthogonal() * lane * dot - dir * h * dot * 0.25, dot * 0.46)
		if shadow:
			_cv.draw_circle(c + Vector2(3.0, 4.0) * px * _flip(), dot * 0.46, Color(0, 0, 0, 0.3 * a))
			continue
		_cv.draw_circle(c, dot * 0.46, Color(col, a))
		_cv.draw_arc(c, dot * 0.46, 0.0, TAU, 14, Color(INK, a), 1.5 * px)


## A rider mark of a column kept off every other group's symbol: where it would lie on one, it is
## put just outside its nearest edge, touching it (your words, 12 Dec 2026: "they seem to be fusing
## with the group over the group"; as for the boxes: "touching each other but not fusing or getting
## on top of each other"). The symbols are drawn larger than life in map view, so without this a
## column riding past a group a few metres off was drawn across it.
const MEN_PER_MARK := 50   # men to a circle where riders are drawn where they stand (your words, 13 Dec 2026: "increase number of men per circle so it reduces number of circles, while keeping it look good")
## The middles of the small groups of men standing together, MEN_PER_MARK each: the men are cut in
## two across the longer way they spread, again and again, till each part is small enough. Worked out
## once a step.
var _spots := {}   # group id -> [battle time, spots]
func _mark_spots(u, men: PackedFloat32Array, n: int) -> PackedVector2Array:
	var had = _spots.get(u.id)
	if had != null and had[0] == time and (had[1] as PackedVector2Array).size() > 0:
		return had[1]
	var f: Vector2 = u.facing()
	var r := Vector2(-f.y, f.x)
	var pf := PackedFloat32Array()
	var pr := PackedFloat32Array()
	pf.resize(n)
	pr.resize(n)
	for i in n:
		var p := Vector2(men[i * 3], men[i * 3 + 1])
		pf[i] = p.dot(f)
		pr[i] = p.dot(r)
	var room := 4096.0 if n < 4096 else 1048576.0   # (room below each key for a man's number)
	var out := PackedVector2Array()
	var todo: Array = [range(n)]
	while not todo.is_empty():
		var part: Array = todo.pop_back()
		if part.size() <= MEN_PER_MARK:
			var sum := Vector2.ZERO
			for i in part:
				sum += Vector2(men[i * 3], men[i * 3 + 1])
			out.append(sum / part.size())
			continue
		var lo_f := INF
		var hi_f := -INF
		var lo_r := INF
		var hi_r := -INF
		for i in part:
			lo_f = minf(lo_f, pf[i]); hi_f = maxf(hi_f, pf[i])
			lo_r = minf(lo_r, pr[i]); hi_r = maxf(hi_r, pr[i])
		var key: PackedFloat32Array = pf if hi_f - lo_f >= hi_r - lo_r else pr
		# (sorted by the engine: each man's key to the millimetre, his number below it; 13 Dec 2026, 3.6: a
		# comparison made in script for every pair cost 4 ms a step in a fight. Drawing only)
		var lo: float = lo_f if key == pf else lo_r
		var ks := PackedFloat64Array()
		ks.resize(part.size())
		for k in part.size():
			ks[k] = floorf((key[part[k]] - lo) * 1000.0) * room + part[k]
		ks.sort()
		for k in ks.size():
			part[k] = int(fmod(ks[k], room))
		var half: int = clampi(roundi(part.size() * 0.5 / MEN_PER_MARK) * MEN_PER_MARK, MEN_PER_MARK, part.size() - 1)   # (cut at a whole number of marks: every mark MEN_PER_MARK men, but one)
		todo.append(part.slice(0, half))
		todo.append(part.slice(half))
	_spots[u.id] = [time, out]
	return out


func _on_any_symbol(c: Vector2, rad: float) -> bool:
	for e in map_shapes:
		if (e[1] as Rect2).grow(rad).has_point(c) and _on_shape(c, rad, e[0]):
			return true
	return false


func _clear_of_symbols(c: Vector2, rad: float) -> Vector2:
	var hit: Array = []
	for e in map_shapes:
		if (e[1] as Rect2).grow(rad).has_point(c) and _on_shape(c, rad, e[0]):
			hit.append(e)
	if hit.is_empty():
		return c
	# the nearest place clear of every symbol: just outside one of the edges it lies on
	var best := c
	var best_d := INF
	for e in hit:
		var poly: PackedVector2Array = e[0]
		var mid: Vector2 = (e[1] as Rect2).get_center()
		for i in poly.size():
			var a: Vector2 = poly[i]
			var b: Vector2 = poly[(i + 1) % poly.size()]
			if a.distance_squared_to(b) < 1e-6:
				continue
			var n: Vector2 = (b - a).orthogonal().normalized()
			if n.dot((a + b) * 0.5 - mid) < 0.0:
				n = -n
			var q: Vector2 = Geometry2D.get_closest_point_to_segment(c, a, b) + n * (rad + 0.01)
			var d := q.distance_squared_to(c)
			if d >= best_d:
				continue
			var clear := true
			for o in map_shapes:
				if (o[1] as Rect2).grow(rad).has_point(q) and _on_shape(q, rad * 0.98, o[0]):
					clear = false
					break
			if clear:
				best = q
				best_d = d
	return best


func _on_shape(c: Vector2, rad: float, poly: PackedVector2Array) -> bool:
	if Geometry2D.is_point_in_polygon(c, poly):
		return true
	for i in poly.size():
		if Geometry2D.get_closest_point_to_segment(c, poly[i], poly[(i + 1) % poly.size()]).distance_to(c) < rad:
			return true
	return false


func _draw_riders(r: Rect2, col: Color, a: float, px: float) -> void:
	var rad := minf(r.size.x, r.size.y) * 0.46
	var c := r.get_center()
	draw_circle(c, rad, Color(col, a))
	draw_arc(c, rad, 0.0, TAU, 16, Color(INK, a), 1.5 * px)
	draw_circle(c, rad * 0.28, Color(0.97, 0.94, 0.85, a))


## Your group's move order: a broad arrow from the group to where it is going (4.7.3).
func _draw_move_arrow(u, z: float) -> void:
	if not (z > 0.0 and is_finite(z)):
		return   # (no screen to draw it on)
	var px := 1.0 / z
	var from: Vector2 = u.pos
	var to: Vector2 = u.move_target
	var d := to - from
	var l := d.length()
	if l * z < 30.0:
		return
	var dir := d / l
	var side := dir.orthogonal()
	var half := 6.0 * px
	var head := minf(26.0 * px, l * 0.5)
	var neck := to - dir * head
	var start := from + dir * minf(u.depth() * 0.5 + 8.0 * px, l * 0.4)
	# (drawn from its tip: a shape this small, far out on the map, fails to triangulate in map numbers)
	var poly := PackedVector2Array([
		start + side * half, neck + side * half, neck + side * half * 2.6, to,
		neck - side * half * 2.6, neck - side * half, start - side * half])
	for i in poly.size():
		poly[i] -= to
	var fill := Color(SIDE_STRONG[0], 0.55)
	draw_set_transform(to)
	draw_colored_polygon(poly, fill)
	poly.append(poly[0])
	draw_polyline(poly, Color(INK, 0.7), 1.5 * px, true)
	draw_set_transform(Vector2.ZERO)


## Where your groups are going (Settings, on at first; your words, 16 Dec 2026: "always see a slight glowing outline of
## [where] you have instructed your group to go to. and slight lesser glowing pathway ... It must be subtle. And not
## disturb the view"). Each group of yours with a move ordered, from the order (its messenger still riding: fainter) till
## it stands there: the block it will stand in, its size, shape and facing, softly glowing on the ground, its front a
## touch brighter; and a fainter way from the group to it, fading toward the group. Drawn under the groups.
var move_marks: bool = Rules.Settings.get_v("battle", "move_marks", true):
	set(v):
		move_marks = v
		Rules.Settings.put("battle", "move_marks", v)
		queue_redraw()

const MARK_GLOW := Color(1.0, 0.93, 0.74)   # (warm pale light: reads on grass and on the dry ground alike)


func _draw_move_marks(z: float) -> void:
	if not move_marks or film or not (z > 0.0 and is_finite(z)):
		return
	var px := 1.0 / z
	var view := _view_rect().grow(200.0)
	for u in units:
		if u.side != me or not u.is_active() or u.state == "routing" or u.fleeing:
			continue
		var to := Vector2.INF
		var faint := 1.0
		var o = order_on_way(u, "move")
		if o != null:
			to = o["pos"]
			faint = 0.6   # (on its way to them)
		elif u.has_move:
			to = u.move_target
		if to == Vector2.INF or u.pos.distance_to(to) * z < 14.0:
			continue
		if not (view.has_point(to) or view.has_point(u.pos)):
			continue
		var f: Vector2 = u.facing()
		var poly: PackedVector2Array = Rules.poly_of(u.type, u.count(), u.shape(), to, u.angle + PI / 2.0)
		var soft: Array = Geometry2D.offset_polygon(poly, 2.5 * px, Geometry2D.JOIN_ROUND)
		var ring: PackedVector2Array = soft[0] if not soft.is_empty() else poly
		ring.append(ring[0])
		# the way: from the group's edge toward the place to the place's edge, a wide faint glow and a thin core, both
		# fading toward the group
		var dir: Vector2 = (to - u.pos).normalized()
		var a0: Vector2 = u.pos + dir * _edge_reach(u, dir)
		var a1: Vector2 = to - dir * _edge_reach(u, dir)
		if (a1 - a0).dot(dir) * z > 10.0:
			var pts := PackedVector2Array([a0, a0.lerp(a1, 0.5), a1])
			for layer in [[12.0, 0.035], [6.0, 0.07], [1.6, 0.42]]:
				var al: float = layer[1] * faint
				draw_polyline_colors(pts, PackedColorArray([Color(MARK_GLOW, 0.0), Color(MARK_GLOW, al * 0.7), Color(MARK_GLOW, al)]), layer[0] * px, true)
		# the place: a breath of light inside, a soft glow round it, a fine bright line
		draw_colored_polygon(poly, Color(MARK_GLOW, 0.07 * faint))
		for layer in [[16.0, 0.03], [9.0, 0.055], [4.5, 0.1], [1.4, 0.6]]:
			draw_polyline(ring, Color(MARK_GLOW, layer[1] * faint), layer[0] * px, true)
		# its front, the way it will face
		var w: float = Rules.size_of(u.type, u.count(), u.shape()).x * 0.5
		var side := Vector2.from_angle(u.angle + PI / 2.0)
		var front: Vector2 = to + f * (Rules.size_of(u.type, u.count(), u.shape()).y * 0.5 + 2.5 * px)
		draw_line(front - side * (w - 1.0 * px), front + side * (w - 1.0 * px), Color(MARK_GLOW, 0.8 * faint), 2.2 * px, true)


## How far from u's centre its block's edge lies, going the way dir.
func _edge_reach(u, dir: Vector2) -> float:
	var h: Vector2 = Rules.size_of(u.type, u.count(), u.shape()) * 0.5
	var loc: Vector2 = dir.rotated(-(u.angle + PI / 2.0))
	var tx: float = h.x / absf(loc.x) if absf(loc.x) > 0.0001 else INF
	var ty: float = h.y / absf(loc.y) if absf(loc.y) > 0.0001 else INF
	return minf(tx, ty)


var _vr_frame := -1   # (the view, worked out once a frame: it is asked for by every group)
var _vr := Rect2()

func _view_rect() -> Rect2:
	var fr := Engine.get_process_frames()
	if fr == _vr_frame:
		return _vr
	var inv := get_viewport().get_canvas_transform().affine_inverse()
	var vp := get_viewport().get_visible_rect().size
	_vr = Rect2(inv * Vector2.ZERO, Vector2.ZERO).expand(inv * vp)
	_vr_frame = fr
	return _vr



## Name tags, placed so that no tag covers another: groups nearest the bottom of the screen
## (yours, usually) are placed first; a tag that would cover one already placed is lifted
## until it is clear, with a thin line down to its group.
var labels_hidden := false   # (picture scripts only: no bars or names over the groups; not in the game)

func _draw_labels(z: float, names: bool) -> void:
	if labels_hidden:
		return
	var placed: Array[Rect2] = []
	var list: Array = []
	var view := _view_rect().grow(60.0 / z)
	for u in units:
		if u.state != "gone" and u.spotted and view.has_point(u.pos):   # (off the screen: not drawn)
			list.append(u)
	var fl := _flip()
	list.sort_custom(func(a, b): return a.pos.y * fl > b.pos.y * fl)
	for u in list:
		# a teammate's group always carries its name and theirs, so you can tell whose it is
		var nm: bool = names or (net != null and u.side == me and not mine(u))
		var tag := _tag(u, z)
		if not nm:
			tag["bw"] = clampf(u.width() * z - 4.0, 80.0, 110.0)   # (room for its two points' words)
		tag["bw"] = maxf(tag["bw"], 80.0)
		var wd := _bar_words(u)
		var h: float = (47.0 if nm else 24.0) - (0.0 if wd else 13.0)
		var up := 8.0 if arrows_shown(u) else 0.0   # (the danger bar and name lifted clear of the arrows bar: _draw_label)
		h += up + (7.0 if arrows_shown(u) else 0.0)   # (the arrows bar under the danger bar)
		var lift := 0.0
		for i in 12:
			var top := (-60.0 if nm else -37.0) + (0.0 if wd else 13.0) - up
			var r := Rect2(tag["anchor"] + Vector2(-tag["bw"] / 2.0, top - lift) / z * fl, Vector2.ZERO).expand(tag["anchor"] + Vector2(tag["bw"] / 2.0, top - lift + h) / z * fl)
			var clear := true
			for p in placed:
				if p.intersects(r):
					clear = false
					break
			if clear or i == 11:
				placed.append(r)
				break
			lift += 24.0
		_draw_label(u, z, tag, lift, nm)


## What a group's tag says, how wide it is (screen pixels) and where it hangs.
## (worked out afresh only when the group, the zoom or the tilt has changed: it is asked every frame)
var _tag_cache := {}   # group id -> [what it depended on, the tag]
func _tag(u, z: float) -> Dictionary:
	var key := [u.pos, u.angle, u.men, u.ranks, z, _tilt(), map_off.get(u.id, Vector2.ZERO), u.name, u.identified, me, commander(u), seat, u.formation, u.shape_ver, u.wide]   # (its shape too: a Wedge's tag stood where its Line's had, on the Wedge's tip; 17 Dec 2026)
	var c = _tag_cache.get(u.id)
	if c != null and c[0] == key:
		return (c[1] as Dictionary).duplicate()
	var t := _tag_fresh(u, z)
	_tag_cache[u.id] = [key, t]
	return t.duplicate()


func _tag_fresh(u, z: float) -> Dictionary:
	var font := ThemeDB.fallback_font
	var fs := 13
	var text: String = u.name if u.side == me else (u.name if u.identified else "?")
	if u.side == me and not mine(u):
		text += "  (%s)" % teammate_name(u)   # a teammate's group: theirs to command
	# just above the top of the group as drawn (a line is far wider than deep, so its half-width
	# would float the tag well above it)
	var fl := _flip()   # (the friend's view is turned round: the top of the screen is the south)
	var top: float = u.pos.y * fl
	for q in u.poly():
		top = minf(top, q.y * fl)
	if _map_amount(u, z) > 0.0:
		# in map view: above the symbol's boxes
		var b := _boxes(u, z)
		var half: float = b["bw"] * b["n"] * 0.5
		for q in [Vector2(b["front"], -half), Vector2(b["front"], half), Vector2(b["front"] - b["s"], -half), Vector2(b["front"] - b["s"], half)]:
			top = minf(top, (u.pos + map_off.get(u.id, Vector2.ZERO) + (q as Vector2).rotated(u.angle)).y * fl)
		if _tilt() < 0.999:
			top -= b["bs"] * 0.45 / _tilt()   # (the block stands up from the ground: above its lifted top)
	var anchor := Vector2(u.pos.x, (minf(top, u.pos.y * fl - 8.0 / z) + 18.0 / z) * fl)
	var sw := _text_w(text, fs)
	# side by side in the line, groups are often narrower on screen than their full name:
	# then "Infantry 3" becomes "Inf 3", so neighbouring tags don't cover each other
	var room: float = u.width() * z - 4.0
	if sw + 12.0 > room:
		text = text.replace("Infantry", "Inf").replace("Archers", "Arch").replace("Mobile Unit", "Mobile")
		sw = _text_w(text, fs)
	var bw := maxf(sw + 10.0, minf(54.0, room))
	return {"text": text, "sw": sw, "bw": bw, "anchor": anchor}


func _draw_label(u, z: float, tag: Dictionary, lift: float, names: bool) -> void:
	var font := ThemeDB.fallback_font
	var fs := 13
	var text: String = tag["text"]
	var sw: float = tag["sw"]
	var bw: float = tag["bw"]
	draw_set_transform(tag["anchor"], _turn(), Vector2(1.0 / z, 1.0 / (z * _tilt())))   # (screen pixels, not squashed by the tilt)
	if lift > 0.0:
		draw_line(Vector2(0, -14.0 - lift), Vector2(0, -12), Color("6b4a24"), 1.5)
	draw_set_transform(tag["anchor"] - Vector2(0, lift) / z * _flip(), _turn(), Vector2(1.0 / z, 1.0 / (z * _tilt())))   # (screen pixels, not squashed by the tilt)
	var up := 8.0 if arrows_shown(u) else 0.0   # (room for the arrows bar under the danger bar, a clear gap between them)
	if names:
		var box := Rect2(-bw / 2.0, -60 - up, bw, 20)   # (over the bar and its words)
		draw_rect(box, Color("efe2bf") if u.side == me else Color("f1d6dd"))
		draw_rect(box, Color("6b4a24"), false, 1.5)
		draw_string(font, Vector2(-sw / 2.0, -45 - up), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color("3b2611"))
	# the danger bar (8.5; danger_bar.gd): its mark where they fall back, its end where they flee
	if bar_shown(u):
		DangerBar.paint(self, Rect2(-bw / 2.0, -21 - up, bw, 7), DangerBar.fill_of(u), u.fleeing, 10 if _bar_words(u) else 0, false, true)
	# the arrows bar (9.2), under it with a gap: your archers' arrows left
	if arrows_shown(u):
		ArrowsBar.paint(self, Rect2(-bw / 2.0, -12, bw, 5), ArrowsBar.fill_of(u))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Lets the AI command a side too (both sides, for AI against AI).
func add_ai(side: int) -> void:
	var a = EnemyAI.new()
	a.battle = self
	a.side = side
	ais.append(a)


## Two or more players on a side (Game Design 14a): each commands their own groups.
## Yours: on your side, and commanded by you (or by a teammate who left and handed them to you).
func mine(u) -> bool:
	return u.side == me and commander(u) == seat


## Who commands the group now: its own player, or the teammate standing in for them.
func commander(u) -> int:
	return int(stand_in[u.side].get(u.lead, u.lead))


func teammate_name(u) -> String:
	var names: Array = lead_names[u.side]
	var c := commander(u)
	return String(names[c]) if c >= 0 and c < names.size() else "your teammate"


## Shares a side's groups out among its `n` players along the line, the way an army was
## commanded by wings: the first player takes the left (as that side looks at the enemy), the
## next the part to their right, and so on, each about the same number of groups.
func share_out(side: int, n: int) -> void:
	var own: Array = units.filter(func(u): return u.side == side)
	if own.is_empty():
		return
	var facing := Vector2.ZERO
	for u in own:
		facing += u.facing()
	var right: Vector2 = facing.normalized().orthogonal() * -1.0   # (y points down the screen)
	own.sort_custom(func(a, b): return a.pos.dot(right) < b.pos.dot(right) or (a.pos.dot(right) == b.pos.dot(right) and a.id < b.id))
	n = maxi(n, 1)
	for i in own.size():
		own[i].lead = mini(i * n / own.size(), n - 1)


## The group under the mouse, if it is yours to command.
func _own_at(p: Vector2):
	var u = _unit_at(p, me)
	return u if u != null and mine(u) else null


## Messengers on or off (a rule of the battle: in a two-player battle only the host sets it).
func set_messengers(on: bool) -> void:
	if remote or messengers == on:
		return
	messengers = on
	if net == null:   # (alone: kept for the next battle too)
		Rules.set_messengers_start(on)
	_add_event("Messengers are now %s." % ("ON: orders take time to arrive" if on else "OFF: orders arrive instantly"))


# ================================================================ two players (Game Design 14a)
# The host's battle is the only one worked out. It is packed into plain data (a group is sent
# as its number) and the friend's copy takes it over whole. What is yours alone (which groups
# you have selected, what your side can see) is kept.

const _LOCAL := ["id", "side", "type", "name", "stats", "selected", "spotted", "identified", "last_try"]
var _unit_keys: Array = []


func _keys() -> Array:
	if _unit_keys.is_empty():
		for p in (Unit as Script).get_script_property_list():
			if p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE and not _LOCAL.has(p["name"]):
				_unit_keys.append(p["name"])
	return _unit_keys


## Everything the friend's copy needs to draw the battle as it stands, for the side `viewer`.
func pack_state(viewer: int) -> Dictionary:
	var us := []
	for u in units:
		var a := []
		for k in _keys():
			a.append(_pack(u.get(k)))
		us.append(a)
	var ps := {}
	for k in pairs:
		ps[k] = _pack(pairs[k])
	var who := []   # (what a part split off in the battle is, for the friend's copy to make it)
	for u in units:
		who.append([u.side, u.type, u.name])
	return {"u": us, "x": who, "c": _pack(couriers), "p": ps, "t": time, "n": step_count, "pa": paused,
		"sp": speed, "w": winner, "m": messengers, "e": events_for[viewer], "cv": stand_in.duplicate(true)}


func apply_state(s: Dictionary) -> void:
	var keys := _keys()
	var us: Array = s["u"]
	var who: Array = s.get("x", [])
	while units.size() < mini(us.size(), who.size()):
		var w: Array = who[units.size()]
		var p := Unit.new()
		p.setup(units.size(), int(w[0]), String(w[1]), String(w[2]), UnitTypes.TYPES, 1.0)
		units.append(p)
	for i in mini(who.size(), units.size()):
		units[i].name = String(who[i][2])
	for i in mini(us.size(), units.size()):
		var u = units[i]
		var a: Array = us[i]
		for j in mini(a.size(), keys.size()):
			u.set(keys[j], _unpack(a[j]))
		u.spotted = u.seen[me]
		u.identified = u.known[me]
		if not u.is_active():
			u.selected = false
	couriers = _unpack(s["c"])
	pairs = _unpack(s["p"])
	time = s["t"]
	step_count = s["n"]
	paused = s["pa"]
	speed = s["sp"]
	winner = s["w"]
	messengers = s["m"]
	events_for[me] = s["e"]
	if s.get("cv") is Array and s["cv"].size() == 2:
		stand_in = s["cv"]
	# the men walk on the friend's copy too, to the places the host's groups give them
	if bodies == null:
		bodies = Bodies.new(self)
		bodies.step(0.0)   # (the men in their places at once, the battle still paused)
	var gone_t: float = clampf(time - _body_time, 0.0, 1.0)
	_spawn_volleys(gone_t)   # (the friend sees the arrows too, 7.5)
	_body_time = time
	var steps := ceili(gone_t / Rules.STEP - 1e-6)
	for i in steps:
		bodies.step(gone_t / steps)


func _pack(v):
	if v is Object:
		return {"@u": v.id}
	if v is Array:
		return v.map(_pack)
	if v is Dictionary:
		var d := {}
		for k in v:
			d[k] = _pack(v[k])
		return d
	return v


func _unpack(v):
	if v is Array:
		return v.map(_unpack)
	if v is Dictionary:
		if v.size() == 1 and v.has("@u"):
			return unit_by_id(int(v["@u"]))
		var d := {}
		for k in v:
			d[k] = _unpack(v[k])
		return d
	return v


## The friend's view is turned round (the camera at 180 degrees, Game Design 14a): -1 then, else 1.
## Whatever stands up off the land (banners, tags, blocks) is drawn turned back with it.
func _flip() -> float:
	return -1.0 if get_viewport().get_canvas_transform().x.x < 0.0 else 1.0


func _turn() -> float:
	return PI if _flip() < 0.0 else 0.0


# ================================================================ the order pop-up (Game Design 6)

const SNAP_PX := 30.0   # the move rectangle keeps to the group's straight line within this many pixels of it

var popup = null          # order_popup.gd, made by battle_main.gd
var order_mode := {}      # the order being placed: {"kind", "unit"}, or empty


## An order chosen in the pop-up.
func begin_order(kind: String, u) -> void:
	if u == null or not u.is_active() or not mine(u):
		return
	match kind:
		"halt":
			command({"kind": "halt", "unit": u.id})
		"cancel":
			command({"kind": "cancel", "unit": u.id})
		"move":
			order_mode = {"kind": "move", "unit": u}
		"fire_box":
			order_mode = {"kind": "fire_box", "unit": u, "from": null}
		"stop_fire":
			command({"kind": "stop_fire", "unit": u.id})
		"route":
			order_mode = {"kind": "route", "unit": u}
		"feign", "backstep", "wings":
			# the U bent already: this line straightens it (6.4); riders feigning flight pull up;
			# else the cursor becomes the group, to go at the speed set on the manoeuvre's slider
			if u.feign or u.bend > 0.0:
				command({"kind": "feign_end", "unit": u.id})
			else:
				var lim: Vector3 = Rules.manoeuvre_speeds(u.type, kind)
				var spd: float = popup.speed_for(u, kind) if popup != null else lim.z
				order_mode = {"kind": kind, "unit": u, "speed": clampf(spd, lim.x, lim.y)}
		"shield", "both":
			# each switches on, or off again (4.3, 4.4)
			command({"kind": kind, "unit": u.id, "on": not (u.shield if kind == "shield" else u.both)})


## A new width and depth from the pop-up's arrangement tab (4.1).
## The latest order of this kind still on its way to group u (with the general, riding with a
## messenger, or passing along the ranks), or null.
## Is an order about u's shield selection `id` on its way (ON, OFF, ×, or all of them)?
func sel_order_on_way(u, id: int) -> bool:
	var all: Array = []
	for o in u.msg_queue:
		all.append(o)
	for c in couriers:
		if c["unit"] == u and not c["back"]:
			all.append(c["order"])
	for p in u.pending:
		all.append(p[1])
	for o in all:
		if o["kind"] == "shell_all" or (o["kind"] in ["shell_on", "shell_del", "shell_mode"] and int(o.get("sel", -1)) == id):
			return true
	return false


func order_on_way(u, kind: String):
	var found = null
	for o in u.msg_queue:
		if o["kind"] == kind:
			found = o
	for c in couriers:
		if c["unit"] == u and not c["back"] and c["order"]["kind"] == kind:
			found = c["order"]
	for p in u.pending:
		if p[1]["kind"] == kind:
			found = p[1]
	return found


## HOLD, PUSH or neither ("") and PUSH's Force, 0 to 1 (7.3): by messenger, like every order.
func order_stance(u, stance: String, force := 1.0) -> void:
	if u != null and u.is_active() and mine(u) and stance in ["", "hold", "push"]:
		command({"kind": "stance", "unit": u.id, "stance": stance, "force": clampf(force, 0.0, 1.0)})


func order_arrangement(u, ranks: int) -> void:
	if u != null and u.is_active() and mine(u):
		command({"kind": "arrange", "unit": u.id, "ranks": ranks})


## Apply to Whole Group (0.6 step 3): a preset shape, by messenger.
func order_shape(u, f: String) -> void:
	if u != null and u.is_active() and mine(u) and Shapes.NAMES.has(f) and f != "free":
		command({"kind": "shape", "unit": u.id, "formation": f})


## Split from the pop-up (6.6): `men` riders form the new part.
func order_split(u, men: int) -> void:
	if u != null and u.is_active() and mine(u):
		command({"kind": "split", "unit": u.id, "men": men})


# ---------------------------------------------------------------- foot split by hand (6.6b)

## The colours of the parts as you choose them (neither side's green or red).
const SPLIT_COLOURS := [Color("f2c14e"), Color("4fb3ff"), Color("b07cff"), Color("ff8a3d"), Color("f4f1e8"), Color("ff6fb5"), Color("3de0e0"), Color("c9a36b")]
const SPLIT_HEIGHT := 0.5    # m: the boxes stand just over the men's pieces (infantry 0.38 m, men_view.gd; your words, 13 Dec 2026: "don't you think coloured boxes are too tall?" at 2.2 m)
const SPLIT_HEIGHT_WALL := 0.9   # (in shield wall the front boards stand 0.78 m)
const SPLIT_EDGE_PX := 24.0  # dragging this near the screen's edge moves the view that way
const SPLIT_TINTS := [0.0, 0.18, 0.09, 0.27, 0.045, 0.135, 0.225, 0.315]   # each part a shade of its side's colour
var split_bar = null         # split_bar.gd, made by battle_main.gd
var _split_view: Node2D = null


## Choosing the parts of foot group u, from the pop-up: `want` groups (0: as many as you like).
## The cursor drags on a still picture of the group as it stands now; the battle runs on.
func begin_split(u, want: int) -> void:
	if u == null or not u.is_active() or not mine(u) or FootSplit.why_not(u) != "":
		return
	if has_shields(u):
		command({"kind": "shell_all", "unit": u.id, "on": false})   # (opening Split puts its shield selections OFF, 7.4 Part 6)
	var s := FootSplit.snap(u)
	var g: Vector3i = s["g"]
	order_mode = {"kind": "split_pick", "unit": u, "want": want, "snap": s,
		"left": [FootSplit.trim([0, g.x, 0, g.y], g.x, g.z)], "parts": [], "hist": [],
		"cand": [], "q": -1, "drag": false, "cols": null, "from": Vector2i.ZERO, "why": "", "at": Vector2.ZERO}
	if _split_view == null:
		_split_view = Node2D.new()
		_split_view.name = "SplitBoxes"
		add_child(_split_view)
		_split_view.draw.connect(_draw_split)
	move_child(_split_view, get_child_count() - 1)   # (over the men)
	_split_view.visible = true
	_split_changed()


func splitting() -> bool:
	return not order_mode.is_empty() and order_mode["kind"] == "split_pick"


## The block still to be chosen from under cell c of the picture, or -1.
func _split_block_at(c: Vector2i) -> int:
	var g: Vector3i = order_mode["snap"]["g"]
	if c.x < 0 or c.y < 0 or c.x >= g.x or c.y >= g.y or c.y * g.x + c.x >= g.z:
		return -1   # (not on the group: dragging on any other group does nothing)
	var left: Array = order_mode["left"]
	for i in left.size():
		var b: Array = left[i]
		if c.x >= b[0] and c.x < b[1] and c.y >= b[2] and c.y < b[3]:
			return i
	return -1


func _split_input(event: InputEvent) -> bool:
	var m: Dictionary = order_mode
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var c := FootSplit.cell_at(m["snap"], _order_mouse())
				var q := _split_block_at(c)
				if q >= 0:
					m["drag"] = true
					m["from"] = c
					m["cols"] = null   # (the way it goes is locked once the cursor has gone one row or column)
					m["q"] = q
					_split_update()
			elif m["drag"]:
				_split_update()
				m["drag"] = false
				m["at"] = mb.position   # (Finalize selection shows beside where you let go)
			_split_changed()
			return true
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				cancel_split()   # (your checklist: "Right-clicking elsewhere, pressing Esc ... immediately clears")
			return true
		return false   # (the wheel zooms)
	if event is InputEventMouseMotion and m["drag"]:
		_split_update()
		_split_changed()
		return true
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).keycode
		if k == KEY_ESCAPE:
			cancel_split()
			return true
		if k == KEY_ENTER or k == KEY_KP_ENTER:
			finalize_split()
			return true
	return false


## The band under the drag: whole rows, or whole columns, of the block it began in, by the way
## the cursor has gone (across the front: columns; front to back: rows).
func _split_update() -> void:
	var m: Dictionary = order_mode
	if not m["drag"]:
		return
	var g: Vector3i = m["snap"]["g"]
	var c := FootSplit.cell_at(m["snap"], _order_mouse())
	var from: Vector2i = m["from"]
	# (your checklist: "Once a drag begins horizontally (columns) or vertically (rows), lock that slice to
	# that single axis until released or undone")
	if m["cols"] == null and (c - from) != Vector2i.ZERO:
		m["cols"] = absi(c.x - from.x) > absi(c.y - from.y)
	var cols: bool = m["cols"] == true
	var left: Array = m["left"]
	var b := FootSplit.band(left[m["q"]], cols, from.x if cols else from.y, c.x if cols else c.y)
	m["cand"] = FootSplit.trim(b, g.x, g.z)
	m["why"] = FootSplit.check(m["cand"], left, m["q"], m["parts"].size(), m["want"], g.x, g.z)


func _split_changed() -> void:
	if split_bar != null:
		split_bar.refresh()
	if _split_view != null:
		_split_view.queue_redraw()


## Each frame while choosing: dragging at the screen's edge moves the view (WASD too, as ever),
## and the band follows the cursor over the field as the view moves.
func _split_frame(delta: float) -> void:
	if not order_mode["unit"].is_active():
		cancel_split()
		return
	if not order_mode["drag"]:
		return
	var vp := get_viewport()
	var mp := vp.get_mouse_position()
	var vs := vp.get_visible_rect().size
	var dir := Vector2(-1.0 if mp.x < SPLIT_EDGE_PX else (1.0 if mp.x > vs.x - SPLIT_EDGE_PX else 0.0),
		-1.0 if mp.y < SPLIT_EDGE_PX else (1.0 if mp.y > vs.y - SPLIT_EDGE_PX else 0.0))
	var cam := vp.get_camera_2d()
	if dir != Vector2.ZERO and cam != null and cam.has_method("_clamp"):
		cam.position += dir.normalized() * float(cam.PAN_SPEED) * delta / cam.zoom.x * cam._turn()
		cam._clamp()
	_split_update()
	_split_changed()


## Finalize selection: the band becomes the next part, in its own colour.
func finalize_split() -> void:
	if not splitting():
		return
	var m: Dictionary = order_mode
	if m["cand"].is_empty() or m["drag"] or m["why"] != "":
		return
	var g: Vector3i = m["snap"]["g"]
	var left: Array = m["left"]
	m["hist"].append(left.duplicate(true))
	m["parts"].append(m["cand"])
	var rest := FootSplit.cut(left[m["q"]], m["cand"], g.x, g.z)
	left.remove_at(m["q"])
	for j in rest.size():
		left.insert(m["q"] + j, rest[j])
	m["cand"] = []
	m["q"] = -1
	# a number typed: once the parts and what is left make that many, the men left over are the
	# last group(s) and the groups separate; else they separate when nobody is left to choose
	if (m["want"] > 0 and m["parts"].size() + left.size() == m["want"]) or left.is_empty():
		_send_split()
	else:
		_split_changed()


## Re-select: the band not yet finalized is let go; with none, the last part finalized is undone.
func reselect_split() -> void:
	if not splitting():
		return
	var m: Dictionary = order_mode
	if not m["cand"].is_empty():
		m["cand"] = []
		m["why"] = ""
	elif not m["parts"].is_empty():
		m["parts"].pop_back()
		m["left"] = m["hist"].pop_back()
	_split_changed()


## No number typed: the parts chosen so far separate, and the men left over form the rest.
func separate_split() -> void:
	if splitting() and order_mode["parts"].size() > 0 and order_mode["want"] == 0:
		_send_split()


func cancel_split() -> void:
	if splitting():
		order_mode = {}
	if _split_view != null:
		_split_view.visible = false
	_split_changed()


## The order (through the general and his messengers, as every order): the parts by their rows
## and columns, not by where they stood, so they come out of the group wherever it is by then.
func _send_split() -> void:
	var m: Dictionary = order_mode
	var g: Vector3i = m["snap"]["g"]
	var all: Array = m["parts"].duplicate(true)
	all.append_array(m["left"].duplicate(true))
	var u = m["unit"]
	order_mode = {}
	cancel_split()
	command({"kind": "split", "unit": u.id, "parts": all, "grid": [g.x, g.y]})


## The boxes: the parts finalized filled in their colours, the band being chosen outlined (red if
## it can't be a part), the men still to choose from outlined faintly. Each a block standing on
## the ground as tall as a man, drawn through the tilted camera as the groups are.
func _draw_split() -> void:
	if not splitting():
		return
	var m: Dictionary = order_mode
	var v := _split_view
	var z := _zoom()
	var t := _tilt()
	var hgt: float = SPLIT_HEIGHT_WALL if m["unit"].shield else SPLIT_HEIGHT
	var up := Vector2(0.0, -hgt * (sqrt(maxf(1.0 - t * t, 0.0)) / t if t < 0.999 else 0.0) * _flip())
	var s: Dictionary = m["snap"]
	var g: Vector3i = s["g"]
	for b in m["left"]:
		_split_box(v, FootSplit.corners(s, b), up, Color(1, 1, 1, 0.6), 0.0, z)
	var parts: Array = m["parts"]
	for i in parts.size():
		var c := FootSplit.corners(s, parts[i])
		_split_box(v, c, up, SPLIT_COLOURS[i % SPLIT_COLOURS.size()], 0.38, z)
		_split_label(v, c, up, "%d · %d men" % [i + 1, FootSplit.men_in(parts[i], g.x, g.z)], Color.WHITE, z, t)
	if not m["cand"].is_empty():
		var ok: bool = m["why"] == ""
		var col: Color = SPLIT_COLOURS[parts.size() % SPLIT_COLOURS.size()] if ok else Color(0.92, 0.18, 0.12)
		var c := FootSplit.corners(s, m["cand"])
		_split_box(v, c, up, col, 0.14, z)
		var txt: String = "%d · %d men" % [parts.size() + 1, FootSplit.men_in(m["cand"], g.x, g.z)] if ok else String(m["why"])
		_split_label(v, c, up, txt, Color.WHITE if ok else Color(1.0, 0.75, 0.7), z, t)


func _split_box(v: Node2D, c: PackedVector2Array, up: Vector2, col: Color, fill: float, z: float) -> void:
	var w := 2.0 / z
	var line := Color(col, 0.95)
	var mid: Vector2 = (c[0] + c[2]) * 0.5
	var fl := _flip()
	if up.length() * z > 1.0:
		# the sides that face you, below the top
		for i in 4:
			var a: Vector2 = c[i]
			var b: Vector2 = c[(i + 1) % 4]
			if (((a + b) * 0.5 - mid).y * fl) <= 0.0:
				continue
			if fill > 0.0:
				v.draw_colored_polygon(PackedVector2Array([a, b, b + up, a + up]), Color(col.darkened(0.3), fill * 0.85))
			v.draw_line(a, b, line, w)
			v.draw_line(a, a + up, line, w)
			v.draw_line(b, b + up, line, w)
	var top := PackedVector2Array()
	for p in c:
		top.append(p + up)
	if fill > 0.0:
		v.draw_colored_polygon(top, Color(col, fill))
	top.append(top[0])
	v.draw_polyline(top, line, w)


func _split_label(v: Node2D, c: PackedVector2Array, up: Vector2, txt: String, col: Color, z: float, t: float) -> void:
	var at: Vector2 = (c[0] + c[1] + c[2] + c[3]) * 0.25 + up
	var font: Font = ThemeDB.fallback_font
	var sz := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16)
	# (kept on the screen, a band at its edge too)
	var ct := get_viewport().get_canvas_transform()
	var sp: Vector2 = ct * at
	var vs := get_viewport().get_visible_rect().size
	sp.x = clampf(sp.x, sz.x * 0.5 + 10.0, vs.x - sz.x * 0.5 - 10.0)
	at = ct.affine_inverse() * sp
	v.draw_set_transform(at, _turn(), Vector2(1.0 / z, 1.0 / (z * t)))
	v.draw_rect(Rect2(Vector2(-sz.x * 0.5 - 6.0, -sz.y * 0.5 - 2.0), sz + Vector2(12.0, 4.0)), Color(0, 0, 0, 0.55))
	v.draw_string(font, Vector2(-sz.x * 0.5, sz.y * 0.3), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, col)
	v.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## The split arrives (6.6b): each part becomes a group of its own, every man where he stands. The
## biggest part keeps the group's name and general; each other part is a new group with its own
## general and name, a shade of its side's colour. Nobody moves: they stand till you order them
## (a fight goes on: the men in it are still in it).
func _split_foot(u, o: Dictionary) -> void:
	var why := FootSplit.why_not(u)
	if why != "":
		_add_event_for(u.side, "%s can't split now: %s." % [u.name, why])
		return
	if bodies == null:
		bodies = Bodies.new(self)
	var at: PackedFloat32Array = bodies.men_now(u)
	var g := FootSplit.grid(u)
	var gw: Array = o["grid"]
	var blocks: Array = []
	var total := 0
	for b in o["parts"]:
		var r := FootSplit.trim(FootSplit.remap(Array(b), int(gw[0]), int(gw[1]), g.x, g.y), g.x, g.z)
		var mn := FootSplit.men_in(r, g.x, g.z)
		if r[1] <= r[0] or r[3] <= r[2] or (mn < FootSplit.MIN_MEN and not o.get("forced", false)):   # (a forced break, Part 3.4, makes its parts whatever their size)
			total = -1
			break
		blocks.append(r)
		total += mn
	if total != g.z or blocks.size() < 2 or at.size() != g.z * 3:
		_add_event_for(u.side, "%s have lost too many men since the order: the parts can't be made as chosen." % u.name)
		return
	var k0: Dictionary = Rules.KINDS[u.type]
	var whole0: Vector2 = Rules.size_of(u.type, g.z, u.shape())
	var specs: Array = []
	for b in blocks:
		var idx := FootSplit.men_of_block(b, g.x, g.z)
		var wf: int = b[1] - b[0]
		var sz: Vector2 = Rules.size_of(u.type, idx.size(), -wf)
		specs.append({"idx": idx, "wide": wf, "centre": u.pos + Vector2(-whole0.x * 0.5 + b[0] * float(k0["frontage"]) + sz.x * 0.5, -whole0.y * 0.5 + b[2] * float(k0["rank_depth"]) + sz.y * 0.5).rotated(u.angle + PI / 2.0)})
	_make_parts(u, at, specs, o.get("forced", false))


## The parts of a split or a break made groups (6.6b, Part 3.4): `specs` each {idx: the numbers of its men in u, wide: its
## files, centre}; the biggest stays u. Each man stays where he stands.
func _make_parts(u, at: PackedFloat32Array, specs: Array, forced: bool) -> void:
	var g := Vector3i(0, 0, at.size() / 3)
	_grid_new(u)   # (split, or broken apart: each part its own grid, none kept)
	u.face_lock = -1
	u.lock_fresh = true   # (your words: "each resulting group evaluates its own touching attackers independently")
	var keep := 0
	for i in specs.size():
		if (specs[i]["idx"] as PackedInt32Array).size() > (specs[keep]["idx"] as PackedInt32Array).size():
			keep = i
	var label: String = UnitTypes.TYPES[u.type]["label"]
	var num := 2
	var tints := {}
	for x in units:
		if x.side == u.side and x.type == u.type:
			num = maxi(num, int(x.name.get_slice(" ", x.name.get_slice_count(" ") - 1)) + 1)
			if x.is_active():
				tints[snappedf(x.tint, 0.001)] = true
	if u.name == label:
		u.name = "%s 1" % u.name
	var fighting: bool = u.state == "fighting"
	# marching: each part marches on to the same place, kept where it stands beside the others (your
	# checklist: "staying in place (or inheriting the parent's active move order if marching)")
	var march: bool = u.has_move and not fighting
	var to: Vector2 = u.move_target - u.pos
	var made: Array = []
	var parts: Array = []
	var own := PackedInt32Array()
	# each part's share of the whole group's strength, dead and wounded, from the whole group as it was
	# (found 13 Dec 2026: worked out from what the earlier parts had left, a third or fourth part was
	# shown on the map as having lost men it never lost)
	var whole_max: float = u.max_men
	var whole_dead: float = u.dead
	var whole_wounded: float = u.wounded
	var whole_crushed: float = u.crushed
	var own_at: Vector2 = u.pos
	var own_w := 1
	for i in specs.size():
		var idx: PackedInt32Array = specs[i]["idx"]
		var wf: int = specs[i]["wide"]
		var centre: Vector2 = specs[i]["centre"]
		if i == keep:
			own = idx
			own_at = centre
			own_w = wf
			continue
		var p := Unit.new()
		p.setup(units.size(), u.side, u.type, "%s %d" % [label, num], UnitTypes.TYPES, 1.0)
		num += 1
		var share := float(idx.size()) / float(g.z)
		p.lead = u.lead
		p.wide = wf
		p.ranks = ceili(float(idx.size()) / wf)
		p.pos = centre
		p.move_target = centre
		p.angle = u.angle
		p.max_men = whole_max * share
		p.men = float(idx.size())
		p.dead = whole_dead * share
		p.wounded = whole_wounded * share
		p.crushed = whole_crushed * share
		for f in ["stance", "force", "shield", "cover", "arrow_quiet", "halted", "fought_at", "bar", "clear_for", "fight_time",
				"ammo", "ammo_lock", "spotted", "identified", "gen_pos", "gen_back", "order_seq", "can_rally", "last_order", "speed_now", "pace", "free_time"]:
			p.set(f, u.get(f))
		p.before = u.before.duplicate()
		p.seen = u.seen.duplicate()
		p.known = u.known.duplicate()
		p.vuln = u.vuln.duplicate()
		for tn in SPLIT_TINTS:
			if not tints.has(snappedf(tn, 0.001)):
				p.tint = tn
				tints[snappedf(tn, 0.001)] = true
				break
		u.max_men -= p.max_men
		u.men -= p.men
		u.dead -= p.dead
		u.wounded -= p.wounded
		u.crushed -= p.crushed
		units.append(p)
		made.append(p)
		parts.append([p, idx])
	u.wide = own_w
	u.ranks = ceili(float(own.size()) / own_w)
	u.pos = own_at
	for x in [u] + made:
		# else they stand where they are till you order them (your words: "They will just stay in that
		# position until the user decides what to do.")
		x.has_move = march
		x.move_target = x.pos + to if march else x.pos
		x.fast = u.fast
		x.state = "fighting" if fighting else ("moving" if march else "idle")
		x.attack_target = null
		x.chasing = false
		x.fire_box = {}   # (your words: a split cancels the old fire box once it is carried out, 9.2)
		# each its own danger bar from now: its men now, none lost (your checklist: "resets its own Danger
		# Bar baseline (men_at_fight_start = slice_men, men_lost = 0) so past losses don't double-count")
		if x.fight_n0 > 0.0:
			x.fight_n0 = x.men
		x.bar = 0.0
		x.w = x.width()
		x.d = x.depth()
	bodies.split_men(u, at, own, parts)
	var names: Array = [u.name]
	for p in made:
		names.append(p.name)
	if not forced:   # (a forced break says so itself)
		_add_event_for(u.side, "%s split into %d groups where they stand: %s." % [u.name, made.size() + 1, ", ".join(names)])


# ---------------------------------------------------------------- the first attacker's facing lock (16 Dec 2026)
# Your words: "When an unengaged normal group is attacked by `Attacker A`, lock onto `Attacker A` and turn in place to
# face `Attacker A` immediately—keeping the group's exact existing shape, width, and depth"; "If `Attacker B` arrives
# from another direction, do not turn toward `Attacker B`"; "Applies to infantry, archers and cavalry only when they're
# in formation." The turn is the walk every change of facing is (_face_target): each man to his place, none crossing.

const LOCK_GRACE := 3.0   # seconds the locked enemy may have no man touching before the lock lets go (your "short grace buffer")


## In formation (your words: "Infantry, and archers are usually in formation except when fall back or fleeing. Cavalry
## start with being in formation, then run like a column"): not in a column, running, re-forming or in a manoeuvre.
func in_formation(u) -> bool:
	return u.is_active() and u.state != "routing" and not u.fleeing and not u.col and not u.trail_ride and u.reform_t >= 1.0 and not u.feign and not u.withdrawing and u.bend <= 0.0 and u.turn <= 0.0


## How many of foe's men touch u.
func _men_touching(u, foe) -> float:
	var n := 0.0
	for t in u.touches:
		if t["foe"] == foe:
			n += float(t["foe_men"])
	return n


## Of the enemies fighting u, the one to lock on (your words: "by most live men touching the group, then shortest
## center-to-center distance, then lowest group ID"), or null. `but`: one not to take.
func _first_attacker(u, but = null):
	var best = null
	var bm := -1.0
	var bd := INF
	for e in u.engaged:
		if e == but or not e.is_active() or e.state == "routing":
			continue
		var m := _men_touching(u, e)
		var d: float = u.pos.distance_to(e.pos)
		if best == null or m > bm or (m == bm and d < bd) or (m == bm and d == bd and e.id < best.id):
			best = e
			bm = m
			bd = d
	return best


## Each step, after the fights are found: a group in formation out of every fight locks on the first enemy to attack it
## and turns to face him; it keeps facing him while it fights him, whoever else comes; he gone, running, or touching it
## no more for LOCK_GRACE, the lock goes to another still at it (turning to him), or none (holding its facing).
func _update_locks() -> void:
	for u in units:
		if not in_formation(u) or u.engaged.is_empty():
			u.face_lock = -1
			u.lock_quiet = 0.0
			if u.engaged.is_empty() and u.is_active():
				u.lock_fresh = true   # (out of every fight: the next to attack it is the first)
			continue
		if u.face_lock >= 0:
			var a = unit_by_id(u.face_lock)
			var gone: bool = a == null or not a.is_active() or a.state == "routing" or not (a in u.engaged)
			if not gone and _men_touching(u, a) <= 0.0:
				u.lock_quiet += Rules.STEP
				gone = u.lock_quiet > LOCK_GRACE
			else:
				u.lock_quiet = 0.0
			if gone:
				# (your words: "If `Attacker B` is still touching when the lock releases, immediately lock onto
				# `Attacker B`; otherwise hold the current heading")
				u.face_lock = -1
				var b = _first_attacker(u, a)
				if b != null and _men_touching(u, b) > 0.0:
					_lock_on(u, b)
			continue
		if u.lock_fresh:
			# (attacked: his men touch it; one still riding in, none touching yet, is not the first)
			var a = _first_attacker(u)
			if a != null and _men_touching(u, a) > 0.0:
				u.lock_fresh = false
				_lock_on(u, a)


func _lock_on(u, a) -> void:
	u.face_lock = a.id
	u.lock_quiet = 0.0
	# not in shield wall (your words: "Never auto-turns on attack"), nor while an order of yours takes it elsewhere
	if u.shield or u.has_move or u.both or (u.attack_target != null and u.attack_target != a and u.attack_target.is_active()):
		return
	_turn_to_face(u, a)


## Turn u's men where they stand to face a (your words: "every man turns left on his existing `place[i]` coordinate
## without reshaping"; "a true turn in place where nobody moves (`0 m` walked)"): face_q, a quarter turn either way or
## about, toward the edge of the block a strikes. The block, its grid and every man's place stay as they were; a line
## of 40 by 10 struck on its left end fights with that end for its front, 10 men across, its 40 ranks running back
## from it. Its ties go with the men's facing (the crowd ties each man to the nearest on his right and behind him).
func _turn_to_face(u, a) -> void:
	if u.formation != "line" and u.formation != "column":
		return   # (a shape turning on its spots: a later step of 0.6, 6a; its men face as their places face)
	var k: int = _quarter_toward(u, a)
	if k == u.face_q:
		return   # (he strikes the edge its men face already)
	u.face_q = k
	_add_event_for(u.side, "%s turn to face %s." % [u.name, _who(a, u.side)])


## The quarter turns (against the group's own front: 0, 1 to its right, -1 to its left, 2 about) to the edge of u's block
## that a's block stands at.
func _quarter_toward(u, a) -> int:
	var lo: Vector2 = (u.pos - a.pos).rotated(-a.angle)
	lo.x = clampf(lo.x, -a.d * 0.5, a.d * 0.5)
	lo.y = clampf(lo.y, -a.w * 0.5, a.w * 0.5)
	var p: Vector2 = a.pos + lo.rotated(a.angle)
	var l: Vector2 = (p - u.pos).rotated(-u.angle)
	if l.length() < 0.01:
		l = (a.pos - u.pos).rotated(-u.angle)
	var fx: float = l.x / maxf(u.d * 0.5, 0.1)
	var fy: float = l.y / maxf(u.w * 0.5, 0.1)
	if absf(fx) >= absf(fy):
		return 0 if fx > 0.0 else 2
	return 1 if fy > 0.0 else -1


## The way u's men face in a fight: the group's own facing, turned by its men's quarter turns (face_q, the first-attacker
## lock). What counts as its front, sides and rear in a fight, its files and its rows, go by this.
func fight_angle(u) -> float:
	return u.angle + u.face_q * PI * 0.5


func fight_facing(u) -> Vector2:
	return Vector2.from_angle(fight_angle(u))


## Its width across the front its men face, and its depth back from it.
func fight_w(u) -> float:
	return u.d if absi(u.face_q) == 1 else u.w


func fight_d(u) -> float:
	return u.w if absi(u.face_q) == 1 else u.d


# ---------------------------------------------------------------- shield selections, drawn by hand (7.4, Part 4; so named 16 Dec 2026)
# Your words (13 Dec 2026): "Using the same frozen visual snapshot and 3D grid snapping as Split, drag along any outer
# edge"; widened 15 Dec 2026: "you can select any soldier in the group, even the ones in the middle"; "you can turn
# corners even within the middle of the group or anywhere in the group"; "Clicking Right-Click while still holding Left-Click pins the current leg at that corner and switches the drag
# axis 90°" (at any man now); on release, "Click directly on an enemy group" to face it, or "Outward"; "Click Confirm to dispatch the
# order via general and messengers."

var shell_bar = null         # shell_bar.gd, made by battle_main.gd
var _shell_view: Node2D = null


func begin_shell(u) -> void:
	if u == null or not u.is_active() or not mine(u) or Shell.why_not(u) != "" or Shell.free_colour(u) < 0:
		return
	# its colour, the lowest free, fixed as the drag starts (your words: "Lock in the slice's color the moment the player
	# starts dragging")
	order_mode = {"kind": "shell_pick", "unit": u, "snap": FootSplit.snap(u), "legs": [], "cur": {}, "drag": false,
		"phase": "draw", "target": -1, "mode": "out", "why": "", "at": Vector2.ZERO, "from": Vector2i.ZERO, "colour": Shell.free_colour(u)}
	if _shell_view == null:
		_shell_view = Node2D.new()
		_shell_view.name = "ShellBoxes"
		add_child(_shell_view)
		_shell_view.draw.connect(_draw_shell)
	move_child(_shell_view, get_child_count() - 1)
	_shell_view.visible = true
	_shell_changed()


func shelling() -> bool:
	return not order_mode.is_empty() and order_mode["kind"] == "shell_pick"


func cancel_shell() -> void:
	if shelling():
		order_mode = {}
	if _shell_view != null:
		_shell_view.visible = false
	_shell_changed()


func _shell_changed() -> void:
	if shell_bar != null:
		shell_bar.refresh()
	if _shell_view != null:
		_shell_view.queue_redraw()


## What is wrong with the selection as drawn, or "".
func _shell_why() -> String:
	var m: Dictionary = order_mode
	if m["legs"].is_empty():
		return "draw it along the group's rows and files"
	if not _core_with(m["unit"], Shell.to_edges(m["legs"], m["snap"]["g"])):
		return "no men would be left out of the selections"
	return Shell.why_not(m["unit"])


## The cell under the cursor, or (-1, -1) off the men.
func _shell_cell(g: Vector3i) -> Vector2i:
	var c := FootSplit.cell_at(order_mode["snap"], _order_mouse())
	if c.x >= 0 and c.y >= 0 and c.x < g.x and c.y < g.y and c.y * g.x + c.x < g.z:
		return c
	return Vector2i(-1, -1)


func _shell_input(event: InputEvent) -> bool:
	var m: Dictionary = order_mode
	var u = m["unit"]
	var g: Vector3i = m["snap"]["g"]
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var c := _shell_cell(g)
				if c.x >= 0 and not (m["phase"] == "face" and _unit_at(_order_mouse(), 1 - u.side) != null):
					# a new stroke, from any man of the group (drawn again from the start); its way, along his row or
					# his file, is the way the cursor first goes
					m["legs"] = []
					m["target"] = -1
					m["mode"] = "out"
					m["phase"] = "draw"
					m["drag"] = true
					m["from"] = c
					m["cur"] = {}
				elif m["phase"] == "face":
					var e = _unit_at(_order_mouse(), 1 - u.side)
					if e != null and e.state != "gone" and not e.fleeing:
						m["target"] = e.id   # (Focus Selected Enemy: the selection will face this group, falling back or not)
						m["mode"] = "focus"
				m["why"] = ""
			elif m["drag"]:
				_shell_drag()
				if m["cur"].is_empty():
					m["cur"] = Shell.leg_at("row", m["from"])   # (a click on one man: him alone)
				m["legs"].append(m["cur"])
				m["cur"] = {}
				m["drag"] = false
				m["at"] = mb.position
				m["phase"] = "face"
				m["why"] = _shell_why()
			_shell_changed()
			return true
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				if m["drag"]:
					# turn: this leg is pinned where it ends, the next runs the other way from that man, anywhere in
					# the group
					var cur: Dictionary = m["cur"]
					if cur.is_empty():
						cur = Shell.leg_at("row", m["from"])
					m["legs"].append(cur)
					m["from"] = Shell.end_cell(cur)
					m["cur"] = {}
					m["turn_to"] = "file" if String(cur["line"]) == "row" else "row"
					m["why"] = ""
					_shell_changed()
				else:
					cancel_shell()
			return true
		return false   # (the wheel zooms)
	if event is InputEventMouseMotion and m["drag"]:
		_shell_drag()
		_shell_changed()
		return true
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).keycode
		if k == KEY_ESCAPE:
			cancel_shell()
			return true
		if k == KEY_ENTER or k == KEY_KP_ENTER:
			confirm_shell()
			return true
	return false


## The leg being dragged follows the cursor along its row or file (a stroke takes the way the cursor first goes; after
## a turn, the other way).
func _shell_drag() -> void:
	var m: Dictionary = order_mode
	var g: Vector3i = m["snap"]["g"]
	var c := FootSplit.cell_at(m["snap"], _order_mouse())
	if m["cur"].is_empty():
		var d: Vector2i = c - m["from"]
		if d == Vector2i.ZERO:
			return
		var line: String = m.get("turn_to", "")
		if line == "":
			line = "row" if absi(d.x) >= absi(d.y) else "file"
		m["turn_to"] = ""
		m["cur"] = Shell.leg_at(line, m["from"])
	m["cur"]["b"] = Shell.end_at(m["cur"], c, g)


func shell_outward() -> void:
	if shelling():
		order_mode["target"] = -1
		order_mode["mode"] = "out"
		_shell_changed()


func redraw_shell() -> void:
	if shelling():
		order_mode["legs"] = []
		order_mode["cur"] = {}
		order_mode["phase"] = "draw"
		order_mode["target"] = -1
		order_mode["mode"] = "out"
		order_mode["why"] = ""
		_shell_changed()


## Lock to Closest Enemy (your words, 16 Dec 2026): the selection will turn to whichever enemy is nearest it, as that changes.
func shell_closest() -> void:
	if shelling():
		order_mode["target"] = -1
		order_mode["mode"] = "closest"
		_shell_changed()


## Focus Selected Enemy on a kept selection: the next enemy group you click is the one it faces (by messenger, as every
## order: your words, "Switching between `Focus Selected Enemy` and `Lock to Closest Enemy` works directly on an existing
## horizontal bar via general/messenger delivery without deleting (`×`) or re-dragging the slice").
func begin_sel_focus(u, sel: int) -> void:
	if u == null or not u.is_active() or not mine(u):
		return
	order_mode = {"kind": "sel_focus", "unit": u, "sel": sel}


func sel_focusing(u, sel: int) -> bool:
	return not order_mode.is_empty() and order_mode["kind"] == "sel_focus" and order_mode["unit"] == u and int(order_mode["sel"]) == sel


func _sel_focus_input(event: InputEvent) -> bool:
	var u = order_mode["unit"]
	if not u.is_active() or Shell.sel_of(u, int(order_mode["sel"])).is_empty():
		order_mode = {}
		return false
	if event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			order_mode = {}
			return true
		if mb.button_index == MOUSE_BUTTON_LEFT:
			var e = _unit_at(_order_mouse(), 1 - u.side)
			if e != null and e.state != "gone" and not e.fleeing:
				command({"kind": "shell_mode", "unit": u.id, "sel": int(order_mode["sel"]), "mode": "focus", "target": e.id})
				order_mode = {}
			return true
	if event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
		order_mode = {}
		return true
	return false


## Confirm: the order goes by the general and his messengers, as every order.
func confirm_shell() -> void:
	if not shelling():
		return
	var m: Dictionary = order_mode
	if m["drag"] or m["legs"].is_empty() or _shell_why() != "":
		return
	var u = m["unit"]
	var legs: Array = Shell.to_edges(m["legs"], m["snap"]["g"])
	var tg: int = m["target"]
	var c: int = m["colour"]
	var mode: String = m["mode"]
	cancel_shell()
	command({"kind": "shell", "unit": u.id, "legs": legs, "target": tg, "colour": c, "mode": mode})


func _shell_frame(_delta: float) -> void:
	if not order_mode["unit"].is_active():
		cancel_shell()
		return
	if _shell_view != null:
		_shell_view.queue_redraw()   # (the enemy it is to face moves on)


func _draw_shell() -> void:
	if not shelling():
		return
	var m: Dictionary = order_mode
	var v := _shell_view
	var z := _zoom()
	var t := _tilt()
	var u = m["unit"]
	var hgt: float = SPLIT_HEIGHT_WALL if u.shield else SPLIT_HEIGHT
	var up := Vector2(0.0, -hgt * (sqrt(maxf(1.0 - t * t, 0.0)) / t if t < 0.999 else 0.0) * _flip())
	var s: Dictionary = m["snap"]
	var g: Vector3i = s["g"]
	_split_box(v, FootSplit.corners(s, [0, g.x, 0, g.y]), up, Color(1, 1, 1, 0.6), 0.0, z)
	var legs: Array = m["legs"].duplicate()
	if not m["cur"].is_empty():
		legs.append(m["cur"])
	var bad: bool = m["why"] != ""
	var col: Color = Shell.COLOURS[int(m["colour"])]
	for l in legs:
		_split_box(v, FootSplit.corners(s, Shell.block(l)), up, Color(0.92, 0.18, 0.12) if bad else col, 0.45, z)
	var e = unit_by_id(m["target"]) if m["target"] >= 0 else null
	if e != null and e.is_active():
		var w := 2.0 / z
		v.draw_line(s["pos"], e.pos, Color(col, 0.9), w)
		var outline := PackedVector2Array()
		for c in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5), Vector2(-0.5, -0.5)]:
			outline.append(e.pos + Vector2(c.x * e.w, c.y * e.d).rotated(e.angle + PI / 2.0))
		v.draw_polyline(outline, Color(col, 0.9), w * 1.5)   # (the group it will face, outlined)
	if not legs.is_empty():
		var men: int = Shell.men(u, legs).size()
		var txt: String = String(m["why"]) if bad else "%d men selected" % men
		_split_label(v, FootSplit.corners(s, [0, g.x, 0, g.y]), up, txt, Color(1.0, 0.75, 0.7) if bad else Color.WHITE, z, t)


# ---------------------------------------------------------------- pinned highlights of shield selections (16 Dec 2026)
# Your words: "clicking a horizontal bar once pins the highlight on those soldiers while you continue playing; clicking that
# same bar a second time turns its highlight off"; "you can click multiple bars to highlight all of them simultaneously";
# "the pinned highlight uses the exact color shown when you originally dragged that selection"; OFF, "keep the highlight
# pinned on those soldiers (perhaps slightly dimmed or dashed)"; they stay while you command other groups. Yours alone.

var pinned := {}             # "group id:selection id" -> true
var _pin_view: Node2D = null


func _pin_key(u, id: int) -> String:
	return "%d:%d" % [u.id, id]


func is_pinned(u, id: int) -> bool:
	return pinned.has(_pin_key(u, id))


## A bar clicked: its men lit on the field, or put out.
func pin_toggle(u, id: int) -> void:
	var k := _pin_key(u, id)
	if pinned.has(k):
		pinned.erase(k)
	elif not Shell.sel_of(u, id).is_empty():
		pinned[k] = true
	if _pin_view != null:
		_pin_view.queue_redraw()


func _pin_frame() -> void:
	if pinned.is_empty():
		if _pin_view != null and _pin_view.visible:
			_pin_view.visible = false
		return
	if _pin_view == null:
		_pin_view = Node2D.new()
		_pin_view.name = "PinnedShields"
		add_child(_pin_view)
		_pin_view.draw.connect(_draw_pins)
	if _pin_view.get_index() != get_child_count() - 1:
		move_child(_pin_view, get_child_count() - 1)   # (over the men)
	_pin_view.visible = true
	_pin_view.queue_redraw()   # (the men move)


## A ring of the selection's colour round each man of it, where he stands; fainter while it is OFF.
func _draw_pins() -> void:
	if bodies == null:
		return
	var z := _zoom()
	var w := maxf(1.6 / z, 0.07)
	for k in pinned.keys():
		var parts: PackedStringArray = String(k).split(":")
		var u = unit_by_id(int(parts[0]))
		var s: Dictionary = Shell.sel_of(u, int(parts[1])) if u != null else {}
		if s.is_empty() or not u.is_active():
			pinned.erase(k)   # (deleted, or the group gone)
			continue
		var col: Color = Shell.COLOURS[int(s["colour"])]
		col.a = 0.95 if s["on"] else 0.5
		var at: PackedFloat32Array = bodies.crowd.bodies(u.id)   # (only read: the battle the same drawn or not)
		if at.size() / 3 != u.count():
			continue
		var r: float = float(Rules.KINDS[u.type]["frontage"]) * 0.42
		for i in Shell.men(u, Shell.legs_now(u, s["legs"])):
			_pin_view.draw_arc(Vector2(at[int(i) * 3], at[int(i) * 3 + 1]), r, 0.0, TAU, 10, col, w)


# ---------------------------------------------------------------- foot join (6.6c)

var join_bar = null          # join_bar.gd, made by battle_main.gd
var _join_view: Node2D = null


## Joining from the pop-up: the groups that can join u are lit on the field; click them.
func begin_join(u) -> void:
	if u == null or not mine(u) or FootJoin.why_not(self, u) != "":
		return
	if has_shields(u):
		command({"kind": "shell_all", "unit": u.id, "on": false})   # (opening Join puts its shield selections OFF, 7.4 Part 6)
	order_mode = {"kind": "join_pick", "unit": u, "chosen": [], "final": false, "at": Vector2.ZERO}
	if _join_view == null:
		_join_view = Node2D.new()
		_join_view.name = "JoinBoxes"
		add_child(_join_view)
		_join_view.draw.connect(_draw_join)
	move_child(_join_view, get_child_count() - 1)   # (over the men)
	_join_view.visible = true
	_join_changed()


func joining() -> bool:
	return not order_mode.is_empty() and order_mode["kind"] == "join_pick"


## A click on a lit box adds that group; on a chosen one, takes it (and any chained only through
## it) out again. A right click or Esc ends the picking.
func _join_input(event: InputEvent) -> bool:
	var m: Dictionary = order_mode
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var p := _order_mouse()
				var hit = null
				for x in m["chosen"] + FootJoin.choosable(self, m["unit"], m["chosen"]):
					if Geometry2D.is_point_in_polygon(p, FootJoin.corners(x)):
						hit = x
						break
				if hit != null:
					if m["chosen"].has(hit):
						m["chosen"].erase(hit)
						# (a group chosen only because it touched this one can't stay chosen on its own)
						while not FootJoin.still_chained(m["unit"], m["chosen"]):
							m["chosen"].pop_back()
					else:
						m["chosen"].append(hit)
					m["final"] = false
					m["at"] = mb.position
					_join_changed()
			return true
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				cancel_join()
			return true
		return false   # (the wheel zooms)
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			cancel_join()
			return true
	return false


## "Finalize selection": the groups chosen are fixed; then "Join groups" sends the order.
func finalize_join() -> void:
	if joining() and not order_mode["chosen"].is_empty():
		order_mode["final"] = true
		_join_changed()


## "Cancel selection": nothing chosen; the lit boxes stay to choose again.
func clear_join() -> void:
	if joining():
		order_mode["chosen"] = []
		order_mode["final"] = false
		_join_changed()


func cancel_join() -> void:
	if joining():
		order_mode = {}
	if _join_view != null:
		_join_view.visible = false
	_join_changed()


## "Join groups": through the general and his messengers, as every order.
func send_join() -> void:
	if not joining() or not order_mode["final"]:
		return
	var u = order_mode["unit"]
	var ids: Array = []
	for x in order_mode["chosen"]:
		ids.append(x.id)
	cancel_join()
	command({"kind": "join_foot", "unit": u.id, "with": ids})


func _join_changed() -> void:
	if join_bar != null:
		join_bar.refresh()
	if _join_view != null:
		_join_view.queue_redraw()


## The boxes: the group you opened Join on, the groups chosen (filled), and the groups that can be
## chosen now (outlined): standing on the ground over the men, as the split's boxes do.
func _draw_join() -> void:
	if not joining():
		return
	var m: Dictionary = order_mode
	var u = m["unit"]
	if not u.is_active():
		cancel_join()
		return
	var v := _join_view
	var z := _zoom()
	var t := _tilt()
	var lift := Vector2(0.0, -(sqrt(maxf(1.0 - t * t, 0.0)) / t if t < 0.999 else 0.0) * _flip())
	var total: float = u.men
	for x in m["chosen"]:
		total += x.men
	_split_box(v, FootJoin.corners(u), lift * (SPLIT_HEIGHT_WALL if u.shield else SPLIT_HEIGHT), SPLIT_COLOURS[0], 0.38, z)
	_split_label(v, FootJoin.corners(u), lift * SPLIT_HEIGHT, "%s · %d men" % [u.name, u.count()], Color.WHITE, z, t)
	for x in m["chosen"]:
		var c := FootJoin.corners(x)
		_split_box(v, c, lift * (SPLIT_HEIGHT_WALL if x.shield else SPLIT_HEIGHT), SPLIT_COLOURS[1], 0.38, z)
		_split_label(v, c, lift * SPLIT_HEIGHT, "%s · %d men" % [x.name, x.count()], Color.WHITE, z, t)
	if not m["final"]:
		for x in FootJoin.choosable(self, u, m["chosen"]):
			_split_box(v, FootJoin.corners(x), lift * (SPLIT_HEIGHT_WALL if x.shield else SPLIT_HEIGHT), Color(1, 1, 1, 0.85), 0.0, z)


## Why a join on its way to u can no longer be carried out ("" if it still can): a group gone,
## fighting, falling back or fleeing, or moved apart ("automatically cancel the pending join
## cleanly").
func _join_broken(u, o: Dictionary) -> String:
	var others: Array = []
	for id in o["with"]:
		var x = unit_by_id(int(id))
		if x == null or not x.is_active():
			return "a group to join is gone"
		others.append(x)
	for x in [u] + others:
		if x.state == "routing":
			return "%s are %s" % [x.name, "fleeing" if x.fleeing else "falling back"]
		if not x.touches.is_empty() or x.state == "fighting":
			return "%s are fighting" % x.name
	if not FootJoin.still_chained(u, others):
		return "the groups no longer touch"
	return ""


## Each step: a join on its way that can no longer be carried out is called off at once.
func _check_joins() -> void:
	for u in units:
		if not u.is_active():
			continue
		var o = order_on_way(u, "join_foot")
		if o == null or o.get("dropped", false):
			continue
		var why := _join_broken(u, o)
		if why != "":
			o["dropped"] = true
			_add_event_for(u.side, "The join to %s is called off: %s." % [u.name, why])


## The join arrives (6.6c): the groups become one, u: its name, general, settings and facing. The
## grid: as many files as their men stand across the facing, as many ranks as the men need, where
## their men's middle is; each man walks from where he stands to his place in it (the men nearest
## the front to the front ranks, left to right as they stand, so nobody crosses the block).
func _join_foot(u, o: Dictionary) -> void:
	if o.get("dropped", false):
		return
	var why := _join_broken(u, o)
	if why != "":
		_add_event_for(u.side, "The join to %s is called off: %s." % [u.name, why])
		return
	var others: Array = []
	for id in o["with"]:
		others.append(unit_by_id(int(id)))
	var all: Array = [u] + others
	for x in all:
		_grid_new(x)   # (one new grid)
	if bodies == null:
		bodies = Bodies.new(self)
	var f: Vector2 = u.facing()
	var s := Vector2(-f.y, f.x)
	# every man, where he stands
	var men: Array = []
	for x in all:
		var at: PackedFloat32Array = bodies.men_now(x)
		for i in at.size() / 3:
			men.append(Vector2(at[i * 3], at[i * 3 + 1]))
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in men:
		var l := Vector2((p - u.pos).dot(s), (p - u.pos).dot(f))
		lo = Vector2(minf(lo.x, l.x), minf(lo.y, l.y))
		hi = Vector2(maxf(hi.x, l.x), maxf(hi.y, l.y))
	var k: Dictionary = Rules.KINDS[u.type]
	var fr := float(k["frontage"])
	var total := 0.0
	var max_m := 0.0
	var dead := 0.0
	var wounded := 0.0
	var crushed := 0.0
	var n0 := 0.0
	var in_fight := false
	var ammo := 0.0
	var locked := false
	for x in all:
		total += x.men
		max_m += x.max_men
		dead += x.dead
		wounded += x.wounded
		crushed += x.crushed
		n0 += x.fight_n0 if x.fight_n0 > 0.0 else x.men
		in_fight = in_fight or x.fight_n0 > 0.0
		ammo += x.men * x.ammo
		locked = locked or x.ammo_lock
		u.spotted = u.spotted or x.spotted
		u.identified = u.identified or x.identified
	var n: int = men.size()
	var files: int = clampi(roundi((hi.x - lo.x) / fr) + 1, 1, n)
	u.men = total
	u.max_men = max_m
	u.dead = dead
	u.wounded = wounded
	u.crushed = crushed
	# the danger bar goes on from all their men at the start of their fights, the men lost still lost
	# ("Merged_Starting_Men = Sum of all joined groups' starting men")
	u.fight_n0 = n0 if in_fight else 0.0
	# the arrows: shared out by headcount ("Sum(GroupMen × GroupAmmo) ÷ TotalMergedMen")
	if float(u.stats["range"]) > 0.0:
		u.ammo = ammo / maxf(total, 1.0)
		u.ammo_lock = locked and u.ammo < Rules.AMMO_LOCK
	u.wide = files
	u.ranks = ceili(float(n) / files)
	u.pos += s * (lo.x + hi.x) * 0.5 + f * (lo.y + hi.y) * 0.5
	u.move_target = u.pos
	u.has_move = false
	u.attack_target = null
	u.chasing = false
	u.state = "idle"
	u.w = u.width()
	u.d = u.depth()
	# each man to a place: front to back in ranks of `files`, left to right in each rank
	var slots := Ride.line_men(u.type, n, u.shape(), u.pos, u.angle)
	men.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.dot(f) > b.dot(f))
	var order := PackedFloat32Array()
	order.resize(n * 3)
	var r := 0
	while r * files < n:
		var band: Array = men.slice(r * files, mini((r + 1) * files, n))
		var sl: Array = []
		for i in range(r * files, mini((r + 1) * files, n)):
			sl.append(i)
		band.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.dot(s) < b.dot(s))
		sl.sort_custom(func(i: int, j: int) -> bool: return Vector2(slots[i].x, slots[i].y).dot(s) < Vector2(slots[j].x, slots[j].y).dot(s))
		for j in band.size():
			var i: int = sl[j]
			order[i * 3] = band[j].x
			order[i * 3 + 1] = band[j].y
			order[i * 3 + 2] = u.angle
		r += 1
	for x in others:
		x.men = 0.0
		x.max_men = 0.0
		x.state = "gone"
		x.selected = false
		x.fire_box = {}
	bodies.join_men(u, order)
	var names: Array = []
	for x in others:
		names.append(x.name)
	_add_event_for(u.side, "%s join %s: one group of %d men, %d deep." % [", ".join(names), u.name, u.count(), u.ranks])


## Join from the pop-up (6.6): u rides to the other part and they become one.
func order_join(u, other) -> void:
	if u != null and other != null and u.is_active() and mine(u) and mine(other):
		command({"kind": "join", "unit": u.id, "with": other.id})


## How far behind its group a general rides (5): told to him directly.
func order_general(u, back: float) -> void:
	if u != null and u.is_active() and mine(u):
		command({"kind": "general", "unit": u.id, "back": back})


## The other parts of u's unit it could join (same side and kind, still in the fight).
func parts_to_join(u) -> Array:
	var out := []
	for o in units:
		if o != u and o.side == u.side and o.type == u.type and o.is_active():
			out.append(o)
	return out


## The order delay with the general this far back (5), for a usual order: the general tells the
## messenger (about 11 words, then until the words fade), the messenger rides, shouts it (about
## 7 words), and the ranks pass it on. Near enough to shout, he calls it himself (about 6 words).
static func order_delay_at(back: float) -> float:
	if back <= Rules.SHOUT_DIST:
		return 6.0 / WORDS_PER_SEC + Rules.ORDER_DELAY
	var tell := 11.0 / WORDS_PER_SEC + SAY_HOLD + SAY_FADE * 0.8
	return tell + (back - Rules.SHOUT_DIST) / Rules.MESSENGER_SPEED + 7.0 / WORDS_PER_SEC + Rules.ORDER_DELAY


## While an order is being placed: a left click sets it, a right click or Esc drops it.
## True if the event was used.
## The enemy group, of those you see, that the straight way of u to `dest` (facing `ang` there) runs into or through, or
## null (4.5, "The red cursor", decided 10 Dec 2026; your words: "A user must not be able to move his army beyond
## behind an enemy in a straight line, the cursor will turn red."). The way is the ground the group sweeps, from its
## block now to its block there; a place ending against him is allowed (that is how you attack on purpose), and so is
## a way out of an enemy it already touches, as long as it does not end in him.
## Your own groups count too (17 Dec 2026, your words: "the rectangle you use to place groups must become red when
## it's placed in an unrealistic location. For example, straight right behind a group. Your group can't just phase
## through them right? The width of that placement box must be free from obstructions except to the group which is
## currently selected"). A group it is already pressed into blocks only a way that takes it deeper into him, so a
## group fighting can always step back out ("you should be able to back off from an enemy using move. If they
## follow you, it's up to them").
func way_blocked_by(u, dest: Vector2, ang: float):
	var now: PackedVector2Array = Rules.poly_of(u.type, u.count(), u.shape(), u.pos, u.angle + PI / 2.0)
	var there: PackedVector2Array = Rules.poly_of(u.type, u.count(), u.shape(), dest, ang + PI / 2.0)
	var swept := now.duplicate()
	swept.append_array(there)
	var hull: PackedVector2Array = Geometry2D.convex_hull(swept)
	for e in units:
		if e == u or e.state == "gone" or not (e.spotted or e.side == me or e.side == u.side):
			continue
		if e.pos.distance_to(u.pos) > e.radius() + u.radius() + u.pos.distance_to(dest) + 5.0:
			continue
		var body: PackedVector2Array = Rules.poly_of(e.type, e.count(), e.shape(), e.pos, e.angle + PI / 2.0)
		var inner: Array = Geometry2D.offset_polygon(body, -0.5)   # (half a metre in: standing against him is not in him)
		if inner.is_empty():
			continue
		var core: PackedVector2Array = inner[0]
		if not Geometry2D.intersect_polygons(there, core).is_empty():
			return e   # (the place itself is in him)
		if not Geometry2D.intersect_polygons(now, core).is_empty():
			if _in_way(u, e, dest):
				return e   # (pressed into him already: only a way deeper into him is shut)
			continue   # (already in him, in a fight: its way out is free)
		if not Geometry2D.intersect_polygons(hull, core).is_empty():
			return e
	return null


func _order_mode_input(event: InputEvent) -> bool:
	var u = order_mode["unit"]
	if order_mode["kind"] == "split_pick":
		return _split_input(event)
	if order_mode["kind"] == "join_pick":
		return _join_input(event)
	if order_mode["kind"] == "shell_pick":
		return _shell_input(event)
	if order_mode["kind"] == "sel_focus":
		return _sel_focus_input(event)
	if not u.is_active():
		order_mode = {}
		return false
	if order_mode["kind"] == "route":
		return _route_input(u, event)
	if order_mode["kind"] == "fire_box":
		return _fire_box_input(u, event)
	if event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			var g := _move_ghost(u, order_mode["kind"] == "move")
			if order_mode["kind"] == "wings":
				if (g["pos"] - u.pos).dot(u.facing()) < 1.0:
					return true   # only in front: the ends go forward (6.4c)
				command({"kind": "wings", "unit": u.id, "pos": g["pos"], "speed": order_mode["speed"]})
				order_mode = {}
				return true
			if order_mode["kind"] in ["feign", "backstep"]:
				if (g["pos"] - u.pos).dot(u.facing()) > -1.0:
					return true   # only behind the group (6.4): the cursor shows it in red
				if order_mode["kind"] == "feign" and feign_cut_off_by(u, g["pos"], order_mode["speed"]) != null:
					return true   # no open ground there: the cursor shows it in red
				command({"kind": order_mode["kind"], "unit": u.id, "pos": g["pos"], "speed": order_mode["speed"]})
				order_mode = {}
				return true
			if way_blocked_by(u, g["pos"], u.angle) != null:
				return true   # (the straight way there runs into an enemy: the rectangle is red, the click does nothing, 4.5)
			command({"kind": "move", "unit": u.id, "pos": g["pos"], "angle": u.angle, "fast": mb.ctrl_pressed})
			order_mode = {}
			return true
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			order_mode = {}
			return true
	if event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
		order_mode = {}
		return true
	return false


## Fire on an area (9.2): press on the ground and drag a box; let go to send the order. The box
## keeps to the rules as it is drawn (fit_box): it stops growing at its biggest, and is pulled in
## within 300 m of their front row.
func _fire_box_input(u, event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				order_mode["from"] = _order_mouse()
			elif order_mode["from"] != null:
				var box := fit_box(u, order_mode["from"], _order_mouse())
				order_mode["from"] = null
				if box.is_empty() or u.ammo_lock:
					return true
				command({"kind": "fire_box", "unit": u.id, "pos": box["pos"], "angle": box["angle"], "w": box["w"], "d": box["d"]})
				order_mode = {}
			return true
		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			order_mode = {}
			return true
	if event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
		order_mode = {}
		return true
	return false



## Drawing a route (6.5): press within ROUTE_START of the riders, drag the path, let go.
func _route_input(u, event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			var m := _order_mouse()
			if mb.pressed:
				if _dist_to_block(m, u) <= Ride.ROUTE_START:
					order_mode["path"] = [m]
				return true
			if order_mode.has("path"):
				var path: Array = order_mode["path"]
				if m.distance_to(path.back()) > 0.5:
					path.append(m)
				if Ride.path_len(path) >= 10.0:
					command({"kind": "route", "unit": u.id, "path": path})
				order_mode = {}
			return true
		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			order_mode = {}
			return true
	if event is InputEventMouseMotion and order_mode.has("path"):
		var m := _order_mouse()
		var path: Array = order_mode["path"]
		if m.distance_to(path.back()) * _zoom() >= 8.0:
			path.append(m)
		return true
	if event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
		order_mode = {}
		return true
	return false


## The route being drawn: where it may start (within 50 m of the riders), the path so far
## with an arrow at its end, and how long it is and takes.
func _draw_route_ghost(u, z: float) -> void:
	var gold := Color(0.95, 0.82, 0.45, 0.9)
	var m := _order_mouse()
	var zone: Array = Geometry2D.offset_polygon(u.poly(), Ride.ROUTE_START, Geometry2D.JOIN_ROUND)
	if not zone.is_empty():
		var ring: PackedVector2Array = zone[0]
		ring.append(ring[0])
		draw_polyline(ring, Color(gold, 0.55), 1.5 / z)
	if not order_mode.has("path"):
		var ok: bool = _dist_to_block(m, u) <= Ride.ROUTE_START
		if ok:
			_draw_slip("Press here and draw the route, then let go", "Start within 50 m of the riders (the ring)  ·  right-click cancels", z)
		else:
			_draw_slip("Start the route within 50 m of the riders", "Inside the ring round them  ·  right-click cancels", z, true)
		return
	var path: Array = order_mode["path"].duplicate()
	if m.distance_to(path.back()) > 0.5:
		path.append(m)
	var pts := PackedVector2Array(path)
	if pts.size() >= 2:
		draw_polyline(pts, Color(0.23, 0.15, 0.07, 0.9), 5.0 / z)
		draw_polyline(pts, gold, 2.5 / z)
		var tip: Vector2 = pts[pts.size() - 1]
		var back: Vector2 = (pts[pts.size() - 2] - tip).normalized() * 14.0 / z
		draw_colored_polygon(PackedVector2Array([tip, tip + back.rotated(0.45), tip + back.rotated(-0.45)]), gold)
	var l: float = Ride.path_len(path) + _dist_to_block(path[0], u)
	var trot: float = Rules.pace_speed(u.type, "quick")
	_draw_slip("Route %s   about %s at the trot, charging the last %d m" % [Rules.metres_text(l), Rules.time_text(l / trot), int(Rules.KINDS[u.type]["charge_from"])], "Let go to give the order  ·  right-click cancels", z)


var dbg_mouse := Vector2.INF   # (picture tests: where the cursor is, in the world)
func _order_mouse() -> Vector2:
	return get_global_mouse_position() if dbg_mouse == Vector2.INF else dbg_mouse


## Where the move rectangle is: on the group's own straight line, forward or back, when the
## mouse is near it or Shift is held (6.3); anywhere once the mouse is moved off the line.
## With `sides` (the Move order), its line square across it too, left and right, the nearer of the two (your words,
## 17 Dec 2026: "just like how movement locks on for front and back. Should also lock on for left and right.").
## "axis": the way of the line it keeps to.
func _move_ghost(u, sides := false) -> Dictionary:
	var m := _order_mouse()
	var f: Vector2 = u.facing()
	var axis: Vector2 = f
	var on_line: Vector2 = u.pos + f * (m - u.pos).dot(f)
	if sides:
		var s := Vector2(-f.y, f.x)
		var on_side: Vector2 = u.pos + s * (m - u.pos).dot(s)
		if m.distance_to(on_side) < m.distance_to(on_line):
			on_line = on_side
			axis = s
	var off: float = (m - on_line).length() * _zoom()
	var snapped := Input.is_key_pressed(KEY_SHIFT) or off < SNAP_PX
	var g := {"pos": on_line if snapped else m, "snapped": snapped, "axis": axis}
	if sides and not (snapped and axis != f):
		_align_ghost(u, g)
	return g


## The Move rectangle's front locks level with the front of another of your groups facing the same way: where it
## stands, or where it has been sent (its placement box), within SNAP_PX of it. g gets "mate", the point on that
## front to draw the line to. Your words, 17 Dec 2026: "I would also prefer if the selection box could lock on with a
## line connecting to the other group's placement box so that accurate positioning in straight lines would be easier
## and possible."
func _align_ghost(u, g: Dictionary) -> void:
	var f: Vector2 = u.facing()
	var p: Vector2 = g["pos"]
	var front: float = (p - u.pos).dot(f) + u.depth() * 0.5
	var best := SNAP_PX / _zoom()
	var shift := 0.0
	var mate := Vector2.INF
	for o in units:
		if o == u or o.side != u.side or not o.is_active() or o.state == "routing" or o.fleeing:
			continue
		if absf(angle_difference(o.angle, u.angle)) > deg_to_rad(10.0):
			continue
		var at: Vector2 = o.pos
		var w = order_on_way(o, "move")
		if w != null:
			at = w["pos"]
		elif o.has_move:
			at = o.move_target
		var o_front: Vector2 = at + o.facing() * o.depth() * 0.5
		var d: float = (o_front - u.pos).dot(f) - front
		if absf(d) < best:
			best = absf(d)
			shift = d
			mate = o_front
	if mate != Vector2.INF:
		g["pos"] = p + f * shift
		g["mate"] = mate


## The rectangle under the cursor: exactly the group's size and shape, facing as it faces now,
## with how far it is and about how long it will take.
func _draw_order_mode(z: float) -> void:
	var u = order_mode["unit"]
	if order_mode["kind"] in ["split_pick", "join_pick", "shell_pick", "sel_focus"]:
		return   # (drawn over the men: _draw_split, _draw_join, _draw_shell; picking an enemy to face: nothing to draw)
	if not u.is_active():
		return
	if order_mode["kind"] == "route":
		_draw_route_ghost(u, z)
		return
	if order_mode["kind"] == "fire_box":
		_draw_fire_box_ghost(u, z)
		return
	var g := _move_ghost(u, order_mode["kind"] == "move")
	if order_mode["kind"] in ["feign", "backstep", "wings"]:
		_draw_feign_ghost(u, g, z)
		return
	var p: Vector2 = g["pos"]
	var f: Vector2 = u.facing()
	var along: float = (p - u.pos).dot(f)
	var gold := Color(0.95, 0.82, 0.45, 0.9)
	var foe = way_blocked_by(u, p, u.angle)
	var red := Color(0.92, 0.18, 0.12)
	if g["snapped"]:
		# the straight line it keeps to, forward and back, or left and right
		var ax: Vector2 = g["axis"]
		var reach: float = absf((p - u.pos).dot(ax)) + 400.0 / z
		draw_dashed_line(u.pos - ax * reach, u.pos + ax * reach, Color(gold, 0.5), 1.5 / z, 8.0 / z)
	draw_dashed_line(u.pos, p, Color(red, 0.9) if foe != null else Color(1, 1, 1, 0.8), 2.0 / z, 6.0 / z)
	if g.has("mate"):
		# locked level with another group's front: the line between the two fronts
		draw_dashed_line(p + f * u.depth() * 0.5, g["mate"], Color(gold, 0.85), 2.0 / z, 8.0 / z)
	var poly: PackedVector2Array = Rules.poly_of(u.type, u.count(), u.shape(), p, u.angle + PI / 2.0)
	draw_colored_polygon(poly, Color(red, 0.35) if foe != null else Color(1.0, 0.95, 0.8, 0.32))
	var ring := poly.duplicate()
	ring.append(poly[0])
	draw_polyline(ring, Color(0.23, 0.15, 0.07, 0.9), 3.5 / z)
	draw_polyline(ring, red if foe != null else Color(1.0, 0.97, 0.88, 0.95), 1.8 / z)
	# its front edge, brighter: the way it faces
	var w: float = u.width() * 0.5
	var side := Vector2.from_angle(u.angle + PI / 2.0)
	var front: Vector2 = p + f * u.depth() * 0.5
	draw_line(front - side * w, front + side * w, red if foe != null else gold, 3.5 / z)
	# how far, which way, and about how long
	var d: float = u.pos.distance_to(p)
	var fast := Input.is_key_pressed(KEY_CTRL)
	var spd: float
	var how := ""
	if along < -0.5 and absf(along) > d * 0.7:
		spd = Rules.back_speed(u.type, "quick" if fast else "walk")
		how = "back, facing the enemy" + (", hurrying" if fast else "")
	else:
		spd = Rules.pace_speed(u.type, "quick" if fast else "walk") * (1.0 if u.is_cav() else Rules.dir_share(cos(angle_difference(u.angle, (p - u.pos).angle()))))
		how = ("forward" if along > 0.5 else "") + (", hurrying" if fast else "")
	var text := "%d m %s   about %s" % [roundi(d), how, Rules.time_text(d / maxf(spd, 0.01))]
	# a slip of parchment by the cursor: how far and how long, and the keys
	var hint := "Click to set  ·  Shift keeps the line  ·  Ctrl hurries  ·  right-click cancels"
	if foe != null:
		_draw_slip("The straight way runs into %s" % _who(foe, me), ("Stop against him to attack, or send a route round him" if foe.side != u.side else "Stop behind them, or go round them") + "  ·  right-click cancels", z, true)
		return
	var fs := 16
	var hs := 13
	var tw: float = maxf(Parchment.BOLD_FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x, Parchment.BODY_FONT.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, hs).x)
	var slip := Rect2(Vector2(20, 16), Vector2(tw + 20, 46))
	draw_set_transform(_order_mouse(), _turn(), Vector2(1.0 / z, 1.0 / (z * _tilt())))
	draw_rect(Rect2(slip.position + Vector2(3, 3), slip.size), Color(0, 0, 0, 0.25))
	draw_texture_rect(Parchment.texture(), slip, true)
	draw_rect(slip, Color("4a2b0f"), false, 1.5)
	draw_string(Parchment.BOLD_FONT, slip.position + Vector2(10, 20), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color("3b2611"))
	draw_string(Parchment.BODY_FONT, slip.position + Vector2(10, 38), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, hs, Color(0.23, 0.15, 0.07, 0.75))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)



## A slip of parchment by the cursor: the first line in bold, the keys under it.
func _draw_slip(text: String, hint: String, z: float, warn := false) -> void:
	var fs := 16
	var hs := 13
	var tw: float = maxf(Parchment.BOLD_FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x, Parchment.BODY_FONT.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, hs).x)
	var slip := Rect2(Vector2(20, 16), Vector2(tw + 20, 46))
	draw_set_transform(_order_mouse(), _turn(), Vector2(1.0 / z, 1.0 / (z * _tilt())))
	draw_rect(Rect2(slip.position + Vector2(3, 3), slip.size), Color(0, 0, 0, 0.25))
	draw_texture_rect(Parchment.texture(), slip, true)
	draw_rect(slip, Color("4a2b0f"), false, 1.5)
	draw_string(Parchment.BOLD_FONT, slip.position + Vector2(10, 20), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color("8a1c12") if warn else Color("3b2611"))
	draw_string(Parchment.BODY_FONT, slip.position + Vector2(10, 38), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, hs, Color(0.23, 0.15, 0.07, 0.75))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Drawing a fire box (9.2): their reach from the front row (300 m), the box as it will be, its
## size and how thick the arrows will fall in it.
func _draw_fire_box_ghost(u, z: float) -> void:
	var gold := Color(0.95, 0.82, 0.45, 0.9)
	var front: Vector2 = u.pos + u.facing() * u.depth() * 0.5
	draw_arc(front, Rules.ARROW_NEAR, 0.0, TAU, 96, Color(gold, 0.6), 2.0 / z)
	draw_arc(front, Rules.ARROW_FAR, 0.0, TAU, 128, Color(gold, 0.45), 2.0 / z)
	if order_mode["from"] == null:
		var hint := "Most %d m² (12 m² an archer), %d m across  ·  right-click cancels" % [roundi(u.men * Rules.BOX_AREA), roundi(u.width() + Rules.BOX_WIDER)]
		if u.ammo_lock:
			hint = "Out of arrows: %s till they can shoot  ·  " % Rules.mm_ss(ammo_wait(u)) + hint
		_draw_slip("Drag a box on the ground to rain arrows on", hint, z, u.ammo_lock)
		return
	var box := fit_box(u, order_mode["from"], _order_mouse())
	if box.is_empty():
		_draw_slip("Out of reach", "None of the box may be more than 300 m from their front row  ·  right-click cancels", z, true)
		return
	_draw_box(box, z, true)
	var area: float = float(box["w"]) * float(box["d"])
	var dense := minf(1.0, u.men * Rules.BOX_DENSE / area)
	_draw_slip("Rain arrows here: %d × %d m" % [roundi(box["w"]), roundi(box["d"])],
		"Arrows at %d%% strength%s  ·  friend or foe, whoever stands in it is hit  ·  let go to order" % [roundi(100.0 * dense), "" if dense >= 1.0 else " (a smaller box is deadlier)"], z, u.ammo_lock)


## A fire box on the ground: shaded, with a dashed edge (bright while being drawn).
func _draw_box(box: Dictionary, z: float, drawing := false) -> void:
	var poly := box_corners(box)
	draw_colored_polygon(poly, Color(0.85, 0.25, 0.12, 0.22 if drawing else 0.13))
	for i in 4:
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % 4]
		if drawing:
			draw_line(a, b, Color(0.23, 0.15, 0.07, 0.9), 3.5 / z)
		draw_dashed_line(a, b, Color(1.0, 0.85, 0.7, 0.95) if drawing else Color(0.75, 0.2, 0.1, 0.8), 1.8 / z, 6.0 / z)


## A U manoeuvre or a feigned retreat being placed (6.4, 6.4a, 6.4c): where the group will
## stand when it is done. Backstep U: the centre back at the cursor, the ends holding their
## ground. Wings forward: the centre where it is, the ends forward to the cursor. Riders feigning
## flight: the riders back at the cursor, no U. Red where the click would be refused.
func _draw_feign_ghost(u, g: Dictionary, z: float) -> void:
	var p: Vector2 = g["pos"]
	var f: Vector2 = u.facing()
	var side := Vector2.from_angle(u.angle + PI / 2.0)
	var kind: String = order_mode["kind"]
	var wings: bool = kind == "wings"
	var back: float = -(p - u.pos).dot(f)
	var ok := back > 1.0 if not wings else back < -1.0
	var cut = null   # (a feigned retreat needs open ground: no enemy able to get into the way first)
	if ok and kind == "feign":
		cut = feign_cut_off_by(u, p, order_mode["speed"])
		ok = cut == null
	var line := Color(0.95, 0.82, 0.45, 0.9) if ok else Color(0.85, 0.2, 0.15, 0.9)
	if g["snapped"]:
		var reach: float = absf(back) + 400.0 / z
		draw_dashed_line(u.pos - f * reach, u.pos + f * reach, Color(line, 0.5), 1.5 / z, 8.0 / z)
	draw_dashed_line(u.pos, p, Color(1, 1, 1, 0.8) if ok else Color(1, 0.6, 0.5, 0.8), 2.0 / z, 6.0 / z)
	var rk: int = u.ranks
	var sz: Vector2 = Rules.size_of(u.type, u.count(), u.shape())
	var half: float = sz.x * 0.5
	var dep: float = sz.y
	# the backstep U: the centre goes back, the ends hold; wings forward: the centre holds, the
	# ends go forward (the U drawn where the centre will be); riders feigning flight make no U
	var bend: float = maxf(back, 0.0) * Rules.FEIGN_ENDS if kind == "backstep" else (maxf(-back, 0.0) if wings else 0.0)
	if wings:
		p = u.pos
	var front := PackedVector2Array()
	var rear := PackedVector2Array()
	for i in 33:
		var y: float = lerpf(-half, half, i / 32.0)
		var a: float = Rules.arm_ahead(y, half, bend, Vector2.ZERO)
		front.append(p + side * y + f * (dep * 0.5 + a))
		rear.append(p + side * y + f * (-dep * 0.5 + a))
	var poly := front.duplicate()
	for i in range(rear.size() - 1, -1, -1):
		poly.append(rear[i])
	draw_colored_polygon(poly, Color(1.0, 0.95, 0.8, 0.32) if ok else Color(1.0, 0.5, 0.4, 0.3))
	var ring := poly.duplicate()
	ring.append(poly[0])
	draw_polyline(ring, Color(0.23, 0.15, 0.07, 0.9), 3.5 / z)
	draw_polyline(ring, Color(1.0, 0.97, 0.88, 0.95), 1.8 / z)
	draw_polyline(front, line, 3.5 / z)   # the front, brighter: the way it faces, unturned
	var spd: float = order_mode["speed"]
	var feint: bool = kind == "feign"
	if ok:
		var text := ""
		if feint:
			# riders feigning flight wheel about, gallop back, and wheel to face him again
			text = "Wheel about and gallop %d m back, %.1f m/s, then wheel to face   about %s" % [roundi(back), spd, Rules.time_text(back / maxf(spd, 0.01) + 2.0 * Rules.TURN_TIME)]
		elif wings:
			text = "The ends %d m forward, file by file, %.2f m/s; the centre holds   about %s" % [roundi(-back), spd, Rules.time_text(-back / maxf(spd, 0.01))]
		else:
			text = "Centre %d m back, the ends hold their ground   backwards facing the enemy, %.2f m/s   about %s" % [roundi(back), spd, Rules.time_text(back / maxf(spd, 0.01))]
		# can its ends get round the enemy it is fighting, at this width (6.4b)?
		var hint := "Click to set  ·  Shift keeps the line  ·  right-click cancels"
		for e in u.engaged if not feint else []:
			if e.is_active():
				var reach: float = Rules.u_reach(u.type, sz.x, sz.y, e.width(), e.depth())
				var need: float = Rules.u_width_to_close(u.type, e.width(), e.depth())
				if reach >= 1.0:
					hint = "%d deep, %d m wide: the ends can close behind %s  ·  right-click cancels" % [rk, roundi(sz.x), e.name]
				elif reach >= 0.0:
					hint = "%d deep, %d m wide: the ends get %d%% of the way behind %s (about %d m closes it)  ·  right-click cancels" % [rk, roundi(sz.x), roundi(reach * 100.0), e.name, roundi(need)]
				else:
					hint = "%d deep, %d m wide: the ends reach only part of %s's flanks (about %d m closes it)  ·  right-click cancels" % [rk, roundi(sz.x), e.name, roundi(need)]
				break
		_draw_slip(text, hint, z)
	elif cut != null:
		_draw_slip("No open ground: %s could get into their way first" % cut.name, "Move the cursor where the way back is clear  ·  right-click cancels", z, true)
	elif wings:
		_draw_slip("Only in front of the group: the ends go forward", "Move the cursor in front of them  ·  right-click cancels", z, true)
	else:
		_draw_slip("Only behind the group: they go back", "Move the cursor behind them  ·  right-click cancels", z, true)

## Where a group (and its general) is on the screen.
func _screen_rect(u) -> Rect2:
	var ct := get_viewport().get_canvas_transform()
	var r := Rect2(ct * u.gen_pos, Vector2.ZERO)
	for q in u.poly():
		r = r.expand(ct * q)
	return r


## A messenger on the map (your words: "the messenger is also on a horse, so he must not look as
## lackluster... Make a unique icon for him. There must even be an icon for him when zoomed out
## in the boxes and cylinders view"): a token in his side's colour, round like the riders' drums
## but pointed toward where he rides, with a rolled message on it; standing up from the ground
## in the tilted camera as the drums do. The same size on the screen at any zoom.
func _draw_messenger(c: Dictionary, z: float, staff := false) -> void:
	var px := 1.0 / z
	var r := 5.0 * px   # well under a group's box or drum (your words: "way smaller")
	var face: float = c.get("face", 0.0)
	var col: Color = SIDE_STRONG[int(c["side"])]
	var ink := Color(INK, 1.0)
	var gold := Color("d9b25a")
	# the outline: a circle drawn out to a point ahead, the way he rides
	var shape := PackedVector2Array()
	shape.append(Vector2(r * 1.8, 0.0))
	for j in 21:
		var t := acos(1.0 / 1.8) + (TAU - 2.0 * acos(1.0 / 1.8)) * j / 20.0   # from where the point meets the round: no dent
		shape.append(Vector2(cos(t), sin(t)) * r)
	var w := PackedVector2Array()
	for q in shape:
		w.append(c["pos"] + q.rotated(face))
	var tilt := _tilt()
	var up := Vector2.ZERO
	if tilt < 0.999:
		up = Vector2(0.0, r * 0.95 / tilt * _flip())
	# on the map he rides straight through the groups in his way (your words: "make the icon
	# disappear when it goes through a rank, and reappear on the other side, get to the group it
	# wants to, then come back the same way"): while his token would lie on a group's box or
	# drum it is not drawn at all
	var shift := Vector2.ZERO
	if not staff and not map_shapes.is_empty():
		var hull := PackedVector2Array(w)
		for q in w:
			hull.append(q - up)
		hull = Geometry2D.convex_hull(hull)
		var hb := Rect2(hull[0], Vector2.ZERO)
		for q in hull:
			hb = hb.expand(q)
		if not _clear_at(hull, hb, Vector2.ZERO, px):
			return
	# its shadow at his foot, its body standing up from the ground, its top
	var sh := PackedVector2Array()
	for q in w:
		sh.append(q + Vector2(2.0, 1.5) * px * _flip())
	_fill_convex(sh, Color(0, 0, 0, 0.35))
	var top := PackedVector2Array()
	for q in w:
		top.append(q - up)
	if up != Vector2.ZERO:
		_draw_swept(w, up, Color(col.darkened(0.3), 1.0), ink, px)
	# a gold band round the top, the side colour within it
	_fill_convex(top, gold)
	var centre: Vector2 = c["pos"] + shift - up
	var inner := PackedVector2Array()
	for q in top:
		inner.append(centre + (q - centre) * 0.76)
	_fill_convex(inner, col)
	# a dark edge round the whole solid, so its body reads on any ground or any group behind
	var all := PackedVector2Array(w)
	all.append_array(top)
	var sil := Geometry2D.convex_hull(all)
	draw_polyline(sil, ink, 1.3 * px, true)
	var rim := top.duplicate()
	rim.append(top[0])
	draw_polyline(rim, ink, 1.0 * px, true)
	# the message he carries: a pale rolled letter lying along his way, sealed in red
	var ahead := Vector2.from_angle(face)
	var mid: Vector2 = centre + ahead * r * 0.15
	var across := ahead.orthogonal()
	var sl := r * 0.72
	var sw := r * 0.32
	var scroll := PackedVector2Array([mid - ahead * sl - across * sw, mid + ahead * sl - across * sw,
		mid + ahead * sl + across * sw, mid - ahead * sl + across * sw])
	_fill_convex(scroll, Color(0.96, 0.92, 0.80))
	var srim := scroll.duplicate()
	srim.append(scroll[0])
	draw_polyline(srim, ink, 0.9 * px, true)
	for e in [-1.0, 1.0]:
		var at: Vector2 = mid + ahead * sl * 0.7 * e
		draw_line(at - across * sw, at + across * sw, ink, 0.9 * px, true)
	draw_circle(mid, r * 0.2, Color("9e1b1b"))


func _clear_at(hull: PackedVector2Array, hb: Rect2, s: Vector2, px: float) -> bool:
	return not _hits_symbol(_moved(hull, s), hb.size, hb.position + s, px)


## Whether a messenger's token, as drawn, would lie on any group's symbol.
func _hits_symbol(hull: PackedVector2Array, size: Vector2, at: Vector2, px: float) -> bool:
	var box := Rect2(at, size)
	for e in map_shapes:
		if (e[1] as Rect2).intersects(box) and _push_apart(e[0], hull) != Vector2.ZERO:
			return true
	return false


## A convex shape filled as a fan of triangles: never lost to a failed triangulation, whichever
## way it is turned.
func _fill_convex(poly: PackedVector2Array, col: Color) -> void:
	var n := poly.size()
	if n < 3:
		return
	var idx := PackedInt32Array()
	for i in range(1, n - 1):
		idx.append_array([0, i, i + 1])
	var cols := PackedColorArray()
	cols.resize(n)
	cols.fill(col)
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), idx, poly, cols)


## The mobile unit's drums on the map stand a little staggered, as its riders stand in irregular
## bands (Game Design 6.5): each its own way back from the front, at most a fifth of its size.
func _drum_back(u, i: int, s: float) -> float:
	if not Rules.banded(u.type):
		return 0.0
	return fposmod(sin(i * 12.9898 + 7.13) * 43758.5453, 1.0) * 0.2 * s


## A group's block in the map view shakes while it is in a fight (not in a pause): a quick
## jolt to and fro along the way it faces and a smaller one across, about a pixel and a half
## on the screen. Each group keeps its own beat, so two blocks at grips jar against each other.
func _shake(u, px: float) -> Vector2:
	var fighting := false
	for t in u.touches:
		fighting = true
		break
	if not fighting:
		return Vector2.ZERO
	var ph: float = float(u.id) * 1.7
	var along: float = sin(_shake_t * TAU * 7.0 + ph) + 0.5 * sin(_shake_t * TAU * 13.0 + ph * 2.3)
	var across: float = sin(_shake_t * TAU * 9.0 + ph * 0.7)
	return (u.facing() * along * 1.0 + u.facing().orthogonal() * across * 0.6) * px


## A tag's text width in pixels, measured once per text (the tags are drawn every frame).
var _text_ws := {}
func _text_w(text: String, fs: int) -> float:
	var k := "%d:%s" % [fs, text]
	if not _text_ws.has(k):
		_text_ws[k] = ThemeDB.fallback_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	return _text_ws[k]


## Over the field every bar shows its two points' lines; their words ("Fall back", "Flee") only
## on a group that matters now: under the mouse, selected, or shaken or worse. (On every bar at
## once, groups at grips stack them into a heap no one can read; the sidebar and the pop-up
## always show them.)
func _bar_words(u) -> bool:
	return u == hovered or u.selected or u.state == "routing" or DangerBar.fill_of(u) >= DangerBar.mark() * 0.5


## Is u's arrows bar shown to you (9.2)? On archers, wherever their danger bar is shown.
func arrows_shown(u) -> bool:
	return bar_shown(u) and float(u.stats["range"]) > 0.0 and u.state != "gone"


## Is u's danger bar shown to you? Yours always; the enemy's only with the setting (start
## screen, off by default), and never against a friend.
func bar_shown(u) -> bool:
	return u.side == me or (Rules.show_enemy_bars() and net == null)
