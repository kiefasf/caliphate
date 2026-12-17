extends Node3D
## Walk or fly through a generated painted world (style test, 17 Dec 2026). Everything is made from the seed by
## the generator; nothing is placed by hand.
## Mouse: look. W A S D: move. Shift: faster. Tab: switch walking on the ground / free camera.
## Free camera: Space up, C down, mouse wheel changes speed. N: a new world. Esc: free the mouse (click to look
## again). F11: full screen.

const Grassland = preload("res://scripts/paint/grassland.gd")

static var world_seed := 1

var land: Node3D
var cam: Camera3D
var help: Label
var fps_label: Label
var fps_time := 0.0
var fps_frames := 0
var walking := true
var yaw := 0.0
var pitch := 0.0
var fly_speed := 40.0
var grass_centre := Vector2(1e9, 1e9)
var ready_to_move := false


func _ready() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	help = Label.new()
	help.position = Vector2(16, 12)
	help.add_theme_font_size_override("font_size", 18)
	help.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	help.add_theme_constant_override("outline_size", 6)
	help.text = "Painting the world (seed %d)..." % world_seed
	var ui := CanvasLayer.new()
	ui.add_child(help)
	# the frame rate, always on screen, top right: frames counted over each half second, and the slowest frame
	fps_label = Label.new()
	fps_label.anchor_left = 1.0
	fps_label.anchor_right = 1.0
	fps_label.offset_left = -260.0
	fps_label.offset_right = -16.0
	fps_label.offset_top = 12.0
	fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	fps_label.add_theme_font_size_override("font_size", 22)
	fps_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	fps_label.add_theme_constant_override("outline_size", 6)
	ui.add_child(fps_label)
	add_child(ui)
	cam = Camera3D.new()
	cam.far = 30000.0
	cam.fov = 60.0
	add_child(cam)
	cam.current = true
	await get_tree().process_frame
	await get_tree().process_frame
	land = Grassland.new()
	add_child(land)
	await land.paint(world_seed)
	var counts: Dictionary = land.scatter(4000.0, Vector2(600, 330))
	# start on foot beside the grove nearest the middle, looking at it
	var groves: Array = counts["groves"]
	var grove: Vector2 = groves[0]
	for g in groves:
		if g.length() < grove.length():
			grove = g
	var spot := grove + Vector2(0, 60)
	cam.position = Vector3(spot.x, land.height_at(spot) + 1.7, spot.y)
	yaw = 0.0
	pitch = 0.05
	_update_grass(true)
	help.text = "Mouse: look    W A S D: move    Shift: faster    Tab: walk / free camera\n" \
		+ "Free camera: Space up, C down, wheel: speed    N: new world    Esc: free the mouse    F11: full screen    V: vsync\n" \
		+ "Seed %d   (H: hide this)" % world_seed
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	ready_to_move = true


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw -= event.relative.x * 0.0025
		pitch = clampf(pitch - event.relative.y * 0.0025, -1.5, 1.5)
	elif event is InputEventMouseButton and event.pressed:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and event.button_index == MOUSE_BUTTON_LEFT:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			fly_speed = minf(fly_speed * 1.25, 2000.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			fly_speed = maxf(fly_speed / 1.25, 2.0)
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_TAB:
				walking = not walking
				if not walking:
					cam.position.y += 20.0
			KEY_ESCAPE:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			KEY_V:
				var on := DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED
				DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED if on else DisplayServer.VSYNC_ENABLED)
			KEY_H:
				help.visible = not help.visible
			KEY_F11:
				var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)
			KEY_N:
				if ready_to_move:
					world_seed += 1
					get_tree().reload_current_scene()


func _process(delta: float) -> void:
	fps_frames += 1
	fps_time += delta
	if fps_time >= 0.5:
		var f := fps_frames / fps_time
		fps_label.text = "%d fps" % roundi(f)
		fps_label.add_theme_color_override("font_color", Color(0.6, 1.0, 0.6) if f >= 200.0 else (Color(1.0, 0.9, 0.4) if f >= 120.0 else Color(1.0, 0.5, 0.4)))
		fps_frames = 0
		fps_time = 0.0
	cam.rotation = Vector3(pitch, yaw, 0.0)
	if not ready_to_move:
		return
	var input := Vector3.ZERO
	if Input.is_key_pressed(KEY_W):
		input.z -= 1.0
	if Input.is_key_pressed(KEY_S):
		input.z += 1.0
	if Input.is_key_pressed(KEY_A):
		input.x -= 1.0
	if Input.is_key_pressed(KEY_D):
		input.x += 1.0
	var fast := Input.is_key_pressed(KEY_SHIFT)
	if walking:
		# on foot: a walk, a run with Shift; the eye stays 1.7 m above the ground
		var flat := Basis(Vector3.UP, yaw)
		var move := flat * input.normalized() * (6.5 if fast else 1.6)
		cam.position += move * delta
		var p := Vector2(cam.position.x, cam.position.z)
		cam.position.y = lerpf(cam.position.y, land.height_at(p) + 1.7, minf(1.0, delta * 12.0))
	else:
		if Input.is_key_pressed(KEY_SPACE):
			input.y += 1.0
		if Input.is_key_pressed(KEY_C):
			input.y -= 1.0
		var move := cam.global_transform.basis * Vector3(input.x, 0.0, input.z)
		move.y += input.y
		cam.position += move.normalized() * fly_speed * (5.0 if fast else 1.0) * delta if move.length() > 0.0 else Vector3.ZERO
		var p := Vector2(cam.position.x, cam.position.z)
		cam.position.y = maxf(cam.position.y, land.height_at(p) + 1.0)
	_update_grass(false)


## The near grass is grown round the eye, and grown again once the eye has gone 40 m from where it was grown.
func _update_grass(force: bool) -> void:
	var p := Vector2(cam.position.x, cam.position.z)
	var above: float = cam.position.y - land.height_at(p)
	if force or (above < 250.0 and p.distance_to(grass_centre) > 40.0):
		grass_centre = p
		land.grass_at(p)
