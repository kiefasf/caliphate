extends Node2D
## Builds the city screen: clock, map, people, camera, day/night tint and HUD.

const GameClock = preload("res://scripts/game_clock.gd")
const World = preload("res://scripts/world.gd")
const Npcs = preload("res://scripts/npcs.gd")
const CameraRig = preload("res://scripts/camera_rig.gd")
const Hud = preload("res://scripts/hud.gd")

var clock
var world
var npcs
var tint: CanvasModulate


func _ready() -> void:
	clock = GameClock.new()
	add_child(clock)

	world = World.new()
	add_child(world)
	world.generate(7)

	npcs = Npcs.new()
	npcs.setup(world, clock)
	add_child(npcs)

	var cam := CameraRig.new()
	cam.map_size = World.MAP_SIZE
	cam.view_margin = 0.0   # this older map has no scenery around it
	cam.position = World.CITY_CENTER
	add_child(cam)

	tint = CanvasModulate.new()
	add_child(tint)

	var hud := Hud.new()
	hud.clock = clock
	hud.npcs = npcs
	add_child(hud)


func _process(_delta: float) -> void:
	tint.color = clock.light_color()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_SPACE:
				clock.paused = not clock.paused
			KEY_1:
				clock.speed = 1.0
			KEY_2:
				clock.speed = 4.0
			KEY_3:
				clock.speed = 12.0
			KEY_R:
				world.generate(randi())
				npcs.setup(world, clock)
