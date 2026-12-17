extends Node
## Playing with friends, no servers (Game Design 14a). One player hosts on their own computer;
## the others join by the host's address on Radmin VPN (or ZeroTier, Tailscale). Before the
## battle everyone picks a side, up to MAX_PER_SIDE on each, and the host starts it. Two or more
## on a side share its army out along the line, left wing to right (battle.gd share_out): each
## commands their own groups and sees their teammates'. A side nobody picked is the AI's.
## Only the host's battle is worked out: the others' orders go to it, and it sends the battle
## back about twenty times a second. Loaded once for the whole game (project.godot: autoload "Net").

const PORT := 24600
const MAX_PER_SIDE := 4    # players on one side (for now: to be decided)
const BATTLE_SCENE := "res://scenes/battle.tscn"
const START_SCENE := "res://scenes/start.tscn"
const SEND_EVERY := 50     # ms between pictures of the battle sent to the others
const KEEP_ALIVE := 300    # ms: sent this often even when nothing moves (pause, speed)
const ORDERS := ["move", "attack", "halt", "arrange", "shield", "both", "stance", "shell", "shell_on", "shell_del", "shell_all", "shell_mode", "feign", "backstep", "wings", "feign_end", "cancel", "route", "split", "join", "join_foot", "general", "fire_box", "stop_fire", "shape"]

signal changed(text: String)   # for the Start screen: what the connection is doing
signal roster_changed          # for the Start screen: who is in, on which side

var active := false      # a game with others is set up
var is_host := false
var me := 0              # your side: 0 the first army, 1 the second
var army_names := ["Army 1", "Army 2"]   # the host names them (both armies are the same)
var seat := 0            # which player you are on your side
var seed_value := 0      # everyone builds the same field from it
var battle = null        # the battle on screen, once it is
var lost_text := ""      # why the last game ended, for the Start screen
var my_name := "Player"
## Everyone in the game, in the order they came:
## {"id": their connection, "name", "side", "here": still connected, "seat": -1 until a battle gives them one}
var roster: Array = []

var _peer: ENetMultiplayerPeer = null
var _sent_at := 0
var _sent_step := -1
var _ai_sides: Array = []   # (host) sides the AI took over because all their players left


func _ready() -> void:
	preload("res://scripts/settings.gd").carry_over_old_files()   # (first thing: the saved files from before the rename)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_failed)
	multiplayer.server_disconnected.connect(_on_host_gone)
	var c := ConfigFile.new()
	if c.load("user://player.cfg") == OK:
		my_name = _clean_name(str(c.get_value("player", "name", my_name)), "Player")
	if "--net-test" in OS.get_cmdline_user_args() and ResourceLoader.exists("res://tests/net_drive.gd"):
		add_child(load("res://tests/net_drive.gd").new())   # (the automatic tests only: tests/net_drive.gd)


## Closing the window: tell the others at once (else they would wait for the line to time out).
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and _peer != null:
		_peer.close()


func set_name_to(n: String) -> void:
	my_name = _clean_name(n, my_name)
	var c := ConfigFile.new()
	c.set_value("player", "name", my_name)
	c.save("user://player.cfg")


static func _clean_name(n: String, fallback: String) -> String:
	n = n.strip_edges().replace("\n", " ").left(20)
	return n if n != "" else fallback


# ================================================================ setting up

func host() -> String:
	stop()
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_server(PORT, MAX_PER_SIDE * 2 + 2)   # (a few spare, to tell latecomers it's full)
	if err != OK:
		_peer = null
		return "Could not host on port %d (is another copy hosting already?)" % PORT
	_peer.host.compress(ENetConnection.COMPRESS_RANGE_CODER)
	multiplayer.multiplayer_peer = _peer
	active = true
	is_host = true
	roster = [{"id": 1, "name": my_name, "side": 0, "here": true, "seat": -1}]
	_mine_from_roster()
	roster_changed.emit()
	return ""


func join(address: String) -> String:
	stop()
	address = address.strip_edges()
	if address.is_empty():
		return "Type the host's address first"
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_client(address, PORT)
	if err != OK:
		_peer = null
		return "That address can't be used"
	_peer.host.compress(ENetConnection.COMPRESS_RANGE_CODER)
	multiplayer.multiplayer_peer = _peer
	active = true
	is_host = false
	return ""


## Back to playing alone.
func stop() -> void:
	if _peer != null:
		_peer.close()
	_peer = null
	multiplayer.multiplayer_peer = null
	active = false
	is_host = false
	me = 0
	seat = 0
	roster = []
	battle = null
	_ai_sides = []


## This computer's addresses a friend could reach (Radmin VPN's start with 26.).
func my_addresses() -> Array:
	var out := []
	for a in IP.get_local_addresses():
		if a.contains(".") and not a.begins_with("127.") and not a.begins_with("169.254."):
			out.append(a)
	out.sort_custom(func(a, b): return a.begins_with("26.") and not b.begins_with("26."))
	return out


func connected() -> bool:
	return active and (is_host or (_peer != null and _peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED and not roster.is_empty()))


## Players on a side, in the order they came (those still connected, or with a seat to come back to).
func on_side(side: int) -> Array:
	return roster.filter(func(e): return int(e["side"]) == side and (bool(e["here"]) or int(e["seat"]) >= 0))


func _entry(id: int) -> Variant:
	for e in roster:
		if int(e["id"]) == id:
			return e
	return null


func _mine_from_roster() -> void:
	var e = _entry(1 if is_host else multiplayer.get_unique_id())
	if e != null:
		me = int(e["side"])
		seat = maxi(int(e["seat"]), 0)


## Seated: given a place in the battle under way (not just waiting for the next one).
func _seated(side: int) -> Array:
	var out := roster.filter(func(e): return int(e["side"]) == side and int(e["seat"]) >= 0)
	out.sort_custom(func(a, b): return int(a["seat"]) < int(b["seat"]))
	return out


# ================================================================ the lobby

## Pick the side you'll fight on (before the battle, or while waiting for the next one).
func choose_side(side: int) -> void:
	if is_host:
		_set_side(1, side)
	else:
		_ask_side.rpc_id(1, side)


@rpc("any_peer", "call_remote", "reliable")
func _ask_side(side: int) -> void:
	if is_host:
		_set_side(multiplayer.get_remote_sender_id(), side)


func _set_side(id: int, side: int) -> void:
	var e = _entry(id)
	if e == null or not side in [0, 1] or int(e["side"]) == side or int(e["seat"]) >= 0:
		return   # (in the battle under way you keep your side)
	if on_side(side).size() >= MAX_PER_SIDE:
		return
	e["side"] = side
	_share_roster()


## (host) Names an army: whatever you like (both armies are the same).
func name_army(side: int, n: String) -> void:
	if is_host and side in [0, 1]:
		army_names[side] = _clean_name(n, "Army %d" % (side + 1))
		_share_roster()


func _take_names(names: Array) -> void:
	if names.size() == 2:
		army_names = [_clean_name(str(names[0]), "Army 1"), _clean_name(str(names[1]), "Army 2")]


## (host) Everyone ready: to battle.
func start_battle() -> void:
	if not is_host:
		return
	roster = roster.filter(func(e): return bool(e["here"]))   # (those who left are out of the next one)
	for side in 2:
		var k := 0
		for e in roster:
			if int(e["side"]) == side:
				e["seat"] = k
				k += 1
	seed_value = randi()
	battle = null
	_begin.rpc(seed_value, roster, army_names)
	_mine_from_roster()
	roster_changed.emit()
	get_tree().change_scene_to_file(BATTLE_SCENE)


## (host to everyone) Build the battle on this field, with these players.
@rpc("authority", "call_remote", "reliable")
func _begin(s: int, r: Array, names: Array) -> void:
	seed_value = s
	roster = r
	_take_names(names)
	_mine_from_roster()
	battle = null
	roster_changed.emit()
	if int(_entry(multiplayer.get_unique_id()).get("seat", -1)) >= 0:
		get_tree().change_scene_to_file(BATTLE_SCENE)


## (host) Start again on a new field (R): everyone in the game, the late-comers too.
func new_battle() -> void:
	start_battle()


func _share_roster() -> void:
	_mine_from_roster()
	_roster.rpc(roster, army_names)
	roster_changed.emit()


## (host to everyone) Who is in the game.
@rpc("authority", "call_remote", "reliable")
func _roster(r: Array, names: Array) -> void:
	roster = r
	_take_names(names)
	_mine_from_roster()
	roster_changed.emit()


## (host to one) You can't come in.
@rpc("authority", "call_remote", "reliable")
func _refused(text: String) -> void:
	stop()
	changed.emit(text)


## The battle screen has been built: take it over.
func attach(b) -> void:
	battle = b
	b.net = self
	b.me = me
	b.seat = seat
	b.remote = not is_host
	_sent_step = -1
	for side in 2:
		var seats := _seated(side)
		b.share_out(side, seats.size())
		b.lead_names[side] = seats.map(func(e): return str(e["name"]))
	if is_host:
		_ai_sides = []
		b.ai = null
		# the AI commands each side nobody picked (battle.gd made one for the second army)
		b.ais = b.ais.filter(func(a): return _seated(a.side).is_empty())
		for side in 2:
			if _seated(side).is_empty() and b.ais.filter(func(a): return a.side == side).is_empty():
				b.add_ai(side)
		for side in 2:
			_recount(side)


## (host) Who commands the groups of a player who has left: the first teammate still here. With
## nobody of that side left, the battle waits (or the AI takes the side when it goes on); when
## one of them is back, the AI gives the side up.
func _recount(side: int) -> void:
	if battle == null:
		return
	var seats := _seated(side)
	var here := seats.filter(func(e): return bool(e["here"]))
	var st := {}
	if not here.is_empty():
		for e in seats:
			if not bool(e["here"]):
				st[int(e["seat"])] = int(here[0]["seat"])
		if _ai_sides.has(side):
			battle.ais = battle.ais.filter(func(a): return a.side != side)
			_ai_sides.erase(side)
			battle._add_event("The AI has handed %s back." % army_names[side])
	battle.stand_in[side] = st
	_sent_step = -1


func status_text() -> String:
	if is_host:
		var others := roster.filter(func(e): return int(e["id"]) != 1 and bool(e["here"]))
		if others.is_empty():
			return "Online: just you"
		var worst := 0
		for e in others:
			worst = maxi(worst, _ping(int(e["id"])))
		return "Online: %d  %d ms" % [others.size() + 1, worst]
	return "Host %d ms" % _ping(1)


func _ping(id: int) -> int:
	if _peer == null:
		return 0
	var p: ENetPacketPeer = _peer.get_peer(id)
	return int(p.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)) if p != null else 0


# ================================================================ connection events

func _on_peer_connected(_id: int) -> void:
	pass   # (the newcomer says who they are first: _hello)


func _on_connected() -> void:
	changed.emit("Connected. Waiting for the host...")
	_hello.rpc_id(1, my_name)


## (newcomer to host) Here I am.
@rpc("any_peer", "call_remote", "reliable")
func _hello(their_name: String) -> void:
	if not is_host:
		return
	var id := multiplayer.get_remote_sender_id()
	if _entry(id) != null:
		return
	their_name = _clean_name(their_name, "Player %d" % (roster.size() + 1))
	# coming back to a battle under way: they take the place of a player who left
	if battle != null:
		for e in roster:
			if int(e["seat"]) >= 0 and not bool(e["here"]):
				var was: String = e["name"]
				e["id"] = id
				e["name"] = their_name
				e["here"] = true
				var side := int(e["side"])
				battle.lead_names[side][int(e["seat"])] = their_name
				battle._add_event_for(side, "%s has joined and takes command of %s groups." % [their_name, "their" if was == their_name else was + "'s"])
				_recount(side)
				_begin.rpc_id(id, seed_value, roster, army_names)
				_share_roster()
				return
	var side := 0 if on_side(0).size() <= on_side(1).size() else 1
	if on_side(side).size() >= MAX_PER_SIDE:
		side = 1 - side
	if on_side(side).size() >= MAX_PER_SIDE:
		_refused.rpc_id(id, "The game is full: %d on each side." % MAX_PER_SIDE)
		get_tree().create_timer(1.0).timeout.connect(func() -> void:
			if _peer != null:
				_peer.disconnect_peer(id))
		return
	roster.append({"id": id, "name": their_name, "side": side, "here": true, "seat": -1})
	if battle != null:
		battle._add_event("%s has joined. They will fight in the next battle (R)." % their_name)
	_share_roster()


func _on_peer_disconnected(id: int) -> void:
	if not is_host:
		return
	var e = _entry(id)
	if e == null:
		return
	if battle == null or int(e["seat"]) < 0:
		roster.erase(e)   # (not in the battle under way: simply gone)
		_share_roster()
		return
	e["here"] = false
	var side := int(e["side"])
	_recount(side)
	var st: Dictionary = battle.stand_in[side]
	if st.has(int(e["seat"])):
		var to: String = battle.lead_names[side][int(st[int(e["seat"])])]
		battle._add_event_for(side, "%s has left. %s now commands their groups." % [e["name"], to])
		battle._add_event_for(1 - side, "%s has left the battle." % e["name"])
	else:
		battle.paused = true
		battle._add_event("%s has left. Paused until someone joins again, or press Space to play on: the AI will take %s." % [e["name"], army_names[side]])
	_share_roster()


func _on_failed() -> void:
	stop()
	changed.emit("Could not reach the host. Check the address, and that Radmin VPN is on.")


func _on_host_gone() -> void:
	stop()
	lost_text = "The host has left the game."
	get_tree().change_scene_to_file(START_SCENE)


# ================================================================ the battle, both ways

func send_order(order: Dictionary) -> void:
	_order.rpc_id(1, order)


## (a player to the host) An order for one of their groups.
@rpc("any_peer", "call_remote", "reliable")
func _order(order: Dictionary) -> void:
	if not is_host or battle == null:
		return
	var who = _entry(multiplayer.get_remote_sender_id())
	if who == null or int(who["seat"]) < 0:
		return
	var clean := clean_order(order, int(who["side"]), int(who["seat"]))
	if not clean.is_empty():
		battle.command(clean)


## A friend's order as the host takes it: only their own groups, only real orders, each field of
## the kind it should be; {} if it is refused. (Every order the game gives must come through
## whole: tests/online_rules.gd checks each one.)
func clean_order(order: Dictionary, side: int, seat: int) -> Dictionary:
	var u = battle.unit_by_id(int(order.get("unit", -1)))
	if u == null or u.side != side or battle.commander(u) != seat or not order.get("kind", "") in ORDERS:
		return {}   # only their own groups, only real orders
	var clean := {"kind": order["kind"], "unit": u.id, "fast": bool(order.get("fast", false))}
	if order.has("pos"):
		clean["pos"] = Vector2(order["pos"])
	if order.has("angle"):
		clean["angle"] = float(order["angle"])
	if order.has("target"):
		clean["target"] = int(order["target"])
	if order.has("ranks"):
		clean["ranks"] = clampi(int(order["ranks"]), 1, 100000)
	if order.has("on"):
		clean["on"] = bool(order["on"])
	if clean["kind"] == "arrange" and not clean.has("ranks"):
		return {}
	if clean["kind"] == "shape":
		# a preset shape (0.6 step 3): one of the foot shapes by name
		clean["formation"] = str(order.get("formation", ""))
		if not clean["formation"] in ["line", "column", "wedge", "bowl", "square", "circle", "lbend", "echelon"]:
			return {}
	if clean["kind"] in ["shield", "both"] and not clean.has("on"):
		return {}
	if clean["kind"] == "shell":
		# a shield selection (7.4): its legs as [0 row / 1 file, which, from, to] (each from the nearer edge: below 0 from the
		# back or right), at most 64, the enemy group it faces or -1, and its colour
		var legs: Array = []
		var raw = order.get("legs", [])
		if not raw is Array or raw.size() > 64:
			return {}
		for l in raw:
			if not l is Array or l.size() != 4:
				return {}
			legs.append([clampi(int(l[0]), 0, 1), clampi(int(l[1]), -100000, 100000), clampi(int(l[2]), -100000, 100000), clampi(int(l[3]), -100000, 100000)])
		clean["legs"] = legs
		clean["target"] = int(order.get("target", -1))
		clean["colour"] = clampi(int(order.get("colour", -1)), -1, 11)
		clean["mode"] = str(order.get("mode", "focus" if clean["target"] >= 0 else "out"))
	if clean["kind"] in ["shell_on", "shell_del", "shell_mode"]:
		clean["sel"] = int(order.get("sel", -1))   # (which of its selections)
	if clean["kind"] in ["shell_on", "shell_all"] and not clean.has("on"):
		return {}
	if clean["kind"] in ["shell", "shell_mode"]:
		# its target mode (16 Dec 2026): outward, the enemy clicked, or the closest
		clean["mode"] = str(order.get("mode", clean.get("mode", "out")))
		if not clean["mode"] in ["out", "focus", "closest"]:
			return {}
		clean["target"] = int(order.get("target", -1))
	if clean["kind"] == "stance":
		if not str(order.get("stance", "")) in ["", "push", "hold"]:
			return {}
		clean["stance"] = str(order["stance"])
		clean["force"] = clampf(float(order.get("force", 1.0)), 0.0, 1.0)
	if clean["kind"] in ["feign", "backstep", "wings"] and order.has("speed"):
		clean["speed"] = float(order["speed"])   # (kept within the manoeuvre's limits where it is carried out)
	if clean["kind"] in ["move", "feign", "backstep", "wings"] and not clean.has("pos"):
		return {}
	if clean["kind"] == "attack" and not clean.has("target"):
		return {}
	if clean["kind"] == "route":
		# the path: points on the field, no more than a few thousand
		var path: Array = []
		for p in Array(order.get("path", [])).slice(0, 4000):
			if p is Vector2:
				path.append(p)
		if path.size() < 2:
			return {}
		clean["path"] = path
	if clean["kind"] == "fire_box":
		# the ground marked (9.2): its size is checked where it is carried out
		if not clean.has("pos") or not clean.has("angle"):
			return {}
		clean["w"] = clampf(float(order.get("w", 10.0)), 1.0, 2000.0)
		clean["d"] = clampf(float(order.get("d", 10.0)), 1.0, 2000.0)
	if clean["kind"] == "split":
		clean["men"] = int(order.get("men", 0))
		if order.has("parts") and order.has("grid"):
			# split by hand: each part rows and columns of the grid (whole numbers only)
			var parts: Array = []
			for p in Array(order["parts"]).slice(0, 64):
				if not (p is Array) or p.size() != 4:
					return {}
				parts.append([int(p[0]), int(p[1]), int(p[2]), int(p[3])])
			var g: Array = Array(order["grid"])
			if g.size() != 2:
				return {}
			clean["parts"] = parts
			clean["grid"] = [clampi(int(g[0]), 1, 100000), clampi(int(g[1]), 1, 100000)]
	if clean["kind"] == "join":
		var other = battle.unit_by_id(int(order.get("with", -1)))
		if other == null or battle.commander(other) != seat or other.side != u.side:
			return {}
		clean["with"] = other.id
	if clean["kind"] == "join_foot":
		# the groups to join (6.6c): their own, each checked again where it is carried out
		var ids: Array = []
		for id in Array(order.get("with", [])).slice(0, 64):
			var g = battle.unit_by_id(int(id))
			if g == null or battle.commander(g) != seat or g.side != u.side:
				return {}
			ids.append(g.id)
		if ids.is_empty():
			return {}
		clean["with"] = ids
	if clean["kind"] == "general":
		clean["back"] = float(order.get("back", 100.0))   # (kept within its limits where it is carried out)
	return clean


## Anyone can pause or go on.
func set_paused(on: bool) -> void:
	if is_host:
		_pause_here(on, my_name)
	else:
		_ask_pause.rpc_id(1, on)


@rpc("any_peer", "call_remote", "reliable")
func _ask_pause(on: bool) -> void:
	var e = _entry(multiplayer.get_remote_sender_id())
	if is_host and battle != null and e != null:
		_pause_here(on, str(e["name"]))


func _pause_here(on: bool, who: String) -> void:
	if battle == null or battle.paused == on:
		return
	if not on:
		# a side whose players have all gone: the AI takes it to play on
		for side in 2:
			var seats := _seated(side)
			if not seats.is_empty() and seats.filter(func(e): return bool(e["here"])).is_empty() and not _ai_sides.has(side):
				battle.add_ai(side)
				_ai_sides.append(side)
				battle._add_event("The AI has taken %s." % army_names[side])
	battle.paused = on
	if battle.time > 0.0:
		battle._add_event("%s %s the battle." % [who, "paused" if on else "went on with"])
	_sent_step = -1


## (host to a player) The battle as it stands, as their side sees it.
@rpc("authority", "call_remote", "unreliable_ordered")
func _state(size: int, packed: PackedByteArray) -> void:
	if battle == null or not is_instance_valid(battle) or not battle.is_inside_tree() or size <= 0 or size > 1 << 22:
		return
	var s = bytes_to_var(packed.decompress(size, FileAccess.COMPRESSION_ZSTD))   # (never objects)
	if s is Dictionary:
		battle.apply_state(s)


func _process(_delta: float) -> void:
	if not is_host or battle == null:
		return
	var now := Time.get_ticks_msec()
	var moved: bool = battle.step_count != _sent_step
	if not ((moved and now - _sent_at >= SEND_EVERY) or now - _sent_at >= KEEP_ALIVE):
		return
	_sent_at = now
	_sent_step = battle.step_count
	var packs := {}   # each side's picture, made once (about 650 bytes, so it fits in one packet)
	for e in roster:
		var id := int(e["id"])
		if id == 1 or not bool(e["here"]) or int(e["seat"]) < 0:
			continue
		var side := int(e["side"])
		if not packs.has(side):
			var raw := var_to_bytes(battle.pack_state(side))
			packs[side] = [raw.size(), raw.compress(FileAccess.COMPRESSION_ZSTD)]
		_state.rpc_id(id, packs[side][0], packs[side][1])
