extends Node
## The Painted World's game: its save, and playing it with a friend (your words, 17 Dec 2026: "add a multiplayer
## which works with radmin vpn similar to the other one, where my friend can join and whatever we do, gets saved
## like an actual game. My friend also gets a robot body similar to mine"). Loaded once for the whole game
## (project.godot: autoload "World").
## One player hosts on their own computer; the friend joins by the host's address on Radmin VPN. The host's
## computer keeps the save: the world (its seed), the time of day, and where each player's robot is and how they
## were looking, by their name, so a friend who comes back finds their robot where they left it. Each player
## moves their own robot and sends where it is twenty times a second; the time of day is shared.

const PORT := 24610           # (the battle game uses 24600: both can run at once)
const MAX_PLAYERS := 4
const SAVES := "user://painted_saves"     # one file a world: its name, seed, time, everyone's robot
const ME := "user://painted_player.cfg"   # your name
const EXPLORE := "res://scenes/explore.tscn"
const MENU := "res://scenes/paint_menu.tscn"
const SAVE_EVERY := 10.0      # s

signal changed(text: String)            # for the menu: what the connection is doing
signal robot_moved(id: int, state: Array)
signal player_left(id: int)
signal hour_set(hour: float)

var world_seed := 1
var hour := 8.0
var slot := ""                # the save being played (its file name); "" for a friend's world
var my_name := "Player"
var active := false           # playing with a friend
var is_host := false
var me_saved = []             # where my robot and view were, for the world opening (empty: a new start)
var players := {}             # (host) the connected: id -> name
var saved := {}               # every player's last state, by name: [position, face, view, focus, zoom]
var lost_text := ""           # why the last game with a friend ended, for the menu

var _peer: ENetMultiplayerPeer = null
var _save_t := 0.0


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_failed)
	multiplayer.server_disconnected.connect(_on_host_gone)
	DirAccess.make_dir_recursive_absolute(SAVES)
	var c := ConfigFile.new()
	if c.load(ME) == OK:
		my_name = str(c.get_value("me", "name", my_name))


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save()
		if _peer != null:
			_peer.close()


func set_name_to(n: String) -> void:
	n = n.strip_edges().replace("\n", " ").left(20)
	if n != "":
		my_name = n
	var c := ConfigFile.new()
	c.set_value("me", "name", my_name)
	c.save(ME)


# ================================================================ the saves

## Every saved world, the last played first: [{"slot", "name", "seed", "hour", "players", "played"}].
func list_saves() -> Array:
	var out := []
	for f in DirAccess.get_files_at(SAVES):
		if not f.ends_with(".cfg"):
			continue
		var c := ConfigFile.new()
		if c.load(SAVES.path_join(f)) != OK:
			continue
		var who: Dictionary = c.get_value("world", "players", {})
		out.append({"slot": f.get_basename(), "name": str(c.get_value("world", "name", f.get_basename())),
			"seed": int(c.get_value("world", "seed", 1)), "hour": float(c.get_value("world", "hour", 8.0)),
			"players": who.keys(), "played": int(c.get_value("world", "played", 0))})
	out.sort_custom(func(a, b): return a["played"] > b["played"])
	return out


## A new saved world, named, with a seed of its own. Returns its slot.
func new_save(world_name: String) -> String:
	world_name = world_name.strip_edges().left(30)
	if world_name == "":
		world_name = "World %d" % (list_saves().size() + 1)
	var s := "w%d" % Time.get_unix_time_from_system()
	while FileAccess.file_exists(SAVES.path_join(s + ".cfg")):
		s += "x"
	var c := ConfigFile.new()
	c.set_value("world", "name", world_name)
	c.set_value("world", "seed", int(Time.get_unix_time_from_system()) % 100000 + 1)
	c.set_value("world", "hour", 8.0)
	c.set_value("world", "players", {})
	c.set_value("world", "played", int(Time.get_unix_time_from_system()))
	c.save(SAVES.path_join(s + ".cfg"))
	return s


## A saved world back: its land, its time, and where everyone's robot was.
func load_save(s: String) -> void:
	slot = s
	var c := ConfigFile.new()
	c.load(SAVES.path_join(s + ".cfg"))
	world_seed = int(c.get_value("world", "seed", 1))
	hour = float(c.get_value("world", "hour", 8.0))
	saved = c.get_value("world", "players", {})
	me_saved = saved.get(my_name, [])


## The host (or the player alone) writes the world down. A friend's computer keeps nothing: their robot is in
## the host's save, under their name, and is there again whenever they join.
func save() -> void:
	if slot == "" or (active and not is_host):
		return
	var explore = get_tree().current_scene
	if explore != null and explore.has_method("my_state") and explore.ready_to_move:
		saved[my_name] = explore.my_state()
	var path := SAVES.path_join(slot + ".cfg")
	var c := ConfigFile.new()
	c.load(path)
	c.set_value("world", "seed", world_seed)
	c.set_value("world", "hour", hour)
	c.set_value("world", "players", saved)
	c.set_value("world", "played", int(Time.get_unix_time_from_system()))
	c.save(path)


func _process(delta: float) -> void:
	_save_t += delta
	if _save_t >= SAVE_EVERY:
		_save_t = 0.0
		save()


# ================================================================ playing alone

func play_alone(s: String) -> void:
	stop()
	load_save(s)
	get_tree().change_scene_to_file(EXPLORE)


# ================================================================ playing with a friend

## Host a saved world for a friend to join, whenever they like, as often as they like.
func host(s: String) -> String:
	stop()
	_peer = ENetMultiplayerPeer.new()
	if _peer.create_server(PORT, MAX_PLAYERS) != OK:
		_peer = null
		return "Could not host on port %d (is another copy hosting already?)" % PORT
	multiplayer.multiplayer_peer = _peer
	active = true
	is_host = true
	players = {1: my_name}
	load_save(s)
	get_tree().change_scene_to_file(EXPLORE)
	return ""

func join(address: String) -> String:
	stop()
	slot = ""
	address = address.strip_edges()
	if address.is_empty():
		return "Type the host's address first"
	_peer = ENetMultiplayerPeer.new()
	if _peer.create_client(address, PORT) != OK:
		_peer = null
		return "That address can't be used"
	multiplayer.multiplayer_peer = _peer
	active = true
	is_host = false
	changed.emit("Joining %s..." % address)
	return ""


## Back to playing alone (the world is saved first).
func stop() -> void:
	save()
	if _peer != null:
		_peer.close()
	_peer = null
	multiplayer.multiplayer_peer = null
	active = false
	is_host = false
	players = {}
	slot = ""


func leave_to_menu() -> void:
	stop()
	get_tree().change_scene_to_file(MENU)


## This computer's addresses a friend could reach (Radmin VPN's start with 26.).
func my_addresses() -> Array:
	var out := []
	for a in IP.get_local_addresses():
		if a.contains(".") and not a.begins_with("127.") and not a.begins_with("169.254."):
			out.append(a)
	out.sort_custom(func(a, b): return a.begins_with("26.") and not b.begins_with("26."))
	return out


func _on_connected() -> void:
	changed.emit("Connected. Getting the world...")
	_hello.rpc_id(1, my_name)


func _on_failed() -> void:
	stop()
	changed.emit("Could not reach the host. Check the address, and that Radmin VPN is on.")


func _on_host_gone() -> void:
	_peer = null
	multiplayer.multiplayer_peer = null
	active = false
	lost_text = "The host left the game."
	get_tree().change_scene_to_file(MENU)


func _on_peer_connected(_id: int) -> void:
	pass   # (the friend says who they are first: _hello)


func _on_peer_disconnected(id: int) -> void:
	if is_host and players.has(id):
		players.erase(id)
		save()
	player_left.emit(id)


## (to the host) A friend has come: they get the world, the time, and where their robot was.
@rpc("any_peer", "reliable")
func _hello(their_name: String) -> void:
	if not is_host:
		return
	var id := multiplayer.get_remote_sender_id()
	their_name = their_name.strip_edges().left(20)
	if their_name == "" or their_name in players.values():
		their_name = "%s %d" % [their_name if their_name != "" else "Player", id % 1000]
	players[id] = their_name
	_welcome.rpc_id(id, world_seed, hour, saved.get(their_name, []))


## (to the friend) The host's world: build it and go in.
@rpc("authority", "reliable")
func _welcome(s: int, h: float, mine: Array) -> void:
	world_seed = s
	hour = h
	me_saved = mine
	get_tree().change_scene_to_file(EXPLORE)


## Each player sends their robot's state twenty times a second: [position, face, view, focus, zoom].
func send_state(state: Array) -> void:
	if active and _peer != null:
		_state.rpc(state)


@rpc("any_peer", "unreliable_ordered")
func _state(state: Array) -> void:
	var id := multiplayer.get_remote_sender_id()
	if is_host and players.has(id):
		saved[players[id]] = state
	robot_moved.emit(id, state)


## The time of day is everyone's: whoever turns it, it turns for all.
func send_hour(h: float) -> void:
	hour = h
	if active and _peer != null:
		_hour.rpc(h)


@rpc("any_peer", "unreliable_ordered")
func _hour(h: float) -> void:
	hour = h
	hour_set.emit(h)


