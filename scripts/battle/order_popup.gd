extends PanelContainer
## The order pop-up (Game Design 6.1, 6.2): right-click one of your groups or its general and
## a small sheet of parchment opens beside it, with tabs like a browser's. Each kind of group
## shows only its own orders, each with a line saying what it does. Choosing one closes it and
## the battle takes the order from there (battle.gd begin_order): Move turns the cursor into
## the group's rectangle (6.3). Esc or a right-click elsewhere closes it.

const Parchment = preload("res://scripts/ui/parchment.gd")
const Rules = preload("res://scripts/rules/rules.gd")
const DangerBar = preload("res://scripts/ui/danger_bar.gd")
const ArrowsBar = preload("res://scripts/ui/arrows_bar.gd")
const FootSplit = preload("res://scripts/battle/foot_split.gd")
const FootJoin = preload("res://scripts/battle/foot_join.gd")
const Shell = preload("res://scripts/battle/shell.gd")
const Shapes = preload("res://scripts/battle/shapes.gd")
const INK := Color("3b2611")

signal chosen(kind: String, unit)

## Each order: [key, name, what it does, built yet]
const ORDERS := {
	"move": ["Move", "The cursor becomes the group. Click where it should stand; it keeps its facing.", true],
	"cancel": ["Cancel the order", "Stop it and go back to the formation they had before it.", true],
	"halt": ["Halt", "Stop where they stand: stop a march, or stop chasing an enemy who runs. To go after him again, Move them to him.", true],
	"feign": ["Feigned retreat", "The riders wheel about and gallop back as if beaten, to where you click; there they wheel to face the enemy again. Whoever was fighting them follows, out of order.", true],
	"backstep": ["Backstep U", "The centre walks back to where you click, facing the enemy; the ends hold their ground, making a U. An enemy fighting them follows in, and the ends close round him in files.", true],
	"wings": ["Wings forward", "The Roman way (Ilipa): the centre holds, the ends march forward file by file to where you click, making a U open toward the enemy. An enemy fighting the centre is then inside it, and the ends close round him in files.", true],
	"rect": ["Width and depth", "Choose how wide and how deep the group stands.", true],
	"shield": ["Shield wall", "Shields up: arrows hit a tenth as often, but the group can't move or push.", true],
	"both": ["Face both ways", "The back half of the ranks turns to face the rear, to fight an enemy behind.", true],
	"slider": ["Push, hold or give", "How hard to press the enemy while in contact.", true],
	"route": ["Charge along a route", "Press within 50 m of the riders and draw the path. They ride it as a column at the trot, charge over the last stretch, and form line facing the way they rode.", true],
	"split": ["Split", "Divide the riders into two groups, each with its own general.", true],
	"join": ["Join", "Ride up beside another part and become one group again.", true],
	"fire_box": ["Fire on an area", "Drag a box on the ground: they rain arrows on whoever stands in it, friend or foe. The smaller the box, the thicker the arrows. Moving them ends it.", true],
	"stop_fire": ["Stop firing", "Hold your arrows: they stop as soon as the order reaches them. Arrows not shot are kept.", true],
}

## The tabs of each kind of group (6.2). Split has a tab of its own (your words, 13 Dec 2026).
const TABS := {
	"infantry": [["Movement", ["move", "halt", "general"]], ["Manoeuvres", ["backstep", "wings"]], ["Split", ["split"]], ["Join", ["join_foot"]], ["Arrangement", ["shapes", "rect", "both"]], ["Engagement", ["slider"]], ["Shield", ["shield", "shell"]]],
	"mobile": [["Movement", ["move", "halt", "general"]], ["Manoeuvres", ["route", "feign", "join"]], ["Split", ["split"]], ["Arrangement", ["rect"]], ["Engagement", ["slider"]]],
	"archers": [["Movement", ["move", "halt", "general"]], ["Manoeuvres", ["fire_box", "stop_fire"]], ["Split", ["split"]], ["Join", ["join_foot"]]],
}

var battle
var unit = null
var _sel_sig := ""   # (what the Shield tab showed)
var _title: Label
var _about: Label
var _danger   # the group's danger bar (8.5), under its name
var _arrows   # an archer group's arrows bar (9.2), under the danger bar
var _lock_seen := false   # the archers' lockout when the orders were last laid out
var _tab_row: HBoxContainer
var _list: VBoxContainer
var _scroll: ScrollContainer   # (the orders' window: at most LIST_MAX tall, the rest scrolls)
const LIST_MAX := 250.0
var _tab := 0
var _tab_of := {}   # kind of group -> the tab last used for it
var _at := Vector2.ZERO   # where it was opened (screen)
var _clear := Rect2()     # the group on the screen: the pop-up opens beside it, not over it
var _placed_size := Vector2.ZERO
var _moved := false          # dragged by you: it stays where you put it until it closes
var _grab := Vector2.ZERO    # where on the pop-up it was taken hold of
var _grabbing := false


func _ready() -> void:
	theme = Parchment.theme()
	add_theme_stylebox_override("panel", Parchment.panel_style())
	mouse_filter = Control.MOUSE_FILTER_STOP
	draw.connect(func() -> void: Parchment.draw_edges(self))
	visible = false
	gui_input.connect(_drag)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	add_child(box)

	# the group's name, what it is, and a close mark
	var head := HBoxContainer.new()
	var names := VBoxContainer.new()
	names.add_theme_constant_override("separation", -2)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title = Label.new()
	_title.add_theme_font_override("font", Parchment.TITLE_FONT)
	_title.add_theme_font_size_override("font_size", 27)
	names.add_child(_title)
	_about = Label.new()
	_about.add_theme_font_size_override("font_size", 15)
	_about.add_theme_color_override("font_color", Color(INK, 0.7))
	names.add_child(_about)
	head.add_child(names)
	var x := Button.new()
	x.text = "×"
	x.flat = true
	x.tooltip_text = "Close (Esc)"
	x.add_theme_font_size_override("font_size", 24)
	x.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	x.pressed.connect(close)
	head.add_child(x)
	box.add_child(head)
	box.add_child(_gap(6))
	_danger = DangerBar.new()
	_danger.detailed = true
	box.add_child(_danger)
	_arrows = ArrowsBar.new()
	box.add_child(_arrows)
	box.add_child(_gap(8))

	# the tabs, like a browser's: the open one joins the sheet below it
	_tab_row = HBoxContainer.new()
	_tab_row.add_theme_constant_override("separation", 2)
	box.add_child(_tab_row)
	var rule := ColorRect.new()
	rule.color = Color(INK, 0.55)
	rule.custom_minimum_size = Vector2(0, 1.5)
	box.add_child(rule)
	box.add_child(_gap(10))

	# the orders scroll inside a small window (your words, 13 Dec 2026: "no tab must take this much of
	# the screen. It must be small reasonable size and scrollable")
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(_scroll)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 6)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_list)
	box.add_child(_gap(10))

	var hint := Label.new()
	hint.text = "Esc or right-click elsewhere to close"
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(INK, 0.5))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(hint)


func _gap(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


func _kind(u) -> String:
	return u.type if TABS.has(u.type) else "infantry"


## Opens beside the group, at the click (screen position), kept on the screen.
func open(u, at: Vector2, keep_clear := Rect2()) -> void:
	unit = u
	_title.text = u.name
	_danger.unit = u
	_arrows.unit = u
	_arrows.visible = float(u.stats["range"]) > 0.0
	var doing: String = {"idle": "standing", "moving": "on the move", "fighting": "fighting"}.get(u.state, u.state)
	_about.text = "%s men, %s" % [_thousands(int(u.men)), doing]
	_tab = clampi(int(_tab_of.get(_kind(u), 0)), 0, TABS[_kind(u)].size() - 1)
	_fill()
	visible = true
	_at = at
	_clear = keep_clear
	_moved = false
	_grabbing = false
	_place()


func close() -> void:
	visible = false
	unit = null


func _thousands(n: int) -> String:
	return "%d,%03d" % [n / 1000, n % 1000] if n >= 1000 else str(n)


func _fill() -> void:
	if _scroll != null:
		_scroll.scroll_vertical = 0   # (a new tab starts at its top)
	if unit != null:
		_lock_seen = bool(unit.ammo_lock)
	for c in _tab_row.get_children():
		_tab_row.remove_child(c)   # (out now, so it measures only the new ones; freed later: it may be the tab just clicked)
		c.queue_free()
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	if unit == null:
		return
	_tab_of[_kind(unit)] = _tab
	var tabs: Array = TABS[_kind(unit)]
	for i in tabs.size():
		var t := Button.new()
		t.text = tabs[i][0]
		t.focus_mode = Control.FOCUS_NONE
		var on := i == _tab
		t.add_theme_stylebox_override("normal", _tab_style(on))
		t.add_theme_stylebox_override("hover", _tab_style(on, true))
		t.add_theme_stylebox_override("pressed", _tab_style(on))
		t.add_theme_font_size_override("font_size", 16)
		t.add_theme_color_override("font_color", INK if on else Color(INK, 0.6))
		t.add_theme_color_override("font_hover_color", INK)
		t.pressed.connect(func() -> void:
			_tab = i
			_fill()
			_place())
		_tab_row.add_child(t)
	for key in tabs[_tab][1]:
		if key == "shapes":
			_list.add_child(_shapes_box())
		elif key == "rect":
			_list.add_child(_arrange_box())
		elif key == "slider":
			_list.add_child(_engage_box())
		elif key == "wings" and (unit.feign or unit.bend > 0.0):
			continue   # (one "Straighten the line" for a bent line)
		elif key in ["feign", "backstep", "wings"]:
			_list.add_child(_manoeuvre_box(key))
		elif key == "split":
			_list.add_child(_split_box())
		elif key == "join":
			_list.add_child(_join_box())
		elif key == "join_foot":
			_list.add_child(_foot_join_box())
		elif key == "shell":
			_list.add_child(_shell_box())
		elif key == "general":
			_list.add_child(_general_box())
		else:
			_list.add_child(_order_button(key))
	# Cancel (6.7), under every tab while an order is under way or on its way
	if battle.mine(unit) and battle.cancellable(unit) != "":
		_list.add_child(_order_button("cancel"))


## A tab: the open one is paper with an inked edge; the others lie behind, darker.
func _tab_style(on: bool, hover := false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1.0, 0.97, 0.86, 0.55) if on else Color(0.45, 0.3, 0.12, 0.22 if hover else 0.13)
	sb.border_color = Color(INK, 0.75 if on else 0.3)
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_top = 2 if on else 1
	sb.corner_radius_top_left = 6
	sb.corner_radius_top_right = 6
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 5
	sb.content_margin_bottom = 4
	return sb


## An order: its name, and under it in a smaller hand what it does.
func _order_button(key: String) -> Button:
	var o: Array = _order_text(key)
	var b := Button.new()
	b.custom_minimum_size = Vector2(330, 58)
	b.focus_mode = Control.FOCUS_NONE
	b.disabled = not o[2]
	if not o[2]:
		b.tooltip_text = o[1]
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if o[2] else Control.CURSOR_ARROW
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", -1)
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	col.offset_left = 12
	col.offset_top = 6
	col.offset_right = -10
	var name := Label.new()
	name.text = o[0]
	name.add_theme_font_override("font", Parchment.BOLD_FONT)
	name.add_theme_font_size_override("font_size", 18)
	name.add_theme_color_override("font_color", Color(INK, 1.0 if o[2] else 0.4))
	name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(name)
	var what := Label.new()
	what.text = o[1]
	what.add_theme_font_size_override("font_size", 14)
	what.add_theme_color_override("font_color", Color(INK, 0.72 if o[2] else 0.35))
	what.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	what.custom_minimum_size = Vector2(300, 0)
	what.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(what)
	b.add_child(col)
	b.pressed.connect(func() -> void:
		var u = unit
		close()
		chosen.emit(key, u))
	# tall enough for its text
	b.custom_minimum_size.y = maxf(58.0, 22.0 + 20.0 * ceilf(Parchment.BODY_FONT.get_string_size(o[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x / 300.0) + 14.0)
	return b


func _process(_delta: float) -> void:
	# its group has gone, or run: nothing to order
	# the orders' window: as tall as the orders, up to LIST_MAX (less on a small screen); then it scrolls
	if visible and _scroll != null:
		var cap := minf(LIST_MAX, get_viewport().get_visible_rect().size.y * 0.3)
		var want := Vector2(_list.get_combined_minimum_size().x + 14.0, minf(_list.get_combined_minimum_size().y, cap))
		if _scroll.custom_minimum_size != want:
			_scroll.custom_minimum_size = want
	# its contents settle a frame after they change: keep it beside the group and on the screen
	if visible and (size != _placed_size or get_combined_minimum_size() != size):
		_place()
	# HOLD and PUSH follow the fight: lit while an enemy touches the group, dark again when none does
	if visible and is_instance_valid(_st_hold) and _st_hold.is_inside_tree():
		_st_t += _delta
		if _st_t >= 0.2:
			_st_t = 0.0
			_engage_refresh()
	# (fire orders grey out while the archers are empty, and come back once they can shoot: 9.2)
	if visible and unit != null and bool(unit.ammo_lock) != _lock_seen:
		_fill()
	# the Shield tab follows its selections: an order arrived, a selection lowered by itself, the wall raised
	if visible and unit != null and TABS[_kind(unit)][_tab][1].has("shell"):
		var sig := _shield_sig()
		if sig != _sel_sig:
			_fill()
	if visible and (unit == null or not unit.takes_orders()):
		close()


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event.is_pressed() and (event as InputEventKey).keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()


## Dragged by its frame: anywhere on it but its buttons, tabs and boxes (your words, 13 Dec 2026:
## "should be able to drag this tab."). It stays where you let go, on the screen, until it closes.
func _drag(event: InputEvent) -> void:
	# the wheel over it is its own: it scrolls the orders, and past their end or top it does nothing
	# (found 13 Dec 2026: "when reaching the end of the scroll, the tab closes as map zooms out": the
	# turn the list did not need went on to the map, zoomed it and counted as a click elsewhere)
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
		accept_event()
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_grabbing = event.pressed
		_grab = (event as InputEventMouseButton).position
		accept_event()
	elif event is InputEventMouseMotion and _grabbing:
		_moved = true
		position += (event as InputEventMouseMotion).position - _grab
		_place()
		accept_event()


## Beside where it was opened, fitted to its contents and kept on the screen.
func _place() -> void:
	reset_size()
	var vp := get_viewport().get_visible_rect().size
	var room := Rect2(Vector2(8, 70), vp - Vector2(16, 78))
	if _moved:
		position = position.clamp(room.position, room.end - size)   # (where you put it, still on the screen)
		_placed_size = size
		return
	var p := _at + Vector2(28, -size.y * 0.35)
	if _clear.size != Vector2.ZERO:
		# beside the group: right of it, left of it, above it or below it, whichever fits first
		var c := _clear.grow(14.0)
		var mid_y := _at.y - size.y * 0.35
		for q in [Vector2(c.end.x, mid_y), Vector2(c.position.x - size.x, mid_y), Vector2(_at.x - size.x * 0.5, c.position.y - size.y), Vector2(_at.x - size.x * 0.5, c.end.y)]:
			var r := Rect2(q, size)
			if room.encloses(Rect2(Vector2(r.position.x, room.position.y), Vector2(r.size.x, 1))) and q.x >= room.position.x and q.x + size.x <= room.end.x:
				var fitted := Vector2(q.x, clampf(q.y, room.position.y, room.end.y - size.y))
				if not Rect2(fitted, size).intersects(c):
					p = fitted
					break
	elif p.x + size.x > vp.x - 8.0:
		p.x = _at.x - 28.0 - size.x   # no room on the right: on its left
	position = p.clamp(room.position, room.end - size)
	_placed_size = size


## An order's name, what it does, and whether it can be given now. Shield wall and facing
## both ways switch off again with the same line; a group in shield wall can't move (4.3).
func _order_text(key: String) -> Array:
	var o: Array = ORDERS[key]
	if not o[2]:
		return ["%s   (later in this step)" % o[0], o[1], false]
	if unit == null:
		return o
	match key:
		"fire_box":
			if unit.ammo_lock:
				return [o[0], "Out of arrows: they can shoot again in %s, once a minute's worth is back." % Rules.mm_ss(battle.ammo_wait(unit)), false]
		"cancel":
			var k: String = battle.cancellable(unit)
			var on_way: bool = battle.order_on_way(unit, k) != null
			var deep: int = int(unit.before.get("ranks", unit.ranks)) if not on_way else unit.ranks
			var what: String = "Stop it and go back to the formation they had before it: %d deep, in a straight line%s." % [deep, " (the order is still on its way: the cancel follows it)" if on_way else ""]
			return ["Cancel: %s" % battle.ORDER_NAMES.get(k, k), what, true]
		"halt":
			if unit.chasing:
				return ["Halt the chase", "Stop going after the enemy and stand where they are. To go after him again, Move them to him.", true]
		"shield":
			if unit.shield:
				return ["Leave the shield wall", "Lower the shields: the group can move and push again.", true]
		"both":
			if unit.both:
				return ["Face the front only", "The back ranks turn to face the front again.", true]
		"feign":
			if unit.feign:
				return ["Pull up", "Stop the flight where they are: they wheel to face the enemy again.", true]
			var why_f: String = battle.Manoeuvres.why_locked(unit, key)
			if why_f != "":
				return [o[0], why_f + ".", false]
		"backstep", "wings":
			if unit.shield:
				return ["%s   (leave the shield wall first)" % o[0], o[1], false]
			if unit.feign or unit.bend > 0.0:
				return ["Straighten the line", "Cancel the U: the ends step back level with the centre. The enemy may attack while they do.", true]
			var why_s: String = battle.Manoeuvres.why_locked(unit, key)
			if why_s != "":
				return [o[0], why_s + ".", false]   # (0.6 framework: greyed, one line saying what it needs)
		"move":
			if unit.shield:
				return ["Move   (leave the shield wall first)", o[1], false]
	return o


# ---------------------------------------------------------------- the arrangement (4.1)

var _want := 0              # the depth (ranks) being chosen
var _depth_box: SpinBox
var _width_box: SpinBox
var _shape_text: Label
var _pic: Control
var _give: Button


## The group's rectangle with every man in it, its depth and width to change with the arrows
## or by typing, the usual formation and any saved ones as buttons, and the order to give.
func _arrange_box() -> Control:
	var n: int = unit.count()
	_want = unit.ranks
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 7)
	_pic = Control.new()
	_pic.custom_minimum_size = Vector2(340, 104)
	_pic.draw.connect(_draw_pic)
	box.add_child(_pic)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_depth_box = _spin(1, n)
	_width_box = _spin(1, n)
	row.add_child(_label("Deep", true))
	row.add_child(_depth_box)
	row.add_child(_label("ranks"))
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(gap)
	row.add_child(_label("Wide", true))
	row.add_child(_width_box)
	row.add_child(_label("men"))
	box.add_child(row)
	_depth_box.value_changed.connect(func(v: float) -> void: _set_want(int(v)))
	_width_box.value_changed.connect(func(v: float) -> void: _set_want(ceili(float(n) / maxf(v, 1.0))))
	_shape_text = _label("")
	_shape_text.add_theme_color_override("font_color", Color(INK, 0.72))
	box.add_child(_shape_text)

	# the usual one first, then the saved ones, and a button to save this one
	var row2 := HFlowContainer.new()
	row2.add_theme_constant_override("h_separation", 6)
	row2.add_theme_constant_override("v_separation", 6)
	var usual: int = Rules.KINDS[unit.type]["ranks"]
	row2.add_child(_small("The usual rectangle formation", func() -> void: _set_want(usual)))
	for r in _saved():
		var rr: int = r
		row2.add_child(_small("%d deep" % rr, func() -> void: _set_want(rr)))
	row2.add_child(_small("Save this one", func() -> void:
		var list := _saved()
		if not _want in list:
			list.append(_want)
			list.sort()
			Rules.Settings.put("arrangements", _kind(unit), list)
			_fill()
			_place()))
	box.add_child(row2)

	_give = Button.new()
	_give.custom_minimum_size = Vector2(0, 40)
	_give.focus_mode = Control.FOCUS_NONE
	_give.pressed.connect(func() -> void:
		var u = unit
		var r := _want
		close()
		if battle != null:
			battle.order_arrangement(u, r))
	box.add_child(_give)
	box.add_child(_gap(4))
	_set_want(_want)
	return box


func _saved() -> Array:
	return Array(Rules.Settings.get_v("arrangements", _kind(unit), [])).duplicate()


func _set_want(r: int) -> void:
	var n: int = unit.count()
	_want = clampi(r, 1, n)
	var files: int = Rules.files_of(n, _want)
	_depth_box.set_value_no_signal(_want)
	_width_box.set_value_no_signal(files)
	var s: Vector2 = Rules.size_of(unit.type, n, _want)
	_shape_text.text = "%s wide and %s deep" % [Rules.metres_text(s.x), Rules.metres_text(s.y)]
	var same: bool = _want == unit.ranks
	_give.disabled = same
	_give.text = "Stand like this now" if same else "Give the order: %d deep, %d wide" % [_want, files]
	_pic.queue_redraw()


## The rectangle: every man a dot, the front at the top (the enemy's side), the shape it has
## now drawn faintly behind for comparison.
func _draw_pic() -> void:
	var n: int = unit.count()
	var r := Rect2(Vector2(4, 16), _pic.size - Vector2(8, 20))
	var now: Vector2 = Rules.size_of(unit.type, n, unit.ranks)
	var want: Vector2 = Rules.size_of(unit.type, n, _want)
	var big := Vector2(maxf(now.x, want.x), maxf(now.y, want.y))
	var sc := minf(r.size.x / big.x, r.size.y / big.y)
	var top := r.position + Vector2(r.size.x * 0.5, 0.0)
	# the shape it has now
	var old_r := Rect2(top + Vector2(-now.x * sc * 0.5, 0.0), now * sc)
	_pic.draw_rect(old_r, Color(INK, 0.25), false, 1.0)
	# the shape chosen, every man in it
	var k: Dictionary = Rules.KINDS[unit.type]
	var files: int = Rules.files_of(n, _want)
	var x0 := top.x - want.x * sc * 0.5
	var dot := clampf(minf(float(k["frontage"]), float(k["rank_depth"])) * sc * 0.6, 1.0, 5.0)
	var slots := Rules.slots_of(unit.type, n, _want)
	var ink := Color(INK, 0.85)
	for i in n:
		var p := Vector2(top.x, top.y + want.y * sc * 0.5) + slots[i] * sc   # (the mobile unit in its irregular bands)
		_pic.draw_rect(Rect2(p - Vector2.ONE * dot * 0.5, Vector2.ONE * dot), ink)
	# the front, towards the enemy
	_pic.draw_line(Vector2(x0, top.y - 2.0), Vector2(x0 + want.x * sc, top.y - 2.0), Color(0.55, 0.16, 0.08), 2.0)
	_pic.draw_string(Parchment.BODY_FONT, Vector2(top.x - 18.0, top.y - 6.0), "front", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.55, 0.16, 0.08, 0.9))


func _spin(lo: int, hi: int) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 1
	s.rounded = true
	s.custom_minimum_size = Vector2(84, 0)
	s.select_all_on_focus = true
	return s


func _label(t: String, bold := false) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 16)
	if bold:
		l.add_theme_font_override("font", Parchment.BOLD_FONT)
	return l


func _small(t: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 15)
	b.pressed.connect(cb)
	return b


## The slider's knob: a round seal, ink-brown with a gold rim.
func _knob(hot: bool, off := false) -> ImageTexture:
	var n := 22
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var c := Vector2(n, n) * 0.5
	var rim := Color(0.78, 0.6, 0.25) if not off else Color(INK, 0.3)
	var fill := (Color(0.45, 0.27, 0.1) if hot else Color(0.33, 0.2, 0.08)) if not off else Color(INK, 0.2)
	for y in n:
		for x in n:
			var d := Vector2(x + 0.5, y + 0.5).distance_to(c)
			var a := clampf(n * 0.5 - d, 0.0, 1.0)
			var col := rim if d > n * 0.5 - 3.0 else fill
			img.set_pixel(x, y, Color(col, col.a * a))
	return ImageTexture.create_from_image(img)


# ---------------------------------------------------------------- HOLD, PUSH and Force (7.3)
# Your specification of 13 Dec 2026 (Part 2), built 15 Dec 2026: in place of the old Give ground / Hold / Push
# slider, two buttons and a Force slider. Greyed while no enemy touches the group; lit the moment one touches it
# on any edge, neither chosen (neutral: it stands on its line). PUSH lights the Force slider (0 to 100%, 100%
# at first). Each choice goes by messenger. When no enemy touches it any more, or it falls back or flees, both go
# dark again and Force goes back to 100%.

var _st_hold: Button
var _st_push: Button
var _st_force: HSlider
var _st_force_l: Label
var _st_text: Label
var _st_t := 0.0
var _st_seen := ""
var _asked := {}   # group id -> [stance, force, when asked (ms)]: shown until it reaches them


func _engage_box() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.custom_minimum_size = Vector2(340, 0)
	var head := _label("Hold or push", true)
	head.add_theme_font_size_override("font_size", 18)
	box.add_child(head)
	var what := _label("How the group fights the enemy touching it. Neither chosen, it stands on its line and fights.")
	what.add_theme_font_size_override("font_size", 14)
	what.add_theme_color_override("font_color", Color(INK, 0.72))
	what.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	what.custom_minimum_size = Vector2(330, 0)
	box.add_child(what)
	box.add_child(_gap(4))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	_st_hold = _stance_button("HOLD", "hold")
	_st_push = _stance_button("PUSH", "push")
	row.add_child(_st_hold)
	row.add_child(_st_push)
	var frow := HBoxContainer.new()
	frow.add_theme_constant_override("separation", 8)
	box.add_child(frow)
	var fl := _label("Force")
	fl.custom_minimum_size = Vector2(52, 0)
	frow.add_child(fl)
	_st_force = HSlider.new()
	_st_force.min_value = 0
	_st_force.max_value = 100
	_st_force.step = 5
	_st_force.value = 100
	_st_force.focus_mode = Control.FOCUS_NONE
	_st_force.custom_minimum_size = Vector2(210, 30)
	_st_force.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_st_force.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var line := StyleBoxFlat.new()
	line.bg_color = Color(INK, 0.3)
	line.content_margin_top = 2
	line.content_margin_bottom = 2
	line.set_corner_radius_all(2)
	_st_force.add_theme_stylebox_override("slider", line)
	var filled := StyleBoxFlat.new()
	filled.bg_color = Color(0.45, 0.27, 0.1, 0.8)
	filled.content_margin_top = 2
	filled.content_margin_bottom = 2
	_st_force.add_theme_stylebox_override("grabber_area", filled)
	_st_force.add_theme_stylebox_override("grabber_area_highlight", filled)
	_st_force.add_theme_icon_override("grabber", _knob(false))
	_st_force.add_theme_icon_override("grabber_highlight", _knob(true))
	_st_force.add_theme_icon_override("grabber_disabled", _knob(false, true))
	# (the new Force goes once the slider is let go, not on every notch it passes)
	_st_force.drag_ended.connect(func(changed: bool) -> void:
		if changed:
			_stance_pick("push", _st_force.value / 100.0))
	frow.add_child(_st_force)
	_st_force_l = _label("100%")
	_st_force_l.custom_minimum_size = Vector2(46, 0)
	frow.add_child(_st_force_l)
	_st_text = _label("")
	_st_text.add_theme_font_size_override("font_size", 15)
	_st_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_st_text.custom_minimum_size = Vector2(330, 0)
	box.add_child(_st_text)
	box.add_child(_gap(4))
	_st_t = 0.0
	_engage_refresh()
	return box


func _stance_button(text: String, stance: String) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(110, 34)
	b.add_theme_font_size_override("font_size", 17)
	b.add_theme_font_override("font", Parchment.TITLE_FONT)
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var sb := StyleBoxFlat.new()
		var on: bool = st in ["pressed", "hover_pressed"]
		sb.bg_color = Color(0.45, 0.27, 0.1, 0.92) if on else (Color(INK, 0.06) if st == "disabled" else (Color(1, 0.96, 0.84, 0.95) if st == "hover" else Color(0.96, 0.9, 0.75, 0.9)))
		sb.border_color = Color(INK, 0.25) if st == "disabled" else INK
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(4)
		sb.set_content_margin_all(6)
		b.add_theme_stylebox_override(st, sb)
	b.add_theme_color_override("font_color", INK)
	b.add_theme_color_override("font_hover_color", INK)
	b.add_theme_color_override("font_pressed_color", Color(1, 0.95, 0.82))
	b.add_theme_color_override("font_hover_pressed_color", Color(1, 0.95, 0.82))
	b.add_theme_color_override("font_disabled_color", Color(INK, 0.35))
	# (a lit button pressed again: back to neither)
	b.pressed.connect(func() -> void:
		var cur: Array = _stance_shown()
		_stance_pick("" if cur[0] == stance else stance, 1.0 if stance != "push" else _st_force.value / 100.0))
	return b


## What the tab shows: the order on its way, if there is one; else what the group does now.
func _stance_shown() -> Array:
	var u = unit
	if battle != null:
		var o = battle.order_on_way(u, "stance")
		if o != null:
			return [String(o["stance"]), float(o.get("force", 1.0))]
	var a = _asked.get(u.id)
	if a != null:
		if (a[0] != u.stance or not is_equal_approx(float(a[1]), u.force)) and Time.get_ticks_msec() - int(a[2]) < 60000 and battle.in_contact(u):
			return [a[0], a[1]]
		_asked.erase(u.id)
	return [u.stance, u.force]


func _stance_pick(stance: String, force: float) -> void:
	if unit == null or not battle.in_contact(unit) or not battle.mine(unit):
		_engage_refresh()
		return
	if stance == "push" and unit.shield:
		_engage_refresh()
		return
	var cur: Array = _stance_shown()
	if cur[0] == stance and (stance != "push" or is_equal_approx(float(cur[1]), force)):
		_engage_refresh()
		return
	battle.order_stance(unit, stance, force)
	_asked[unit.id] = [stance, force if stance == "push" else 1.0, Time.get_ticks_msec()]
	_engage_refresh()


func _engage_refresh() -> void:
	if unit == null or not is_instance_valid(_st_hold):
		return
	var u = unit
	var on: bool = battle.in_contact(u) and battle.mine(u)
	var shown: Array = _stance_shown() if on else ["", 1.0]
	if u.shield and shown[0] == "push":
		shown = [u.stance if u.stance != "push" else "", 1.0]   # (a PUSH on its way is refused in shield wall: what it does now)
	var s: String = shown[0]
	_st_hold.disabled = not on
	_st_push.disabled = not on or u.shield
	_st_hold.set_pressed_no_signal(on and s == "hold")
	_st_push.set_pressed_no_signal(on and s == "push")
	_st_force.editable = on and s == "push"
	if not _st_force.is_drag_in_progress() if _st_force.has_method("is_drag_in_progress") else true:
		_st_force.set_value_no_signal(roundf(float(shown[1]) * 100.0) if s == "push" else 100.0)
	_st_force_l.text = "%d%%" % roundi(_st_force.value)
	_st_force_l.modulate.a = 1.0 if _st_force.editable else 0.4
	var on_way: bool = on and (s != u.stance or (s == "push" and not is_equal_approx(float(shown[1]), u.force)))
	var txt := ""
	if not on:
		txt = "No enemy touches the group: nothing to hold or push."
	elif s == "hold":
		txt = "HOLD: locked on its line, never stepping into the ranks it clears. Its men kill half as many at the front, and lose half as many there."
	elif s == "push":
		var f: float = float(shown[1])
		txt = "PUSH at %d%%: its men at the front kill %.2f times as many, and lose %.2f times as many. Each rank of the enemy it cuts down, it steps forward a rank and shoves him back." % [roundi(f * 100.0), 1.0 + Rules.PUSH_OUT * f, 1.0 + Rules.PUSH_IN * f]
	else:
		txt = "Neither: standing on its line, fighting, the men behind stepping up into the places of the fallen."
	if u.shield and on:
		txt += " In shield wall it can't push."
	if on_way:
		txt += " (The order is on its way.)"
	_st_text.text = txt


const MIN_SPLIT := 50   # (as ride.gd)


## A heading and a line under it, as an order's.
func _head(t: String, what: String) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	var h := _label(t, true)
	h.add_theme_font_size_override("font_size", 18)
	box.add_child(h)
	var w := _label(what)
	w.add_theme_font_size_override("font_size", 14)
	w.add_theme_color_override("font_color", Color(INK, 0.72))
	w.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	w.custom_minimum_size = Vector2(330, 0)
	box.add_child(w)
	return box


## Split foot by hand (6.6b): "into how many groups?" (empty: as many as you like), then the
## cursor chooses the parts on the group itself (battle.begin_split).
func _foot_split_box() -> Control:
	var n: int = unit.count()
	var box := _head("Split", "Drag across the men to choose each part, whole rows or whole columns. Each part becomes a group of its own, with its own general, standing where it is.")
	var why: String = FootSplit.why_not(unit)
	if why == "" and battle.order_on_way(unit, "split") != null:
		why = "a split order is on its way to them"   # (your checklist: "grey out its Split tab until the order executes")
	if why != "":
		var l := _label("Not now: %s." % why)
		l.add_theme_font_size_override("font_size", 14)
		l.add_theme_color_override("font_color", Color(0.55, 0.16, 0.08, 0.9))
		box.add_child(l)
		return box
	var most: int = n / FootSplit.MIN_MEN
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.add_child(_label("Into how many groups?", true))
	var num := LineEdit.new()
	num.custom_minimum_size = Vector2(64, 0)
	num.max_length = 3
	num.placeholder_text = "any"
	num.tooltip_text = "Leave it empty to choose as many parts as you like, then Confirm split. With a number, the men left over once you have chosen all but one form the last group."
	row.add_child(num)
	box.add_child(row)
	var err := _label("")
	err.add_theme_font_size_override("font_size", 14)
	err.add_theme_color_override("font_color", Color(0.55, 0.16, 0.08, 0.9))
	err.visible = false
	box.add_child(err)
	var go := Button.new()
	go.text = "Choose the parts"
	go.custom_minimum_size = Vector2(0, 38)
	go.focus_mode = Control.FOCUS_NONE
	var start := func() -> void:
		var t := num.text.strip_edges()
		var want := 0
		if t != "":
			if not t.is_valid_int() or int(t) < 2:
				err.text = "Type 2 or more, or leave it empty."
				err.visible = true
				return
			want = mini(int(t), most)   # (your checklist: "clamp N to floor(TotalMen / 50)")
		var u = unit
		close()
		battle.begin_split(u, want)
	go.pressed.connect(start)
	num.text_submitted.connect(func(_t: String) -> void: start.call())
	box.add_child(go)
	return box


## Shield selections (7.4; so named 16 Dec 2026): drawn on the group itself along any of its rows and files
## (battle.begin_shell), and kept below as bars (your words: "displayed as stacked horizontal pill bars inside that specific
## group's `Shield` tab"), each ON or OFF and × to delete; a click on a bar lights its men on the field, a second puts the
## light out. Only this card's own group (your words, 16 Dec 2026: "Infantry 3's Shield tab must show only Infantry 3's own
## shield bars"); Activate All and Deactivate All for it alone.
func _shell_box() -> Control:
	_sel_sig = _shield_sig()
	var box := _head("Shield selections", "Turn chosen men to face out, shields up, while the rest stand as they are. Drag along any row or file; right-click while dragging to turn there, at any man. Then click an enemy group to face, or Outward. Click a kept one to light its men on the field.")
	var any_on := false
	var any_off := false
	for s in unit.sels:
		if s["on"]:
			any_on = true
		else:
			any_off = true
	if any_on or any_off:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		for want in [true, false]:
			var b := Button.new()
			b.text = "Activate All" if want else "Deactivate All"
			b.custom_minimum_size = Vector2(0, 34)
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.focus_mode = Control.FOCUS_NONE
			b.disabled = not (any_off if want else any_on)
			b.pressed.connect(func() -> void:
				battle.command({"kind": "shell_all", "unit": unit.id, "on": want})   # (one order, to this group alone)
				_fill())
			row.add_child(b)
		box.add_child(row)
	if unit.shield and not unit.sels.is_empty():
		box.add_child(_note("Held by the shield wall: they stand as the wall does until it is lowered."))
	for s in unit.sels:
		box.add_child(_sel_bar(unit, s))
	if not battle.mine(unit):
		return box
	var why: String = Shell.why_not(unit)
	if why == "" and Shell.free_colour(unit) < 0:
		why = "they keep %d already: delete one first" % Shell.MAX
	if why == "" and battle.order_on_way(unit, "shell") != null:
		why = "a new selection is on its way to them"
	if why != "":
		var l := _note("Not now: %s." % why)
		l.add_theme_color_override("font_color", Color(0.55, 0.16, 0.08, 0.9))
		box.add_child(l)
		return box
	var go := Button.new()
	go.text = "Select more men" if not unit.sels.is_empty() else "Select men"
	go.custom_minimum_size = Vector2(0, 38)
	go.focus_mode = Control.FOCUS_NONE
	go.pressed.connect(func() -> void:
		var u = unit
		close()
		battle.begin_shell(u))
	box.add_child(go)
	return box


## What the Shield tab shows, to see when it changes.
func _shield_sig() -> String:
	var a: Array = []
	for g in [unit]:
		a.append([g.id, g.shield, g.men >= Shell.MIN_MEN])
		for s in g.sels:
			a.append([s["id"], s["on"], battle.is_pinned(g, int(s["id"])), battle.sel_order_on_way(g, int(s["id"])), s["target"], s.get("mode", "out"), s.get("cur", -1), battle.sel_focusing(g, int(s["id"]))])
		a.append(battle.order_on_way(g, "shell") != null)
	return str(a)


func _note(t: String) -> Label:
	var l := _label(t)
	l.add_theme_font_size_override("font_size", 14)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(330, 0)
	return l


## One kept selection as a bar: its colour, its men and what they face (a click lights them on the field, or puts the light
## out), ON / OFF, and × (deleted for good).
func _sel_bar(g, s: Dictionary) -> Control:
	var col: Color = Shell.COLOURS[int(s["colour"])]
	var lit: bool = battle.is_pinned(g, int(s["id"]))
	var pill := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(col, 0.30) if lit else Color(1.0, 0.97, 0.86, 0.45)
	sb.border_color = col.darkened(0.25) if lit else Color(INK, 0.35)
	sb.set_border_width_all(2 if lit else 1)
	sb.set_corner_radius_all(15)
	sb.content_margin_left = 6
	sb.content_margin_right = 4
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	pill.add_theme_stylebox_override("panel", sb)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 2)
	pill.add_child(rows)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	rows.add_child(row)
	var sw := PanelContainer.new()
	var ss := StyleBoxFlat.new()
	ss.bg_color = col
	ss.border_color = Color(INK, 0.6)
	ss.set_border_width_all(1)
	ss.set_corner_radius_all(8)
	sw.add_theme_stylebox_override("panel", ss)
	sw.custom_minimum_size = Vector2(16, 16)
	sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(sw)
	var t = battle.unit_by_id(int(s["target"])) if int(s["target"]) >= 0 else null
	var men: int = Shell.men(g, Shell.legs_now(g, s["legs"])).size()
	var main := Button.new()
	main.flat = true
	main.focus_mode = Control.FOCUS_NONE
	main.alignment = HORIZONTAL_ALIGNMENT_LEFT
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_theme_font_size_override("font_size", 14)
	var mode: String = String(s.get("mode", "out"))
	var cur = battle.unit_by_id(int(s.get("cur", -1))) if int(s.get("cur", -1)) >= 0 else null
	var what: String = "facing outward"
	if mode == "focus":
		what = ("facing %s" % battle._who(t, g.side)) if t != null and t.is_active() and not t.fleeing else "holding its last facing"
	elif mode == "closest":
		what = ("facing the closest, %s" % battle._who(cur, g.side)) if cur != null else "facing the closest: none left, holding its last facing"
	main.text = "%d men, %s" % [men, what]
	if battle.sel_order_on_way(g, int(s["id"])):
		main.text += " · order on its way"
	main.tooltip_text = "Click to light these men on the field; click again to put the light out."
	main.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	main.pressed.connect(func() -> void:
		battle.pin_toggle(g, int(s["id"]))
		_fill())
	row.add_child(main)
	var on: bool = s["on"]
	var why: String = "" if on else battle._sel_why(g, s)
	var tg := Button.new()
	tg.text = "ON" if on else "OFF"
	tg.focus_mode = Control.FOCUS_NONE
	tg.custom_minimum_size = Vector2(50, 28)
	tg.add_theme_font_size_override("font_size", 14)
	tg.add_theme_font_override("font", Parchment.BOLD_FONT)
	tg.add_theme_color_override("font_color", Color(0.12, 0.42, 0.12) if on else Color(INK, 0.6))
	tg.disabled = why != ""
	tg.tooltip_text = why.capitalize() if why != "" else ("Turn them back to the front, kept here" if on else "Turn them again")
	if why == "too few men remaining":
		tg.tooltip_text = "Too few men remaining"   # (your words)
	tg.pressed.connect(func() -> void:
		battle.command({"kind": "shell_on", "unit": g.id, "sel": int(s["id"]), "on": not on})
		_fill())
	row.add_child(tg)
	var x := Button.new()
	x.text = "×"
	x.focus_mode = Control.FOCUS_NONE
	x.custom_minimum_size = Vector2(28, 28)
	x.add_theme_font_size_override("font_size", 16)
	x.tooltip_text = "Delete it for good"
	x.pressed.connect(func() -> void:
		if battle.is_pinned(g, int(s["id"])):
			battle.pin_toggle(g, int(s["id"]))   # (its light goes at once, your words)
		battle.command({"kind": "shell_del", "unit": g.id, "sel": int(s["id"])})
		_fill())
	row.add_child(x)
	rows.add_child(_sel_modes(g, s, mode))
	return pill


## A selection's three target buttons (your words, 16 Dec 2026): Outward, Focus Selected Enemy (click the enemy after), Lock
## to Closest Enemy. Each goes by messenger, the bar kept.
func _sel_modes(g, s: Dictionary, mode: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var picking: bool = battle.sel_focusing(g, int(s["id"]))
	for m in [["out", "Outward", "Each man faces out from his line"], ["focus", "Focus selected enemy", "Then click the enemy group: they keep facing it, even if another comes closer"], ["closest", "Lock to closest enemy", "They keep turning to whichever enemy group is closest, not one running from the field"]]:
		var b := Button.new()
		b.text = ("Click an enemy group…" if picking else m[1]) if m[0] == "focus" else m[1]
		b.toggle_mode = true
		b.set_pressed_no_signal(mode == m[0] or (m[0] == "focus" and picking))
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 24)
		b.add_theme_font_size_override("font_size", 12)
		b.tooltip_text = m[2]
		var kind: String = m[0]
		b.pressed.connect(func() -> void:
			if kind == "focus":
				battle.begin_sel_focus(g, int(s["id"]))
			elif kind != mode:
				battle.command({"kind": "shell_mode", "unit": g.id, "sel": int(s["id"]), "mode": kind})
			_fill())
		row.add_child(b)
	return row


## Split (6.6): type how many riders form the new part; the rest stay.
func _split_box() -> Control:
	if not unit.is_cav():
		return _foot_split_box()
	var n: int = unit.count()
	var box := _head("Split", "Divide the riders across their front: the new part on the left, with its own general and name. Each part at least %d riders." % MIN_SPLIT)
	if n < MIN_SPLIT * 2 or unit.col or not unit.engaged.is_empty():
		var why := "too few riders to split" if n < MIN_SPLIT * 2 else ("riding a route" if unit.col else "fighting")
		var l := _label("Not now: %s." % why)
		l.add_theme_font_size_override("font_size", 14)
		l.add_theme_color_override("font_color", Color(0.55, 0.16, 0.08, 0.9))
		box.add_child(l)
		return box
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var a := _spin(MIN_SPLIT, n - MIN_SPLIT)
	a.value = n / 2
	var rest := _label("")
	row.add_child(_label("New part", true))
	row.add_child(a)
	row.add_child(_label("riders,"))
	row.add_child(rest)
	box.add_child(row)
	var give := Button.new()
	give.custom_minimum_size = Vector2(0, 38)
	give.focus_mode = Control.FOCUS_NONE
	var show := func(v: float) -> void:
		rest.text = "%d stay" % (n - int(v))
		give.text = "Give the order: split %d and %d" % [int(v), n - int(v)]
	show.call(a.value)
	a.value_changed.connect(show)
	give.pressed.connect(func() -> void:
		var u = unit
		var m := int(a.value)
		close()
		battle.order_split(u, m))
	box.add_child(give)
	return box


## Join for infantry and archers (6.6c): click the groups whose ranks touch this one's.
func _foot_join_box() -> Control:
	var box := _head("Join", "Join groups of the same kind whose ranks touch this one's, or touch one you have chosen. They become one group in one grid, under this group's name and general.")
	var why: String = FootJoin.why_not(battle, unit)
	if why == "" and FootJoin.choosable(battle, unit, []).is_empty():
		why = "no group of the same kind stands with its ranks touching theirs"
	if why != "":
		var l := _label("Not now: %s." % why)
		l.add_theme_font_size_override("font_size", 14)
		l.add_theme_color_override("font_color", Color(0.55, 0.16, 0.08, 0.9))
		box.add_child(l)
		return box
	var go := Button.new()
	go.text = "Choose the groups"
	go.custom_minimum_size = Vector2(0, 38)
	go.focus_mode = Control.FOCUS_NONE
	go.pressed.connect(func() -> void:
		var u = unit
		close()
		battle.begin_join(u))
	box.add_child(go)
	return box


## Join (6.6): one button for each other part of the unit.
func _join_box() -> Control:
	var box := _head("Join", "Ride up beside another part and become one group again, under that part's general.")
	var parts: Array = battle.parts_to_join(unit)
	if parts.is_empty():
		var l := _label("There is no other part to join: split the riders first.")
		l.add_theme_font_size_override("font_size", 14)
		l.add_theme_color_override("font_color", Color(INK, 0.5))
		box.add_child(l)
		return box
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 6)
	for p in parts:
		var other = p
		row.add_child(_small("Join %s (%d)" % [other.name, other.count()], func() -> void:
			var u = unit
			close()
			battle.order_join(u, other)))
	box.add_child(row)
	return box


## How far behind the group its general rides (5): nearer, orders arrive sooner.
func _general_box() -> Control:
	var box := _head("The general", "How far behind the group he rides. Nearer, orders reach the men sooner; within 30 m he shouts them himself.")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var s := HSlider.new()
	s.min_value = battle.GEN_BACK_MIN
	s.max_value = battle.GEN_BACK_MAX
	s.step = 10
	s.value = unit.gen_back
	s.focus_mode = Control.FOCUS_NONE
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.custom_minimum_size = Vector2(150, 26)
	s.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var line := StyleBoxFlat.new()
	line.bg_color = Color(INK, 0.3)
	line.content_margin_top = 2
	line.content_margin_bottom = 2
	s.add_theme_stylebox_override("slider", line)
	var filled := StyleBoxFlat.new()
	filled.bg_color = Color(0.45, 0.27, 0.1, 0.75)
	filled.content_margin_top = 2
	filled.content_margin_bottom = 2
	s.add_theme_stylebox_override("grabber_area", filled)
	s.add_theme_stylebox_override("grabber_area_highlight", filled)
	s.add_theme_icon_override("grabber", _knob(false))
	s.add_theme_icon_override("grabber_highlight", _knob(true))
	row.add_child(s)
	var said := _label("")
	said.add_theme_font_size_override("font_size", 14)
	said.custom_minimum_size = Vector2(170, 0)
	row.add_child(said)
	var show := func(v: float) -> void:
		said.text = "%d m behind: orders about %s" % [int(v), Rules.time_text(battle.order_delay_at(v))]
	show.call(s.value)
	var u = unit
	s.value_changed.connect(func(v: float) -> void:
		show.call(v)
		battle.order_general(u, v))
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 12)
	pad.add_child(row)
	box.add_child(pad)
	return box


# ---------------------------------------------------------------- the manoeuvres' speed (6.4)

var _speeds := {}   # "group id:manoeuvre" -> the speed set on its slider (m/s)


## The speed set for this group's manoeuvre (its slider), within what the men can do.
func speed_for(u, key: String) -> float:
	var lim: Vector3 = Rules.manoeuvre_speeds(u.type, key)
	return clampf(float(_speeds.get("%d:%s" % [u.id, key], lim.z)), lim.x, lim.y)


## How a speed is to look at: the pace it is nearest, for a man going that way.
func _pace_word(key: String, v: float) -> String:
	if key == "feign":
		if v >= 8.0:
			return "a gallop"
		if v >= 4.5:
			return "a canter"
		if v >= 2.5:
			return "a trot"
		return "a walk"
	if key == "wings":
		if v >= Rules.walk_speed(unit.type) + 0.1:
			return "forward, at the quick step"
		if v >= Rules.walk_speed(unit.type) - 0.1:
			return "forward, at a walk"
		return "forward, slowly"
	var walk: float = Rules.back_speed(unit.type, "walk")
	if v >= walk + 0.09:
		return "backwards, hurrying"
	if v >= walk - 0.09:
		return "backwards, at a walk"
	return "backwards, slowly"


## A manoeuvre with its speed slider under it: from a slow walk up to the most the men can do
## going that way (never faster). Too fast and the enemy may not be fooled.
func _manoeuvre_box(key: String) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	var b := _order_button(key)
	box.add_child(b)
	var o: Array = _order_text(key)
	if not o[2] or unit.feign or unit.bend > 0.0:
		return box   # (straightening the line has no speed)
	var lim: Vector3 = Rules.manoeuvre_speeds(unit.type, key)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var name := _label("Speed")
	name.add_theme_font_size_override("font_size", 14)
	row.add_child(name)
	var s := HSlider.new()
	s.min_value = lim.x
	s.max_value = lim.y
	s.step = 0.01
	s.value = speed_for(unit, key)
	s.focus_mode = Control.FOCUS_NONE
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.custom_minimum_size = Vector2(150, 26)
	s.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var line := StyleBoxFlat.new()
	line.bg_color = Color(INK, 0.3)
	line.content_margin_top = 2
	line.content_margin_bottom = 2
	line.set_corner_radius_all(2)
	s.add_theme_stylebox_override("slider", line)
	var filled := StyleBoxFlat.new()
	filled.bg_color = Color(0.45, 0.27, 0.1, 0.75)
	filled.content_margin_top = 2
	filled.content_margin_bottom = 2
	s.add_theme_stylebox_override("grabber_area", filled)
	s.add_theme_stylebox_override("grabber_area_highlight", filled)
	s.add_theme_icon_override("grabber", _knob(false))
	s.add_theme_icon_override("grabber_highlight", _knob(true))
	row.add_child(s)
	var said := _label("")
	said.add_theme_font_size_override("font_size", 14)
	said.custom_minimum_size = Vector2(150, 0)
	row.add_child(said)
	var show := func(v: float) -> void:
		said.text = "%.2f m/s, %s" % [v, _pace_word(key, v)]
	show.call(s.value)
	var u = unit
	s.value_changed.connect(func(v: float) -> void:
		_speeds["%d:%s" % [u.id, key]] = v
		show.call(v))
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 12)
	pad.add_theme_constant_override("margin_right", 6)
	pad.add_child(row)
	box.add_child(pad)
	return box


# ---------------------------------------------------------------- the shapes (0.6)

## The standard shapes for foot (0.6 step 3: Apply to Whole Group): one click sends the order by messenger, and the whole
## group walks into it. Each shape is a long bar of its own, as the shield selections are (your words, 17 Dec 2026: "notice
## how in the shield tab, each shield is horizontal tab. Why can't each bloody arrangement be a long horizontal tab? Add a
## details button to each arrangement so they can see the shape and for now an empty section under details for the exact
## damage it does to enemy groups. We'll add those later."): its name, Details (opens the shape, every man of this group
## in it, and the damage section, still empty) and Apply. The shape it stands formed in says so and can't be applied.
var _shape_open := {}   # shape -> its details are open
var _shape_seen := ""   # the shape whose details were just opened: the list scrolls to show them


func _shapes_box() -> Control:
	var box := _head("Arrangements", "Apply one and the whole group walks into it. Details shows the shape with this group's men in it.")
	for f in ["line", "column", "wedge", "bowl", "square", "circle", "lbend", "echelon"]:
		box.add_child(_shape_bar(f))
	box.add_child(_gap(4))
	return box


func _shape_bar(f: String) -> Control:
	var now: bool = unit.formation == f and unit.form_start.is_empty()
	var open: bool = _shape_open.get(f, false)
	var pill := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.45, 0.27, 0.1, 0.16) if now else Color(1.0, 0.97, 0.86, 0.45)
	sb.border_color = Color(INK, 0.7) if now else Color(INK, 0.35)
	sb.set_border_width_all(2 if now else 1)
	sb.set_corner_radius_all(15)
	sb.content_margin_left = 12
	sb.content_margin_right = 4
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	pill.add_theme_stylebox_override("panel", sb)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 4)
	pill.add_child(rows)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	rows.add_child(row)
	# a tiny symbol of the shape, at the start of the bar (your words, 17 Dec 2026: "Even the shape must be shown in the
	# normal unclicked horizontal tab for the arrangement. it must be a tiny symbol, which is the shape to show what kind
	# of shape it is.")
	var sym := Control.new()
	sym.custom_minimum_size = Vector2(44, 28)
	sym.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sym.draw.connect(func() -> void: _draw_shape_pic(sym, f, true))
	row.add_child(sym)
	var name := _label(String(Shapes.NAMES[f]) + ("  ·  they stand in it now" if now else ""), true)
	name.add_theme_font_size_override("font_size", 15)
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(name)
	var det := Button.new()
	det.text = "Hide details" if open else "Details"
	det.focus_mode = Control.FOCUS_NONE
	det.custom_minimum_size = Vector2(0, 28)
	det.add_theme_font_size_override("font_size", 14)
	det.pressed.connect(func() -> void:
		_shape_open[f] = not open
		_shape_seen = f if not open else ""
		_fill()
		_place())
	row.add_child(det)
	var go := Button.new()
	go.text = "Apply"
	go.focus_mode = Control.FOCUS_NONE
	go.custom_minimum_size = Vector2(64, 28)
	go.add_theme_font_size_override("font_size", 14)
	go.add_theme_font_override("font", Parchment.BOLD_FONT)
	go.disabled = now
	if now:
		go.tooltip_text = "They stand in it now"
	go.pressed.connect(func() -> void:
		var u = unit
		close()
		if battle != null:
			battle.order_shape(u, f))
	row.add_child(go)
	if open:
		var pic := Control.new()
		pic.custom_minimum_size = Vector2(330, 150)
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pic.draw.connect(func() -> void: _draw_shape_pic(pic, f))
		rows.add_child(pic)
		var dmg := _label("Damage to enemy groups", true)
		dmg.add_theme_font_size_override("font_size", 14)
		rows.add_child(dmg)
		var empty := _note("To be added.")
		empty.add_theme_color_override("font_color", Color(INK, 0.5))
		rows.add_child(empty)
		rows.add_child(_gap(2))
		if _shape_seen == f:
			_shape_seen = ""
			_show_soon(pill)
	return pill


## Scrolls the list so the control is in sight, once it has been laid out.
func _show_soon(c: Control) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if is_instance_valid(c) and is_instance_valid(_scroll):
		_scroll.ensure_control_visible(c)


## The shape, every man of this group in it, as small marks, its front at the top.
func _draw_shape_pic(pic: Control, f: String, tiny := false) -> void:
	var n: int = unit.count()
	var pts := PackedVector2Array()
	match f:
		"line":
			pts = Rules.slots_of(unit.type, n, unit.ranks)
		"column":
			var files: int = Shapes.column_files(unit.type, n)
			pts = Rules.slots_of(unit.type, n, ceili(float(n) / float(maxi(files, 1))))
		_:
			pts = Shapes._full(f, unit.type, n, unit.ranks)["pos"]
	if pts.is_empty():
		return
	var lo := pts[0]
	var hi := pts[0]
	for p in pts:
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	var r := Rect2(Vector2(2, 2), pic.size - Vector2(4, 4)) if tiny else Rect2(Vector2(8, 18), pic.size - Vector2(16, 24))
	var span := (hi - lo).max(Vector2(1, 1))
	var sc := minf(r.size.x / span.x, r.size.y / span.y)
	var mid := (lo + hi) * 0.5
	var c := r.get_center()
	var k: Dictionary = Rules.KINDS[unit.type]
	var dot := clampf(minf(float(k["frontage"]), float(k["rank_depth"])) * sc * 0.6, 1.0, 5.0)
	var ink := Color(INK, 0.85)
	if tiny:
		dot = maxf(dot, 1.2)
		ink = Color(INK, 0.7)
	for p in pts:
		var q := c + (p - mid) * sc
		pic.draw_rect(Rect2(q - Vector2.ONE * dot * 0.5, Vector2.ONE * dot), ink)
	var red := Color(0.55, 0.16, 0.08, 0.9)
	if tiny:
		return
	if f in ["square", "circle"]:
		pic.draw_string(Parchment.BODY_FONT, Vector2(c.x - 60.0, 13.0), "faces out on every side", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, red)
		return
	# the front, towards the enemy: along the top of the men
	var top: float = c.y + (lo.y - mid.y) * sc - dot - 3.0
	var half: float = span.x * sc * 0.5
	pic.draw_line(Vector2(c.x - half, top), Vector2(c.x + half, top), red, 2.0)
	pic.draw_string(Parchment.BODY_FONT, Vector2(c.x - 15.0, top - 4.0), "front", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, red)
