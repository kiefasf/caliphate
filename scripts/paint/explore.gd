extends Node3D
## Explore a generated painted world (style test, 17 Dec 2026). The two views the game is played in, made to work
## exactly as the battle's camera does (scripts/camera_rig.gd, battle_main.gd): looking straight down, or tilted so
## the ground is squashed to 0.6 top to bottom (about 37 degrees), with no perspective, north up. The wheel zooms
## by 1.2 a notch toward the cursor, from 1 to 50 pixels a metre; W A S D (or the arrows) pan 900 screen pixels a
## second; the middle mouse (or right) drags the map; V switches straight down and tilted; the view keeps to the
## battlefield (8 x 5 km) and 500 m past its edge. It opens tilted, close in (24 pixels a metre), as a battle does.
## Besides those: the rolling robot, from behind (3) and through its eyes (4); the camera glides between them all.
## 1 straight down   2 tilted   V switch   3 third person   4 first person   5 free camera   Tab: the next one
## Robot views: W A S D roll, Shift faster, the mouse looks, the wheel nearer / farther.
## Free camera: W A S D fly, Space / C up and down, Shift faster, the mouse looks, the wheel sets the speed.
## T / R (held): the time of day forward / back, an hour a second. (New worlds are made in the menu, each saved.) Esc: the pause menu (back to the world, or save and leave).
## The robot is yours to move from every view but the free camera: from above, click where it should roll to.
## With a friend (scripts/paint/session.gd) each has their own robot and their own camera.
## F11: full screen. H: hide the help.

const Grassland = preload("res://scripts/paint/grassland.gd")
const Robot = preload("res://scripts/paint/robot.gd")

enum View { DOWN, TILTED, BEHIND, EYES, FREE }
const NAMES := ["straight down", "tilted", "third person (behind the robot)", "first person (the robot's eyes)", "free camera"]

# the game's camera (camera_rig.gd, battle_main.gd, deploy_main.gd), copied
const PAN_SPEED := 900.0            # screen pixels a second
const ZOOM_STEP := 1.2              # each wheel notch
const TILTED := 0.6                 # how much the tilted view squashes the ground top to bottom
const MIN_ZOOM := 1.0               # pixels a metre at the farthest (CLOSE_ZOOM: no zooming further out yet)
const MAX_ZOOM := 50.0              # pixels a metre at the nearest: each man a piece you can see
const OPEN_ZOOM := 24.0             # the battle opens close in
const FIELD := Vector2(8000, 5000)  # the battlefield, its middle at the world's middle here
const MARGIN := 500.0               # metres past the field's edge the view may show
const GLIDE := 1.1                  # s: the camera's glide from one view to the next

var world_seed := 1
var goal := Vector2.INF              # from above: where the robot rolls to (clicked)
var others := {}                   # a friend's robot by their connection: [robot, position wanted, face wanted]
var _send_t := 0.0
var pause: Control                  # Esc: the pause menu
var _shadow_size := 0
var groves: Array = []              # where the groves stand (for the tests)
var flat_shadow := DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS   # the sun's shadow in the views from above
var _hour_sent_t := 0.0

var land: Node3D
var robot: Node3D
var cam: Camera3D
var help: Label
var fps_label: Label
var fps_time := 0.0
var fps_frames := 0
var view := View.TILTED
var zoom := OPEN_ZOOM               # the views from above: pixels a metre
var focus := Vector2.ZERO           # the views from above: the ground in the middle of the screen (x, z)
var dragging := false
var yaw := 0.0                      # the robot views
var pitch := -0.25
var behind := 6.0
var free_pos := Vector3.ZERO      # the free camera
var free_speed := 25.0
var velocity := Vector3.ZERO
var glide_from := Transform3D()
var glide_t := 1.0
var glide_ortho := false            # the glide ends in a view from above (it turns flat when it arrives)
var grass_centre := Vector2(1e9, 1e9)
var ready_to_move := false
var hour := 8.0                    # the time of day: the morning, the sun about 35 degrees up
var _shown_hour := -1


func _ready() -> void:
	world_seed = World.world_seed
	hour = World.hour
	World.robot_moved.connect(_other_moved)
	World.player_left.connect(_other_left)
	World.hour_set.connect(_hour_from_friend)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	help = Label.new()
	help.position = Vector2(16, 12)
	help.add_theme_font_size_override("font_size", 18)
	help.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	help.add_theme_constant_override("outline_size", 6)
	help.text = "Painting the world (seed %d)..." % world_seed
	var ui := CanvasLayer.new()
	ui.add_child(help)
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
	_make_pause(ui)
	cam = Camera3D.new()
	cam.far = 30000.0
	cam.fov = 50.0
	add_child(cam)
	cam.current = true
	await get_tree().process_frame
	await get_tree().process_frame
	land = Grassland.new()
	add_child(land)
	await land.paint(world_seed)
	var counts: Dictionary = land.scatter(4000.0, Vector2(600, 330))
	land.set_hour(hour)
	# the robot starts beside the grove nearest the middle
	var groves: Array = counts["groves"]
	self.groves = groves
	var grove: Vector2 = groves[0]
	for g in groves:
		if g.length() < grove.length():
			grove = g
	var spot := grove + Vector2(0, 40)
	robot = Robot.new()
	add_child(robot)
	robot.position = Vector3(spot.x, land.height_at(spot), spot.y)
	# the view opens as a battle does: tilted, close in, on the middle of the field; or as it was left (the save)
	focus = Vector2.ZERO
	var was: Array = World.me_saved if World.me_saved is Array else []
	if was.size() >= 5:
		robot.position = was[0]
		robot.head.rotation.y = was[1]
		yaw = was[1]
		view = was[2] if int(was[2]) != View.FREE else View.TILTED
		focus = was[3]
		zoom = was[4]
		if not _is_above(view):
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_clamp()
	_apply_projection(_is_above(view))
	cam.global_transform = _target()
	_update_grass(true)
	_write_help()
	ready_to_move = true


func _write_help() -> void:
	var above := _is_above(view)
	help.text = "View: %s      1 straight down   2 tilted   V switch   3 third person   4 first person   5 free   (Tab: next)\n" % NAMES[view] \
		+ ("W A S D / arrows: move   Middle or right drag: move   Wheel: zoom (%.1f px a metre)   Click: send the robot there\n" % zoom if above else \
		"W A S D: fly   Space / C: up / down   Shift: faster   Mouse: look   Wheel: speed (%.0f m/s)\n" % free_speed if view == View.FREE else \
		"W A S D: roll   Shift: faster   Mouse: look   Wheel: nearer / farther\n") \
		+ "T / R (hold): time of day   %02d:%02d   F11: full screen   Esc: menu   Seed %d   (H: hide this)" % [int(hour), int(fmod(hour, 1.0) * 60.0), world_seed] \
		+ _friends_line()


func _is_above(v: int) -> bool:
	return v == View.DOWN or v == View.TILTED


func _set_view(v: int) -> void:
	if v == view or not ready_to_move:
		return
	var from_above := _is_above(view)
	var to_above := _is_above(v)
	if from_above and not to_above:
		# down to the robot, wherever it is: the camera glides to it
		yaw = robot.head.rotation.y
		goal = Vector2.INF
		pitch = -0.25
		# the glide starts from a lens that frames the same ground, so nothing jumps when the flat view goes
		_to_perspective_framing()
	elif to_above and not from_above:
		var at: Vector3 = cam.global_position if view == View.FREE else robot.position
		focus = Vector2(at.x, at.z)
	if v == View.FREE:
		# the free camera starts where the camera is, looking the same way
		free_pos = cam.global_position
		var e := cam.global_basis.get_euler()
		yaw = e.y
		pitch = clampf(e.x, -1.5, 1.5)
	glide_from = cam.global_transform
	glide_t = 0.0
	glide_ortho = to_above
	view = v
	if to_above:
		_clamp()
	if to_above and from_above:
		# straight down to tilted and back: the game switches at once, keeping the middle of the screen
		glide_t = 1.0
		_apply_projection(true)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if to_above else Input.MOUSE_MODE_CAPTURED
	_write_help()


## The flat (orthographic) view the game uses, or the ordinary lens. The flat view shows the screen's height in
## metres at this zoom: screen pixels / pixels a metre, measured square to the line of sight, so the tilted view
## squashes the ground to 0.6 just as the game's does.
func _apply_projection(flat: bool) -> void:
	if flat:
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.size = get_viewport().get_visible_rect().size.y / zoom
		cam.near = 1.0
	else:
		cam.projection = Camera3D.PROJECTION_PERSPECTIVE
		cam.near = 0.05


## From the flat view to the lens without a jump: the lens is put back along the same line, as far as makes the
## ground in the middle the same size on the screen.
func _to_perspective_framing() -> void:
	var size := cam.size
	var xf := cam.global_transform
	var mid := Vector3(focus.x, land.height_at(focus) as float, focus.y)
	var d := size * 0.5 / tan(deg_to_rad(cam.fov * 0.5))
	_apply_projection(false)
	cam.global_transform = Transform3D(xf.basis, mid + xf.basis.z * d)


func _unhandled_input(event: InputEvent) -> void:
	if not ready_to_move:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		_show_pause(not pause.visible)
		get_viewport().set_input_as_handled()
		return
	if pause.visible:
		return
	var above := _is_above(view)
	if event is InputEventMouseMotion:
		if above and dragging:
			# the map follows the hand, as in the game
			focus -= event.relative / Vector2(zoom, zoom * _tilt())
			_clamp()
		elif not above and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			yaw -= event.relative.x * 0.0025
			pitch = clampf(pitch - event.relative.y * 0.0025, -1.3, 1.2)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if above:
			if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				_zoom_at(ZOOM_STEP, mb.position)
			elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_zoom_at(1.0 / ZOOM_STEP, mb.position)
			elif mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				goal = _ground_under(mb.position)
			elif mb.button_index in [MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_RIGHT]:
				dragging = mb.pressed
		elif mb.pressed:
			if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and mb.button_index == MOUSE_BUTTON_LEFT:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			elif mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
				var up_w := mb.button_index == MOUSE_BUTTON_WHEEL_UP
				if view == View.FREE:
					free_speed = clampf(free_speed * (1.25 if up_w else 0.8), 2.0, 2000.0)
					_write_help()
				else:
					behind = clampf(behind * (0.85 if up_w else 1.0 / 0.85), 2.5, 40.0)
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1:
				_set_view(View.DOWN)
			KEY_2:
				_set_view(View.TILTED)
			KEY_V:
				if above:
					_set_view(View.TILTED if view == View.DOWN else View.DOWN)
			KEY_3:
				_set_view(View.BEHIND)
			KEY_4:
				_set_view(View.EYES)
			KEY_5:
				_set_view(View.FREE)
			KEY_TAB:
				_set_view((view + 1) % 5)
			KEY_H:
				help.visible = not help.visible
			KEY_F11:
				var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)
			KEY_M:
				_show_pause(true)


func _tilt() -> float:
	return TILTED if view == View.TILTED else 1.0


## As the game: the ground under the cursor stays under it while zooming.
func _zoom_at(factor: float, screen_pos: Vector2) -> void:
	var half := get_viewport().get_visible_rect().size / 2.0
	var old_z := zoom
	var new_z := clampf(old_z * factor, _fit_zoom(), MAX_ZOOM)
	var before := focus + (screen_pos - half) / Vector2(old_z, old_z * _tilt())
	var after := focus + (screen_pos - half) / Vector2(new_z, new_z * _tilt())
	zoom = new_z
	focus += before - after
	_clamp()
	_apply_projection(true)
	_write_help()


## As the game: the view may look past the field's edge by MARGIN, never beyond.
func _fit_zoom() -> float:
	var screen := get_viewport().get_visible_rect().size
	var shown := FIELD + Vector2(MARGIN, MARGIN) * 2.0
	return maxf(MIN_ZOOM, maxf(screen.x / shown.x, screen.y / (shown.y * _tilt())))


func _clamp() -> void:
	zoom = maxf(zoom, _fit_zoom())
	var half := get_viewport().get_visible_rect().size / Vector2(zoom, zoom * _tilt()) / 2.0
	var lo := -FIELD * 0.5 - Vector2(MARGIN, MARGIN) + half
	var hi := FIELD * 0.5 + Vector2(MARGIN, MARGIN) - half
	focus.x = clampf(focus.x, lo.x, hi.x) if lo.x < hi.x else (lo.x + hi.x) / 2.0
	focus.y = clampf(focus.y, lo.y, hi.y) if lo.y < hi.y else (lo.y + hi.y) / 2.0


func _process(delta: float) -> void:
	fps_frames += 1
	fps_time += delta
	if fps_time >= 0.5:
		var f := fps_frames / fps_time
		fps_label.text = "%d fps" % roundi(f)
		fps_label.add_theme_color_override("font_color", Color(0.6, 1.0, 0.6) if f >= 250.0 else (Color(1.0, 0.9, 0.4) if f >= 150.0 else Color(1.0, 0.5, 0.4)))
		fps_frames = 0
		fps_time = 0.0
	if not ready_to_move:
		return
	if pause.visible:
		_roll_robot(Vector3.ZERO, delta)
		_move_others(delta)
		return
	var dh := (1.0 if Input.is_key_pressed(KEY_T) else 0.0) - (1.0 if Input.is_key_pressed(KEY_R) else 0.0)
	if dh != 0.0:
		hour = fposmod(hour + dh * delta, 24.0)
		land.set_hour(hour)
		_hour_sent_t += delta
		if _hour_sent_t >= 0.1:
			_hour_sent_t = 0.0
			World.send_hour(hour)
		if int(hour * 4.0) != _shown_hour:
			_shown_hour = int(hour * 4.0)
			_write_help()
	var dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		dir.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		dir.x += 1
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		dir.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		dir.y += 1
	if _is_above(view):
		# as the game: 900 screen pixels a second, whatever the zoom
		if dir != Vector2.ZERO:
			focus += dir.normalized() * PAN_SPEED * delta / zoom
			_clamp()
		# the robot rolls to where it was sent, slowing as it comes
		var want := Vector3.ZERO
		if goal != Vector2.INF:
			var to := goal - Vector2(robot.position.x, robot.position.z)
			if to.length() < 0.3:
				goal = Vector2.INF
			else:
				var sp := minf(9.0 if Input.is_key_pressed(KEY_SHIFT) else 6.0, to.length() * 2.0)
				want = Vector3(to.x, 0.0, to.y).normalized() * sp
		_roll_robot(want, delta)
	elif view == View.FREE:
		# the free camera flies where it looks; it never goes below the ground
		var look := Basis.from_euler(Vector3(pitch, yaw, 0.0))
		var mv := look * Vector3(dir.x, 0.0, dir.y)
		if Input.is_key_pressed(KEY_SPACE):
			mv.y += 1.0
		if Input.is_key_pressed(KEY_C):
			mv.y -= 1.0
		if mv.length() > 1.0:
			mv = mv.normalized()
		free_pos += mv * free_speed * (4.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0) * delta
		free_pos.y = maxf(free_pos.y, land.height_at(Vector2(free_pos.x, free_pos.z)) + 0.5)
		_roll_robot(Vector3.ZERO, delta)
	else:
		var fast := Input.is_key_pressed(KEY_SHIFT)
		var d3 := Basis(Vector3.UP, yaw) * Vector3(dir.x, 0.0, dir.y)
		if d3.length() > 1.0:
			d3 = d3.normalized()
		_roll_robot(d3 * (9.0 if fast else 4.0), delta)
	if glide_t < 1.0:
		glide_t = minf(1.0, glide_t + delta / GLIDE)
		var s := smoothstep(0.0, 1.0, glide_t)
		# toward a view from above: the lens glides to the place that frames the same ground, then turns flat
		var target := _lens_target() if glide_ortho else _target()
		cam.global_transform = glide_from.interpolate_with(target, s)
		if glide_t >= 1.0 and glide_ortho:
			_apply_projection(true)
			cam.global_transform = _target()
	else:
		cam.global_transform = _target()
	robot.show_head(not (view == View.EYES and glide_t >= 0.7))
	_move_others(delta)
	_send_t += delta
	if _send_t >= 0.05:
		_send_t = 0.0
		World.send_state(my_state())
	_follow_view()
	_update_grass(false)


## The views from above have no perspective, so the camera's distance does not change the picture; it is kept just
## above the highest ground in view (so nothing is cut off), and close, so the trees in view are drawn in full.
## The land's shadows, mist and air are set to reach over what the screen shows.
func _follow_view() -> void:
	var screen := get_viewport().get_visible_rect().size
	# the sun's shadow picture: 4096 from above (each crown's shadow on open ground stays its own shape), 2048 among
	# the trees, where the shade is soft and the big picture cost 4.6 ms of a 12 ms frame for no difference seen
	# (17 Dec 2026, tested side by side in the thickest wood)
	var want := 4096 if _is_above(view) and glide_t >= 1.0 else 2048
	if want != _shadow_size and OS.get_environment("SHADOWSIZE") == "":
		_shadow_size = want
		RenderingServer.directional_shadow_atlas_set_size(want, true)
	if _is_above(view) and glide_t >= 1.0:
		var mid := Vector3(focus.x, land.height_at(focus), focus.y)
		land.look_point = mid
		var span := (screen / zoom).length()     # metres across the screen, corner to corner
		land.sun.directional_shadow_mode = flat_shadow
		land.sun.directional_shadow_max_distance = _clear_height() + span * 0.75
		land.shadow_reach = land.sun.directional_shadow_max_distance * 1.2
		land.env.volumetric_fog_length = maxf(800.0, _clear_height() + span)
	else:
		land.look_point = Vector3.INF
		land.sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		land.sun.directional_shadow_max_distance = 120.0
		land.shadow_reach = 190.0
		land.env.volumetric_fog_length = 800.0


## How far back along its line the flat camera sits: past the highest ground within the screen, and some.
func _clear_height() -> float:
	var half := get_viewport().get_visible_rect().size / Vector2(zoom, zoom * _tilt()) / 2.0
	var top := -INF
	for i in 5:
		for j in 5:
			var p := focus + Vector2(lerpf(-half.x, half.x, i / 4.0), lerpf(-half.y, half.y, j / 4.0))
			top = maxf(top, land.height_at(p) as float)
	var rise: float = top - land.height_at(focus) + 60.0
	if view == View.DOWN:
		return maxf(80.0, rise)
	# tilted, the bottom of the screen looks from below the middle: its sight lines start half the screen's
	# height lower down the camera's up (which climbs 0.8 a metre), and must start above the ground too
	var screen_h := get_viewport().get_visible_rect().size.y / zoom
	return maxf(80.0, (rise + screen_h * 0.5 * 0.8) / TILTED)


## Where the camera is for the view now.
func _target() -> Transform3D:
	var xf := Transform3D()
	match view:
		View.DOWN, View.TILTED:
			# north up, as the game; tilted, the view looks north across the field at about 37 degrees
			var pitch_down := PI / 2 - 0.0001 if view == View.DOWN else asin(TILTED)
			xf.basis = Basis.from_euler(Vector3(-pitch_down, 0.0, 0.0))
			var mid := Vector3(focus.x, land.height_at(focus), focus.y)
			xf.origin = mid + xf.basis.z * _clear_height()
		View.BEHIND:
			var at: Vector3 = robot.position + Vector3.UP * 1.2
			xf.basis = Basis.from_euler(Vector3(pitch, yaw, 0.0))
			xf.origin = at + xf.basis.z * behind
			var g: float = land.height_at(Vector2(xf.origin.x, xf.origin.z)) + 0.6
			xf.origin.y = maxf(xf.origin.y, g)
		View.EYES:
			xf.basis = Basis.from_euler(Vector3(pitch, yaw, 0.0))
			var fwd := Basis(Vector3.UP, yaw) * Vector3.FORWARD
			xf.origin = robot.position + Vector3.UP * Robot.EYE_HEIGHT + fwd * 0.42
		View.FREE:
			xf.basis = Basis.from_euler(Vector3(pitch, yaw, 0.0))
			xf.origin = free_pos
	return xf


## For the glide into a view from above: where an ordinary lens would show the same ground the same size.
func _lens_target() -> Transform3D:
	var xf := _target()
	var mid := Vector3(focus.x, land.height_at(focus) as float, focus.y)
	var size := get_viewport().get_visible_rect().size.y / zoom
	var d := size * 0.5 / tan(deg_to_rad(cam.fov * 0.5))
	return Transform3D(xf.basis, mid + xf.basis.z * d)


## The robot rolls toward the wanted speed, its ball turning as it goes, its head turning to face its way.
func _roll_robot(want: Vector3, delta: float) -> void:
	velocity = velocity.move_toward(want, delta * 10.0)
	var before: Vector3 = robot.position
	var p := Vector2(before.x + velocity.x * delta, before.z + velocity.z * delta)
	robot.position = Vector3(p.x, land.height_at(p), p.y)
	robot.roll(robot.position - before)
	var face := yaw
	if (view == View.BEHIND or _is_above(view)) and velocity.length() > 0.3:
		face = atan2(-velocity.x, -velocity.z)
	robot.head.rotation.y = lerp_angle(robot.head.rotation.y, face, minf(1.0, delta * 8.0))
	var lean := clampf((want - velocity).length() * 0.02, 0.0, 0.12)
	robot.head.rotation.x = lerpf(robot.head.rotation.x, -lean, minf(1.0, delta * 6.0))


## The near grass is grown round what is looked at, and grown again once that has moved 40 m.
func _update_grass(force: bool) -> void:
	var p: Vector2 = focus if _is_above(view) else Vector2(robot.position.x, robot.position.z)
	if force or p.distance_to(grass_centre) > 40.0:
		grass_centre = p
		land.grass_at(p)


## The help's last line with a friend: who is in, and (hosting) the address the friend joins at.
func _friends_line() -> String:
	if not World.active:
		return ""
	if World.is_host:
		var at: Array = World.my_addresses()
		return "\nHosting: your friend joins at %s   (%d in)" % [at[0] if not at.is_empty() else "?", others.size() + 1]
	return "\nPlaying in your friend's world   (%d in)" % (others.size() + 1)


## What the save and the friend need of me: [where my robot is, which way it faces, my view, where it looks, zoom].
func my_state() -> Array:
	return [robot.position, robot.head.rotation.y, view, focus, zoom]


func _hour_from_friend(h: float) -> void:
	hour = h
	if land != null:
		land.set_hour(h)


## A friend's robot moved: it is made the first time, then follows smoothly.
func _other_moved(id: int, state: Array) -> void:
	if not ready_to_move or state.size() < 2:
		return
	if not others.has(id):
		var r := Robot.new()
		add_child(r)
		r.position = state[0]
		others[id] = [r, state[0], state[1]]
		_write_help()
	others[id][1] = state[0]
	others[id][2] = state[1]


func _other_left(id: int) -> void:
	if others.has(id):
		others[id][0].queue_free()
		others.erase(id)
		_write_help()


func _move_others(delta: float) -> void:
	for id in others:
		var r: Node3D = others[id][0]
		var before: Vector3 = r.position
		var to: Vector3 = others[id][1]
		r.position = before.lerp(to, minf(1.0, delta * 12.0)) if before.distance_to(to) < 30.0 else to
		var p := Vector2(r.position.x, r.position.z)
		r.position.y = land.height_at(p)
		r.roll(r.position - before)
		r.head.rotation.y = lerp_angle(r.head.rotation.y, others[id][2], minf(1.0, delta * 10.0))


## The ground under a point of the screen: along the camera's line through it until it meets the land.
func _ground_under(screen_pos: Vector2) -> Vector2:
	var o := cam.project_ray_origin(screen_pos)
	var n := cam.project_ray_normal(screen_pos)
	var lo := 0.0
	var hi := -1.0
	var t := 0.0
	while t < 30000.0:
		var q := o + n * t
		if q.y <= land.height_at(Vector2(q.x, q.z)):
			hi = t
			break
		lo = t
		t += 4.0
	if hi < 0.0:
		return Vector2.INF
	for i in 14:
		var m := (lo + hi) * 0.5
		var q := o + n * m
		if q.y <= land.height_at(Vector2(q.x, q.z)):
			hi = m
		else:
			lo = m
	var g := o + n * hi
	return Vector2(g.x, g.z)


## Esc: the pause menu. With a friend the world goes on (it is theirs too); the robot waits.
func _make_pause(ui: CanvasLayer) -> void:
	pause = CenterContainer.new()
	pause.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause.visible = false
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(dim)
	dim.visible = false
	pause.set_meta("dim", dim)
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(380, 0)
	col.add_theme_constant_override("separation", 10)
	pause.add_child(col)
	for b in [["Back to the world", func(): _show_pause(false)],
			["Save and go to the menu", func(): World.leave_to_menu()],
			["Save and quit", func():
				World.stop()
				get_tree().quit()]]:
		var btn := Button.new()
		btn.text = b[0]
		btn.add_theme_font_size_override("font_size", 22)
		btn.pressed.connect(b[1])
		col.add_child(btn)
	ui.add_child(pause)


func _show_pause(on: bool) -> void:
	pause.visible = on
	pause.get_meta("dim").visible = on
	dragging = false
	if on:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		World.save()
	elif not _is_above(view):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
