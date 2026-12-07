extends CanvasLayer
## The minimap (Game Design 4.8.4): the whole field in a corner, painted once from the land
## (hills lighter, the river and its fords, both camps), every group a mark in its side's
## colour (enemy groups only where the sight rules show them), and a frame for what the
## camera sees. Click or drag on it to move the camera there.

const W := 300.0
const MARGIN := 12.0

var battle
var cam: Camera2D
var camps: Array = []   # the ground each army's camp covers (Rect2)
var _map: Control
var _tex: ImageTexture
var _area := Rect2()
var _drag := false


func _ready() -> void:
	_area = Rect2(Vector2.ZERO, battle.field.SIZE)
	var h := W * _area.size.y / _area.size.x
	_map = Control.new()
	_map.size = Vector2(W, h)
	_map.mouse_filter = Control.MOUSE_FILTER_STOP
	_map.draw.connect(_draw_map)
	_map.gui_input.connect(_on_input)
	add_child(_map)
	_make_flip()
	_paint()
	_place()
	get_viewport().size_changed.connect(_place)


func _place() -> void:
	var vp := get_viewport().get_visible_rect().size
	_map.position = Vector2(vp.x - _map.size.x - MARGIN, MARGIN)
	_flip.position = Vector2(_map.position.x, MARGIN + _map.size.y + 8.0)


## The land, once: dry grass, lighter on the hills, the river murky green-brown.
func _paint() -> void:
	var f = battle.field
	var iw := int(W)
	var ih := int(_map.size.y)
	var img := Image.create(iw, ih, false, Image.FORMAT_RGB8)
	var grass := Color(0.47, 0.45, 0.27)
	var high := Color(0.66, 0.60, 0.40)
	for y in ih:
		for x in iw:
			var p := _area.position + Vector2((x + 0.5) / iw * _area.size.x, (y + 0.5) / ih * _area.size.y)
			var c := grass.lerp(high, clampf(f.height_at(p) / 50.0, 0.0, 1.0))
			c = c.darkened(0.06 * sin(p.x * 0.004) * sin(p.y * 0.005))
			var w: String = f.water_at(p)
			if w == "deep":
				c = Color(0.24, 0.31, 0.28)
			elif w == "ford":
				c = Color(0.42, 0.44, 0.34)
			elif w == "bank":
				c = Color(0.30, 0.26, 0.18)
			img.set_pixel(x, y, c)
	_tex = ImageTexture.create_from_image(img)


func _to_map(p: Vector2) -> Vector2:
	var m := (p - _area.position) / _area.size * _map.size
	return _map.size - m if battle._flip() < 0.0 else m   # the friend's map turned round with their view


func _to_world(m: Vector2) -> Vector2:
	if battle._flip() < 0.0:
		m = _map.size - m
	return _area.position + m / _map.size * _area.size


func _process(_delta: float) -> void:
	_map.queue_redraw()


func _draw_map() -> void:
	var sz := _map.size
	_map.draw_rect(Rect2(-Vector2(4, 4), sz + Vector2(8, 8)), Color(0.11, 0.08, 0.05, 0.9))
	if battle._flip() < 0.0:
		_map.draw_set_transform(sz, PI, Vector2.ONE)
	_map.draw_texture_rect(_tex, Rect2(Vector2.ZERO, sz), false)
	_map.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var k := sz.x / _area.size.x   # map pixels per metre
	for c in camps:
		var r := Rect2(_to_map(c.position), Vector2.ZERO).expand(_to_map(c.end))
		_map.draw_rect(r, Color(0.80, 0.72, 0.55, 0.55))
	for u in battle.units:
		if u.state == "gone" or not u.spotted:
			continue
		var col: Color = battle.side_colors[u.side].lightened(0.15)
		if u.state == "routing":
			col = col.lerp(Color(0.9, 0.9, 0.85), 0.5)
		var half := Vector2(maxf(u.depth() * k, 3.0), maxf(u.width() * k, 3.0)) * 0.5
		_map.draw_set_transform(_to_map(u.pos), u.angle + battle._turn(), Vector2.ONE)
		_map.draw_rect(Rect2(-half, half * 2.0), col)
		_map.draw_rect(Rect2(-half, half * 2.0), Color(0.05, 0.03, 0.02), false, 1.0)
		if u.selected:
			_map.draw_rect(Rect2(-half - Vector2(2, 2), half * 2.0 + Vector2(4, 4)), Color.WHITE, false, 1.0)
	_map.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var v: Rect2 = battle._view_rect()
	var a := _to_map(v.position).clamp(Vector2.ZERO, sz)
	var b := _to_map(v.end).clamp(Vector2.ZERO, sz)
	_map.draw_rect(Rect2(a, Vector2.ZERO).expand(b), Color(1, 1, 1, 0.9), false, 1.5)
	_map.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.55, 0.45, 0.30), false, 2.0)


func _on_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		_drag = e.pressed
		if e.pressed:
			_go(e.position)
		_map.accept_event()
	elif e is InputEventMouseMotion and _drag:
		_go(e.position)
		_map.accept_event()


func _go(m: Vector2) -> void:
	cam.position = _to_world(m.clamp(Vector2.ZERO, _map.size))
	if cam.has_method("_clamp"):
		cam._clamp()


## Flipping through your groups (Game Design 4.8.4): two buttons under the minimap, and Tab /
## Shift+Tab. The camera glides to the next of your groups along the line, left to right,
## counting from the group nearest the middle of the screen, and keeps its zoom.
var _flip: HBoxContainer
var _glide: Tween


func _make_flip() -> void:
	_flip = HBoxContainer.new()
	_flip.add_theme_constant_override("separation", 8)
	add_child(_flip)
	var back := _button("<  Previous", -1)
	var next := _button("Next group  >   (Tab)", 1)
	next.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_flip.add_child(back)
	_flip.add_child(next)
	_flip.custom_minimum_size = Vector2(W, 0)


func _button(text: String, step: int) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 15)
	for state in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = {"normal": Color(0.94, 0.89, 0.75, 0.94), "hover": Color(1.0, 0.95, 0.82, 0.97),
			"pressed": Color(0.84, 0.77, 0.6, 0.97)}[state]
		sb.border_color = Color("6b4a24")
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(4)
		sb.set_content_margin_all(7)
		sb.shadow_color = Color(0, 0, 0, 0.35)
		sb.shadow_size = 3
		b.add_theme_stylebox_override(state, sb)
	for c in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(c, Color("3b2611"))
	b.pressed.connect(func(): flip(step))
	return b


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k != null and k.pressed and k.keycode == KEY_TAB and not k.ctrl_pressed:
		flip(-1 if k.shift_pressed else 1)
		get_viewport().set_input_as_handled()


## Moves the camera to the next (step 1) or previous (step -1) of your groups still standing.
func flip(step: int) -> void:
	var own: Array = battle.units.filter(func(u): return u.side == battle.me and u.state != "gone")
	if own.is_empty():
		return
	var fl: float = battle._flip()   # left to right as you see them (the friend's view is turned round)
	own.sort_custom(func(a, b): return a.pos.x * fl < b.pos.x * fl - 1.0 or (absf(a.pos.x - b.pos.x) <= 1.0 and a.pos.y * fl < b.pos.y * fl))
	var here: int = 0
	var best := INF
	for i in own.size():
		var d: float = own[i].pos.distance_squared_to(cam.position)
		if d < best:
			best = d
			here = i
	# right on a group already: go on to the next; between two: the nearest one in that direction
	var on_it: bool = sqrt(best) < maxf(own[here].radius() * 0.5, 4.0)
	var to: int = here
	if on_it:
		to = posmod(here + step, own.size())
	elif signf((own[here].pos.x - cam.position.x) * fl) != float(step):
		to = posmod(here + step, own.size())
	if _glide != null:
		_glide.kill()
	_glide = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_glide.tween_property(cam, "position", own[to].pos, 0.35)
	if cam.has_method("_clamp"):
		_glide.tween_callback(cam._clamp)


## The bottom edge of the minimap and its buttons, in screen pixels (the help panel goes below).
func bottom() -> float:
	return _flip.position.y + _flip.size.y
