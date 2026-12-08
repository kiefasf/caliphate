extends Node
## Plays one seat of a game with friends by itself, for the automatic test (tests/net_test.sh).
## Started with: <game> -- --net-test role=host|join name=A side=0|1 [quit_at=S] [join_at=S]
## Each copy says what it saw on its own lines (NET ...); the host gathers the verdict.
## The scene: host A and B on the Army 1, C and D on the Army 2. Each orders one of their own
## groups (it must be carried out) and one of a teammate's (it must be refused). D leaves:
## C must take D's groups. E joins late: E must take D's place.

var args := {}
var net
var t := 0.0
var t_battle := -1.0
var done := {}
var ordered := {}   # (host) groups that have had an order, by id
var lines := []


func _ready() -> void:
	name = "Drive"
	for a in OS.get_cmdline_user_args():
		if a.contains("="):
			args[a.get_slice("=", 0)] = a.get_slice("=", 1)
	net = get_parent()
	net.my_name = args.get("name", "X")


func say(s: String) -> void:
	print("NET %s: %s" % [args.get("name"), s])
	if not net.is_host and net.connected():
		_report.rpc_id(1, "%s: %s" % [args.get("name"), s])


@rpc("any_peer", "call_remote", "reliable")
func _report(s: String) -> void:
	print("NET (from) " + s)
	lines.append(s)


func once(key: String) -> bool:
	if done.has(key):
		return false
	done[key] = true
	return true


func units_of(side: int, s: int) -> Array:
	var out: Array = net.battle.units.filter(func(u): return u.side == side and u.lead == s)
	out.sort_custom(func(a, b): return a.id < b.id)
	return out


func _process(delta: float) -> void:
	t += delta
	if t > float(args.get("give_up", "110")):
		print("NET %s: FAIL gave up at %d s" % [args.get("name"), t])
		get_tree().quit(1)
		return
	var side := int(args.get("side", "0"))
	if args.get("mode") == "solo":
		if t > 2.0 and once("go"):
			get_tree().current_scene._start()
		if t > 9.0 and once("snap"):
			var sc = get_tree().current_scene
			var b = sc.get_children().filter(func(c): return "units" in c and "bodies" in c)[0]
			var mv = b.get_children().filter(func(c): return "_layers" in c)
			var u = b.units.filter(func(x): return x.side == b.me)[0]
			print("DIAG zoom %s bodies %s units %d first %s pos %s men %s view %s" % [b._zoom(), b.bodies != null, b.units.size(), u.name, u.pos, u.count(), b._view_rect()])
			if b.bodies != null:
				print("DIAG draw floats %d" % b.bodies.crowd.draw(u.id, 0, u.count(), 0, 0.0, 1.0, 0.0).size())
			for m in mv:
				print("DIAG layers ", m._layers.keys(), " ", m._layers.values().map(func(l): return [l.visible, l.multimesh.visible_instance_count if l.multimesh else -1]))
			_snap("solo.png")
			get_tree().quit(0)
		return
	if args.get("mode") == "shot":
		_shot_host() if args.get("role") == "host" else _shot_join()
		return
	if args.get("mode") == "coop" and args.get("role") == "host":
		_coop_host()
	elif args.get("mode") == "coop":
		_join(side)
	elif args.get("mode") == "duel":
		_duel_host() if args.get("role") == "host" else _duel_join()
	elif args.get("role") == "host":
		_host(side)
	else:
		_join(side)


func _host(side: int) -> void:
	if once("host"):
		var err: String = net.host()
		say("hosting " + (err if err != "" else "ok"))
		net.choose_side(side)
	if net.battle == null:
		if t_battle < 0.0 and net.roster.size() == 4 and net.on_side(0).size() == 2 and net.on_side(1).size() == 2 and once("start"):
			say("4 players, 2 a side: starting")
			net.start_battle()
		return
	if t_battle < 0.0:
		t_battle = t
		var b = net.battle
		say("in battle: me %d seat %d, AIs %d, groups per player %s" % [b.me, b.seat, b.ais.size(),
			str([units_of(0, 0).size(), units_of(0, 1).size(), units_of(1, 0).size(), units_of(1, 1).size()])])
	var b = net.battle
	for u in b.units:
		if u.has_move or not u.pending.is_empty() or not u.msg_queue.is_empty() or b.couriers.any(func(c): return c["unit"] == u):
			ordered[u.id] = true
	var bt := t - t_battle
	if bt > 3.0 and once("go"):
		b.speed = b.SPEEDS[b.SPEEDS.size() - 1]
		net.set_paused(false)
		say("unpaused")
	if bt > 12.0 and once("after_leave"):
		say("after D left: stand-in %s, paused %s, AIs %d" % [str(b.stand_in), b.paused, b.ais.size()])
	if args.has("verdict_at") and bt > float(args["verdict_at"]) and once("verdict"):
		var r0 := units_of(0, 0)
		var r1 := units_of(0, 1)
		var a0 := units_of(1, 0)
		var a1 := units_of(1, 1)
		var checks := [
			["B's own group took B's order", ordered.has(r1[0].id)],
			["B could not order A's group", not ordered.has(r0[0].id)],
			["C's own group took C's order", ordered.has(a0[0].id)],
			["C could not order D's group while D was there", not ordered.has(a1[1].id)],
			["C commanded D's group once D left", ordered.has(a1[0].id)],
			["E, joining late, commanded D's old group", ordered.has(a1[a1.size() - 1].id)],
			["E took D's seat", net.roster.any(func(e): return e["name"] == "E" and int(e["seat"]) == 1 and int(e["side"]) == 1)],
			["nobody stands in once E is back", (b.stand_in[1] as Dictionary).is_empty()],
			["no AI on a side with players", b.ais.is_empty()],
		]
		var bad := 0
		for c in checks:
			print("NET CHECK %s: %s" % ["ok " if c[1] else "FAIL", c[0]])
			if not c[1]:
				bad += 1
		for l in lines:
			if l.contains("FAIL"):
				bad += 1
		print("NET VERDICT: %s (%d failed)" % ["PASS" if bad == 0 else "FAIL", bad])
		get_tree().quit(0 if bad == 0 else 1)


func _join(side: int) -> void:
	if t < float(args.get("join_at", "1.5")):
		return
	if once("join"):
		print("NET %s: joining: %s" % [args.get("name"), net.join(args.get("addr", "127.0.0.1"))])
	if not net.active:
		if done.has("join") and once("dropped"):
			print("NET %s: the game has ended" % args.get("name"))
			get_tree().quit(0)
		return
	if net.connected() and net.me != side and net.battle == null and once("side"):
		net.choose_side(side)
	if net.battle == null or net.battle.units.is_empty():
		return
	var b = net.battle
	if t_battle < 0.0:
		t_battle = t
		say("in battle: side %d seat %d, my groups %d" % [b.me, b.seat, b.units.filter(func(u): return b.mine(u)).size()])
	var bt := t - t_battle
	var me_name: String = args.get("name")
	if bt > 5.0 and once("orders") and me_name in ["B", "C"]:
		var own := units_of(b.me, b.seat)
		var mate := units_of(b.me, 1 - b.seat)
		b.command({"kind": "move", "unit": own[0].id, "pos": own[0].pos - own[0].facing() * 20.0, "angle": own[0].angle, "fast": false})
		var bad = mate[0] if me_name == "B" else mate[1]
		net.send_order({"kind": "move", "unit": bad.id, "pos": bad.pos - bad.facing() * 20.0, "angle": bad.angle, "fast": false})
		say("ordered my group %d, tried teammate's group %d" % [own[0].id, bad.id])
	if args.has("quit_at") and bt > float(args["quit_at"]) and once("quit"):
		say("leaving")
		net.stop()   # (as Back on the menu, or closing the window, does)
		get_tree().create_timer(0.5).timeout.connect(func(): get_tree().quit(0))
	if me_name == "C" and bt > 15.0 and once("take_over"):
		var all_arab: int = b.units.filter(func(u): return u.side == 1).size()
		var mine: int = b.units.filter(func(u): return b.mine(u)).size()
		say("%s after D left: I command %d of %d Arab groups" % ["ok" if mine == all_arab else "FAIL", mine, all_arab])
		var d0 = units_of(1, 1)[0]
		b.command({"kind": "move", "unit": d0.id, "pos": d0.pos - d0.facing() * 20.0, "angle": d0.angle, "fast": false})
	if me_name == "E" and bt > 5.0 and once("e_check"):
		var mine: int = b.units.filter(func(u): return b.mine(u)).size()
		say("%s back in D's place: side %d seat %d, I command %d groups" % ["ok" if mine > 0 and b.me == 1 and b.seat == 1 else "FAIL", b.me, b.seat, mine])
		var last = units_of(1, 1)[-1]
		b.command({"kind": "move", "unit": last.id, "pos": last.pos - last.facing() * 20.0, "angle": last.angle, "fast": false})


# ================================================================ one against one
# Host A (Army 1) against B (Army 2). B orders their own group and tries one of A's; B pauses
# and goes on; B leaves (the battle waits), A goes on (the AI takes the Army 2), B comes back
# (the AI hands them back), A presses R: a new battle for both.

var checks := []
var seed_was := 0
var b_gone_t := -1.0

func check(what: String, ok: bool) -> void:
	checks.append([what, ok])
	print("NET CHECK %s: %s" % ["ok " if ok else "FAIL", what])


func _duel_host() -> void:
	if once("host"):
		net.host()
	if net.battle == null:
		if net.roster.size() == 2 and once("start"):
			net.start_battle()
		return
	var b = net.battle
	for u in b.units:
		if u.has_move or not u.pending.is_empty() or not u.msg_queue.is_empty() or b.couriers.any(func(c): return c["unit"] == u):
			ordered[u.id] = true
	if t_battle < 0.0:
		t_battle = t
		seed_was = net.seed_value
		check("the friend's side is not the AI's", b.ais.is_empty())
	var bt := t - t_battle
	if bt > 3.0 and once("go"):
		b.speed = b.SPEEDS[b.SPEEDS.size() - 1]
		net.set_paused(false)
	var arabs: Array = b.units.filter(func(u): return u.side == 1)
	var romans: Array = b.units.filter(func(u): return u.side == 0)
	if bt > 9.0 and once("orders"):
		check("B's order reached B's group", ordered.has(arabs[0].id))
		check("B could not order A's group", not ordered.has(romans[0].id))
	if bt > 9.5 and once("pause_seen"):
		check("B paused the battle for both", b.paused)
		net.set_paused(false)
	if not done.has("b_left") and net.roster.size() == 2 and not bool(net.roster[1]["here"]):
		done["b_left"] = true
		b_gone_t = t
	if b_gone_t > 0.0 and t - b_gone_t > 1.0 and once("after_left"):
		check("B left: the battle waits", b.paused)
		net.set_paused(false)   # (Space)
		check("A went on: the AI took the Army 2", b.ais.size() == 1 and b.ais[0].side == 1 and not b.paused)
	if done.has("after_left") and not done.has("back") and bool(net.roster[1]["here"]):
		done["back"] = true
		check("B came back: the AI handed the Army 2 back", b.ais.is_empty())
	if done.has("back") and once("new"):
		get_tree().create_timer(4.0).timeout.connect(func():
			print("NET A: R, a new battle")
			net.new_battle())
	if done.has("new") and net.seed_value != seed_was and once("new_seen"):
		check("R made a new battle", true)
		get_tree().create_timer(6.0).timeout.connect(func():
			for l in lines:
				check(l, not l.contains("FAIL"))
			var bad := checks.filter(func(c): return not c[1]).size()
			print("NET VERDICT: %s (%d failed)" % ["PASS" if bad == 0 else "FAIL", bad])
			get_tree().quit(0 if bad == 0 else 1))


var battles_seen := 0
var last_battle = null

func _duel_join() -> void:
	if t < float(args.get("join_at", "1.5")):
		return
	if once("join"):
		net.join(args.get("addr", "127.0.0.1"))
	if not net.active:
		if done.has("left") and not done.has("rejoin") and t > float(args.get("rejoin_at", "0")):
			done["rejoin"] = true
			net.join(args.get("addr", "127.0.0.1"))
		elif (not done.has("left") or done.has("rejoin")) and once("ended"):
			get_tree().quit(0)
		return
	var b = net.battle
	if b == null or b.units.is_empty() or not b.is_inside_tree():
		return
	if b != last_battle:
		last_battle = b
		battles_seen += 1
		t_battle = t
		var mine: int = b.units.filter(func(u): return b.mine(u)).size()
		say("%s battle %d: I am the Army 2 and command all %d of their groups" % ["ok" if b.me == 1 and mine == b.units.filter(func(u): return u.side == 1).size() else "FAIL", battles_seen, mine])
		if battles_seen == 3:
			say("ok the new battle (R) reached me")
	var bt := t - t_battle
	if battles_seen == 1 and bt > 5.0 and once("orders"):
		var own = b.units.filter(func(u): return u.side == 1)[0]
		var foe = b.units.filter(func(u): return u.side == 0)[0]
		b.command({"kind": "move", "unit": own.id, "pos": own.pos - own.facing() * 20.0, "angle": own.angle, "fast": false})
		net.send_order({"kind": "move", "unit": foe.id, "pos": foe.pos + Vector2(0, 30), "angle": foe.angle, "fast": false})
	if battles_seen == 1 and bt > 8.0 and once("pause"):
		net.set_paused(true)
	if battles_seen == 1 and bt > 13.0 and once("left"):
		say("leaving for a moment")
		net.stop()
		args["rejoin_at"] = str(t + 6.0)


# ================================================================ two together against the AI
func _coop_host() -> void:
	if once("host"):
		net.host()
		net.choose_side(1)   # both on the Army 2: the AI has the Army 1
	if net.battle == null:
		if net.roster.size() == 2 and net.on_side(1).size() == 2 and once("start"):
			net.start_battle()
		return
	if once("look"):
		var b = net.battle
		check("the AI commands the Army 1, and only them", b.ais.size() == 1 and b.ais[0].side == 0)
		check("the host is on the Army 2", b.me == 1 and b.seat == 0)
		check("the Army 2 shared out 4 and 4", units_of(1, 0).size() == 4 and units_of(1, 1).size() == 4)
		get_tree().create_timer(5.0).timeout.connect(func():
			b.speed = b.SPEEDS[b.SPEEDS.size() - 1]
			net.set_paused(false))
		get_tree().create_timer(20.0).timeout.connect(func():
			print("NET host: battle time %s, frames %.1f ms" % [b.time_text(), b._base_s * 1000.0])
			check("the AI moved its Army 1", b.units.any(func(u): return u.side == 0 and (u.has_move or u.state != "idle")))
			var bad := checks.filter(func(c): return not c[1]).size()
			print("NET VERDICT: %s (%d failed)" % ["PASS" if bad == 0 else "FAIL", bad])
			get_tree().quit(0 if bad == 0 else 1))


# ================================================================ pictures (through the menu itself)
func _snap(file: String) -> void:
	var img := get_viewport().get_texture().get_image()
	img.save_png(args.get("out", "user://") + "/" + file)
	print("NET picture " + file)


func _shot_host() -> void:
	var menu = get_tree().current_scene
	if t > 2.0 and once("page"):
		menu._go("friend")
	if t > 3.5 and once("host"):
		menu._name_edit.text = args.get("name")
		menu._host()
		if args.has("army2"):
			net.name_army(1, args["army2"])
	if net.battle == null:
		if net.roster.size() == 3 and net.on_side(0).size() == 2 and once("lobby"):
			get_tree().create_timer(2.0).timeout.connect(func():
				_snap("lobby.png")
				net.start_battle())
		return
	if once("in"):
		get_tree().create_timer(4.0).timeout.connect(func():
			var cam = get_tree().current_scene.get_children().filter(func(c): return "min_zoom" in c)[0]
			cam._set_zoom(float(args.get("zoom", "2.2"))))
		get_tree().create_timer(6.0).timeout.connect(func():
			_snap("battle.png")
			get_tree().quit(0))


func _shot_join() -> void:
	if t > float(args.get("join_at", "5")) and once("join"):
		var menu = get_tree().current_scene
		menu._go("friend")
		menu._name_edit.text = args.get("name")
		menu._address.text = args.get("addr", "127.0.0.1")
		menu._join()
	if net.connected() and net.me != int(args.get("side")) and net.battle == null and once("side"):
		net.choose_side(int(args.get("side")))
	if done.has("join") and not net.active and once("end"):
		get_tree().quit(0)
