extends Node
## Two players, no servers (Game Design 14a). One player hosts on their own computer; the
## friend joins by the host's address on Radmin VPN (or ZeroTier, Tailscale). Only the host's
## battle is worked out: the friend's orders go to it, and it sends the battle back about
## twenty times a second. Loaded once for the whole game (project.godot: autoload "Net").

const PORT := 24600
const BATTLE_SCENE := "res://scenes/battle.tscn"
const START_SCENE := "res://scenes/start.tscn"
const SEND_EVERY := 50     # ms between pictures of the battle sent to the friend
const KEEP_ALIVE := 300    # ms: sent this often even when nothing moves (pause, speed)

signal changed(text: String)   # for the Start screen: what the connection is doing

var active := false      # a two-player game is set up
var is_host := false
var me := 0              # the host commands the first army, the friend the second
var seed_value := 0      # both build the same field from it
var friend_here := false # (host) the friend is connected
var battle = null        # the battle on screen, once it is
var lost_text := ""      # why the last game ended, for the Start screen

var _peer: ENetMultiplayerPeer = null
var _sent_at := 0
var _sent_step := -1
var _ai_took_over := false


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_failed)
	multiplayer.server_disconnected.connect(_on_host_gone)


# ================================================================ setting up

func host() -> String:
	stop()
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_server(PORT, 1)
	if err != OK:
		_peer = null
		return "Could not host on port %d (is another copy hosting already?)" % PORT
	_peer.host.compress(ENetConnection.COMPRESS_RANGE_CODER)
	multiplayer.multiplayer_peer = _peer
	active = true
	is_host = true
	me = 0
	seed_value = randi()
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
	me = 1
	return ""


## Back to playing alone.
func stop() -> void:
	if _peer != null:
		_peer.close()
	_peer = null
	multiplayer.multiplayer_peer = null
	active = false
	is_host = false
	friend_here = false
	me = 0
	battle = null
	_ai_took_over = false


## This computer's addresses a friend could reach (Radmin VPN's start with 26.).
func my_addresses() -> Array:
	var out := []
	for a in IP.get_local_addresses():
		if a.contains(".") and not a.begins_with("127.") and not a.begins_with("169.254."):
			out.append(a)
	out.sort_custom(func(a, b): return a.begins_with("26.") and not b.begins_with("26."))
	return out


## The battle screen has been built: take it over.
func attach(b) -> void:
	battle = b
	b.net = self
	b.me = me
	b.remote = not is_host
	_sent_step = -1
	if is_host:
		b.ais = b.ais.filter(func(a): return a.side != 1)   # the friend commands the second army
		b.ai = null
		_ai_took_over = false


func status_text() -> String:
	if is_host:
		if friend_here:
			return "Friend %d ms" % _ping()
		return "AI has friend's army" if _ai_took_over else "Friend away"
	return "Host %d ms" % _ping()


func _ping() -> int:
	if _peer == null:
		return 0
	var p: ENetPacketPeer = null
	for id in multiplayer.get_peers():
		p = _peer.get_peer(id)
	return int(p.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)) if p != null else 0


# ================================================================ connection events

func _on_peer_connected(id: int) -> void:
	if not is_host:
		return
	friend_here = true
	if battle != null:
		# back after dropping out: they take their army back from the AI
		battle.ais = battle.ais.filter(func(a): return a.side != 1)
		_ai_took_over = false
		battle._add_event("Your friend has joined.")
	_begin.rpc_id(id, seed_value)
	if battle == null:
		get_tree().change_scene_to_file(BATTLE_SCENE)
	_sent_step = -1


func _on_peer_disconnected(_id: int) -> void:
	if not is_host:
		return
	friend_here = false
	if battle != null:
		battle.paused = true
		battle._add_event("Your friend has left. Paused until they join again, or press Space to play on against the AI.")


func _on_connected() -> void:
	changed.emit("Connected. Waiting for the battle...")


func _on_failed() -> void:
	stop()
	changed.emit("Could not reach the host. Check the address, and that Radmin VPN is on.")


func _on_host_gone() -> void:
	stop()
	lost_text = "The host has left the battle."
	get_tree().change_scene_to_file(START_SCENE)


# ================================================================ the battle, both ways

## (host to friend) Build the battle on this field.
@rpc("authority", "call_remote", "reliable")
func _begin(s: int) -> void:
	seed_value = s
	battle = null
	get_tree().change_scene_to_file(BATTLE_SCENE)


## (host) Start again on a new field, both of you.
func new_battle() -> void:
	if not is_host:
		return
	seed_value = randi()
	battle = null
	if friend_here:
		_begin.rpc(seed_value)
	get_tree().change_scene_to_file(BATTLE_SCENE)


func send_order(order: Dictionary) -> void:
	_order.rpc_id(1, order)


## (friend to host) An order for one of the friend's groups.
@rpc("any_peer", "call_remote", "reliable")
func _order(order: Dictionary) -> void:
	if not is_host or battle == null:
		return
	var u = battle.unit_by_id(int(order.get("unit", -1)))
	if u == null or u.side != 1 or not order.get("kind", "") in ["move", "attack", "halt", "arrange", "shield", "both", "engage", "feign", "backstep", "wings", "feign_end", "cancel", "route", "split", "join", "general", "fire", "stop_fire"]:
		return   # only their own groups, only real orders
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
		return
	if clean["kind"] in ["shield", "both"] and not clean.has("on"):
		return
	if clean["kind"] == "engage":
		if not str(order.get("setting", "")) in ["push", "hold", "give"]:
			return
		clean["setting"] = str(order["setting"])
	if clean["kind"] in ["feign", "backstep", "wings"] and order.has("speed"):
		clean["speed"] = float(order["speed"])   # (kept within the manoeuvre's limits where it is carried out)
	if clean["kind"] in ["move", "feign", "backstep", "wings"] and not clean.has("pos"):
		return
	if clean["kind"] in ["attack", "fire"] and not clean.has("target"):
		return
	if clean["kind"] == "route":
		# the path: points on the field, no more than a few thousand
		var path: Array = []
		for p in Array(order.get("path", [])).slice(0, 4000):
			if p is Vector2:
				path.append(p)
		if path.size() < 2:
			return
		clean["path"] = path
	if clean["kind"] == "split":
		clean["men"] = int(order.get("men", 0))
	if clean["kind"] == "join":
		clean["with"] = int(order.get("with", -1))
	if clean["kind"] == "general":
		clean["back"] = float(order.get("back", 100.0))   # (kept within its limits where it is carried out)
	battle.command(clean)


## Either player can pause or go on.
func set_paused(on: bool) -> void:
	if is_host:
		_pause_here(on, "You")
	else:
		_ask_pause.rpc_id(1, on)


@rpc("any_peer", "call_remote", "reliable")
func _ask_pause(on: bool) -> void:
	if is_host and battle != null:
		_pause_here(on, "Your friend")


func _pause_here(on: bool, who: String) -> void:
	if battle == null or battle.paused == on:
		return
	if not on and not friend_here and not _ai_took_over:
		battle.add_ai(1)   # the friend is gone: the AI takes their army
		_ai_took_over = true
		battle._add_event("The AI has taken your friend's army.")
	battle.paused = on
	if battle.time > 0.0:
		battle._add_event("%s %s the battle." % [who, "paused" if on else "went on with"])
	_sent_step = -1


## (host to friend) The battle as it stands.
@rpc("authority", "call_remote", "unreliable_ordered")
func _state(size: int, packed: PackedByteArray) -> void:
	if battle == null or size <= 0 or size > 1 << 22:
		return
	var s = bytes_to_var(packed.decompress(size, FileAccess.COMPRESSION_ZSTD))   # (never objects)
	if s is Dictionary:
		battle.apply_state(s)


func _process(_delta: float) -> void:
	if not is_host or not friend_here or battle == null:
		return
	var now := Time.get_ticks_msec()
	var moved: bool = battle.step_count != _sent_step
	if (moved and now - _sent_at >= SEND_EVERY) or now - _sent_at >= KEEP_ALIVE:
		_sent_at = now
		_sent_step = battle.step_count
		# packed small (about 650 bytes) so it fits in one packet
		var raw := var_to_bytes(battle.pack_state(1))
		_state.rpc(raw.size(), raw.compress(FileAccess.COMPRESSION_ZSTD))
