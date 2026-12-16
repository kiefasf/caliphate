extends CanvasLayer
## The loading bar before every battle (your words, 17 Dec 2026: "add a very neat and elegant loading bar, the same
## colours and elegance used for the placement bars for movement. Before every battle. After clicking "start battle".
## The loading is to make sure that everything is drawn correctly so the user starts the battle while actually seeing
## his troops and enemy troops. Sometimes, it takes time for the computer to draw them, and they don't appear until very
## late. one infantry group just appeared out of nowhere for my friend.")
##
## Behind a dark screen, with the bar drawn as the Move placement box is (a cream line over a dark one, a faint cream
## fill), the battle is drawn once everywhere you will first look: the ground where the battle opens, your own army
## close in, the enemy's close in, both from above (the map view's blocks); at each, it waits until the ground there is
## built and the computer has finished preparing what it draws (no new shader made for a while). Then the camera is put
## back where the battle opens and the screen fades in. The battle stays paused throughout and nothing can be clicked.

const ITALIC = preload("res://assets/fonts/IMFellEnglish-Italic.ttf")
const CREAM := Color(1.0, 0.97, 0.88, 0.95)   # (the placement box's line)
const INK := Color(0.23, 0.15, 0.07, 0.9)      # (the dark line under it)
const FILL := Color(1.0, 0.95, 0.8, 0.32)      # (its fill)
const GOLD := Color(0.95, 0.82, 0.45, 0.9)     # (its guide lines)
const BAR := Vector2(560, 16)
const SETTLE_FRAMES := 20     # frames with no new shader made before a view counts as drawn
const MOST_SECONDS := 10.0    # (a view is let go after this long whatever happens: the battle never waits for ever)

signal done

var battle
var cam
var ground
var men

var _shown := 0.0      # the bar, as drawn (eases towards _target)
var _target := 0.0
var _words := "Laying out the field"
var _back: ColorRect
var _bar: Control
var _label: Label
var _compiles := -1
var _still := 0


func _ready() -> void:
	layer = 50
	_back = ColorRect.new()
	_back.color = Color(0.035, 0.028, 0.02, 1.0)
	_back.set_anchors_preset(Control.PRESET_FULL_RECT)
	_back.mouse_filter = Control.MOUSE_FILTER_STOP   # (nothing under it can be clicked while it loads)
	add_child(_back)
	_label = Label.new()
	_label.add_theme_font_override("font", ITALIC)
	_label.add_theme_font_size_override("font_size", 22)
	_label.add_theme_color_override("font_color", Color(CREAM, 0.85))
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_back.add_child(_label)
	_bar = Control.new()
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.draw.connect(_draw_bar)
	_back.add_child(_bar)
	_lay_out()
	get_viewport().size_changed.connect(_lay_out)
	if cam != null:
		cam.set_process(false)
		cam.set_process_unhandled_input(false)
		cam.set_process_unhandled_key_input(false)
	_run.call_deferred()


func _lay_out() -> void:
	var vp := get_viewport().get_visible_rect().size
	_bar.position = (vp - BAR) * 0.5 + Vector2(0, 20)
	_bar.size = BAR + Vector2(0, 30)
	_label.position = Vector2(0, _bar.position.y - 46)
	_label.size = Vector2(vp.x, 30)


func _process(delta: float) -> void:
	_shown = move_toward(_shown, _target, delta * 1.5)
	_label.text = _words
	_bar.queue_redraw()


## The bar as the placement box is drawn: its fill, a dark line and a cream one over it, and a gold mark under where
## it has reached.
func _draw_bar() -> void:
	var r := Rect2(Vector2.ZERO, BAR)
	var reach := r.size.x * clampf(_shown, 0.0, 1.0)
	if reach > 0.5:
		_bar.draw_rect(Rect2(r.position, Vector2(reach, r.size.y)), FILL)
	var ring := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y), r.position])
	_bar.draw_polyline(ring, INK, 3.5)
	_bar.draw_polyline(ring, CREAM, 1.8)
	var x := maxf(reach, 0.0)
	_bar.draw_dashed_line(Vector2(x, r.end.y + 4.0), Vector2(x, r.end.y + 22.0), Color(GOLD, 0.8), 1.5, 4.0)


func _run() -> void:
	if battle == null or cam == null:
		_finish()
		return
	var open_pos: Vector2 = cam.position
	var open_zoom: float = cam.zoom.x
	var theirs := _front_of(1 - battle.me)
	var views := [
		["Laying out the field", open_pos, open_zoom],
		["Drawing your army", _front_of(battle.me), open_zoom],
		["Drawing the enemy", theirs, open_zoom],
		["The field from above", (open_pos + theirs) * 0.5, cam.min_zoom],
		["Ready", open_pos, open_zoom],
	]
	for i in views.size():
		_words = views[i][0]
		cam.position = views[i][1]
		cam._set_zoom(views[i][2])
		cam.view_changed.emit()
		await _drawn(float(i) / views.size(), float(i + 1) / views.size())
	_target = 1.0
	await get_tree().create_timer(0.35).timeout
	_finish()


## Waits until this view is drawn: its ground built and no new shader made for SETTLE_FRAMES frames (after a few
## frames at least, so the men and the blocks have been drawn there), moving the bar from `from` to `to` as it goes.
func _drawn(from: float, to: float) -> void:
	var t0 := Time.get_ticks_msec()
	var left0 := -1
	_still = 0
	_compiles = -1
	var frames := 0
	while true:
		await get_tree().process_frame
		frames += 1
		var c := 0
		for k in [RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_CANVAS, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_MESH,
				RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW,
				RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SPECIALIZATION]:
			c += RenderingServer.get_rendering_info(k)
		_still = _still + 1 if c == _compiles else 0
		_compiles = c
		var left: int = ground.left_in_view() if ground != null and ground.has_method("left_in_view") else 0
		if left0 < 0:
			left0 = maxi(left, 1)
		var part := 0.5 * (1.0 - float(left) / left0) + 0.5 * minf(float(_still) / SETTLE_FRAMES, 1.0)
		_target = maxf(_target, lerpf(from, to, clampf(part, 0.0, 0.98)))
		var waited := (Time.get_ticks_msec() - t0) / 1000.0
		if (left == 0 and _still >= SETTLE_FRAMES and frames >= 6) or waited > MOST_SECONDS:
			break
	_target = maxf(_target, to)


## The middle of a side's foot (its whole army if it has none): where its line is seen from.
func _front_of(side: int) -> Vector2:
	var sum := Vector2.ZERO
	var n := 0
	for u in battle.units:
		if u.side == side and u.type == "infantry":
			sum += u.pos
			n += 1
	if n == 0:
		for u in battle.units:
			if u.side == side:
				sum += u.pos
				n += 1
	return sum / maxf(n, 1)


func _finish() -> void:
	if cam != null:
		cam.set_process(true)
		cam.set_process_unhandled_input(true)
		cam.set_process_unhandled_key_input(true)
	var tw := create_tween()
	tw.tween_property(_back, "modulate:a", 0.0, 0.6).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func() -> void:
		done.emit()
		queue_free())
