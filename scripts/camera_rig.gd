extends Camera2D
## Pan with middle mouse drag (and left or right drag, where enabled) or WASD/arrows.
## Zoom with the mouse wheel toward the cursor. V switches between the tilted camera (looking
## across the field, the way a man on a rise would see it: Game Design 4.7.7) and straight down.

const PAN_SPEED := 900.0
const ZOOM_STEP := 1.2   # each wheel notch
## For now the camera stays close to the battle (the user's decision, 2026-12-05): no zooming
## out until the land where the battle is fought looks beautiful; then it is spread to the
## rest of the world. About 1.6 x 0.9 km on a 1600 x 900 screen at the furthest.
const CLOSE_ZOOM := 1.0
const CLOSE_START := 1.5   # where the camera starts
const CLOSE_MARGIN := 500.0   # metres past the field's edge the view may show
## How much the tilted camera squashes the ground top to bottom: 0.6 is looking down at
## about 37 degrees above the horizon (sin 37 = 0.6). 1 is straight down.
const TILTED := 0.6
const Settings = preload("res://scripts/settings.gd")
var tilt: float = TILTED if Settings.get_v("battle", "tilted") else 1.0   # (a setting, kept: Game Design 15)
## Turned round (180 degrees): the friend in a two-player battle looks south, from behind
## their own army (Game Design 14a). Panning and zooming follow the screen either way.
var turned := false:
	set(on):
		turned = on
		ignore_rotation = false
		rotation = PI if on else 0.0
signal view_changed

var map_size := Vector2(4000, 3000)
var min_zoom := 0.25
var max_zoom := 3.0
var start_zoom := 0.9
var right_drag_pans := true
var wheel_needs_ctrl := false   # set while something else uses the wheel (Ctrl+wheel still zooms)
var right_margin_px := 0.0     # screen pixels covered by a sidebar on the right
var view_margin := 1500.0      # metres of land past the field edge the view may show
var left_drag_pans := false    # click-and-drag with the left button moves the map
## True once the current left press has moved far enough to count as a drag, not a click.
## Others read it on release to tell a click (place, select) from a drag (pan).
var left_dragged := false
var _dragging := false
var _left_down := false
var _left_start := Vector2.ZERO
const DRAG_THRESHOLD := 6.0   # pixels
var _focus_tween: Tween


func _ready() -> void:
	_set_zoom(start_zoom)
	_clamp.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if _focus_tween != null and event is InputEventMouseButton and event.pressed:
		_focus_tween.kill()   # the player takes over
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		# Over the sidebar the wheel scrolls the sidebar and a press belongs to it, not the map.
		# (Releases still count, so a drag that ends over the sidebar stops properly.)
		if mb.pressed and over_sidebar(mb.position):
			return
		var wheel_ok := mb.ctrl_pressed or not wheel_needs_ctrl
		if wheel_ok and mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_at(ZOOM_STEP, mb.position)
		elif wheel_ok and mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_at(1.0 / ZOOM_STEP, mb.position)
		elif mb.button_index == MOUSE_BUTTON_MIDDLE or (right_drag_pans and mb.button_index == MOUSE_BUTTON_RIGHT):
			_dragging = mb.pressed
		elif left_drag_pans and mb.button_index == MOUSE_BUTTON_LEFT:
			_left_down = mb.pressed
			if mb.pressed:
				_left_start = mb.position
				left_dragged = false
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _left_down and not left_dragged and mm.position.distance_to(_left_start) > DRAG_THRESHOLD:
			left_dragged = true
			position -= (mm.position - _left_start) / zoom * _turn()   # catch up the first few pixels
			_clamp()
		elif _dragging or (_left_down and left_dragged):
			position -= mm.relative / zoom * _turn()
			_clamp()


func _process(delta: float) -> void:
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return  # typing a number in a box
	if Engine.has_meta("book_open"):
		return  # the guidebook is open: its keys turn its pages
	if Input.is_key_pressed(KEY_CTRL):
		return  # Ctrl+A and similar shortcuts shouldn't move the camera
	var dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		dir.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		dir.x += 1
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		dir.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		dir.y += 1
	if dir != Vector2.ZERO:
		if _focus_tween != null:
			_focus_tween.kill()
		position += dir.normalized() * PAN_SPEED * delta / zoom * _turn()
		_clamp()


## True if a screen position is on the sidebar (the right_margin_px strip on the right).
func over_sidebar(screen_pos: Vector2) -> bool:
	return right_margin_px > 0.0 and screen_pos.x >= get_viewport_rect().size.x - right_margin_px


## Keeps the world point under the cursor in place while zooming.
func _zoom_at(factor: float, screen_pos: Vector2) -> void:
	var half := get_viewport_rect().size / 2.0
	var old_z := zoom.x
	var new_z := clampf(old_z * factor, _fit_zoom(), max_zoom)
	var before := position + (screen_pos - half) / Vector2(old_z, old_z * tilt)
	var after := position + (screen_pos - half) / Vector2(new_z, new_z * tilt)
	_set_zoom(new_z)
	position += (before - after) * _turn()
	_clamp()


## Keeps the view on the land: it may look past the edge of the field into the
## scenery around it, by up to view_margin metres, but never beyond.
func _clamp() -> void:
	var z := maxf(zoom.x, _fit_zoom())
	_set_zoom(z)
	var half := get_viewport_rect().size / Vector2(z, z * tilt) / 2.0
	var lo := half - Vector2(view_margin, view_margin)
	var hi := map_size + Vector2(view_margin, view_margin) - half + Vector2(right_margin_px / z, 0)
	position.x = clampf(position.x, lo.x, hi.x) if lo.x < hi.x else (lo.x + hi.x) / 2.0
	position.y = clampf(position.y, lo.y, hi.y) if lo.y < hi.y else (lo.y + hi.y) / 2.0


## The furthest out the camera may zoom: the screen never shows more than the land there is.
func _fit_zoom() -> float:
	var screen := get_viewport_rect().size
	var land := map_size + Vector2(view_margin, view_margin) * 2.0
	return maxf(min_zoom, maxf(screen.x / land.x, screen.y / (land.y * tilt)))


## Glides the camera to show the given area of the map (e.g. the whole army), in the part
## of the screen not covered by the sidebar. Never zooms in closer than max_z.
func focus_on(area: Rect2, max_z := 1.5, seconds := 0.6) -> void:
	var screen := get_viewport_rect().size - Vector2(right_margin_px, 0)
	var padded := area.grow(maxf(area.size.x, area.size.y) * 0.15 + 60.0)
	var z := minf(screen.x / padded.size.x, screen.y / (padded.size.y * tilt))
	z = clampf(z, _fit_zoom(), minf(max_z, max_zoom))
	# the free part of the screen is left of the sidebar, so the camera sits a little right
	var target := area.get_center() + Vector2(right_margin_px / 2.0 / z, 0)
	if _focus_tween != null:
		_focus_tween.kill()
	_focus_tween = create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_focus_tween.tween_property(self, "zoom", Vector2(z, z * tilt), seconds)
	_focus_tween.tween_property(self, "position", target, seconds)
	_focus_tween.chain().tween_callback(_clamp)


func _set_zoom(z: float) -> void:
	zoom = Vector2(z, z * tilt)


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo and k.keycode == KEY_V and not k.ctrl_pressed:
		set_tilted(tilt == 1.0)


## Tilts the camera (or straightens it), keeping the same point in the middle of the screen.
func set_tilted(on: bool) -> void:
	tilt = TILTED if on else 1.0
	Settings.put("battle", "tilted", on)
	_set_zoom(zoom.x)
	_clamp()
	view_changed.emit()


## -1 when turned round (screen movements go the other way on the map), else 1.
func _turn() -> float:
	return -1.0 if turned else 1.0
