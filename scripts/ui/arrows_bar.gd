extends Control
## The arrows bar (Game Design 9.2), the danger bar's twin, on archer groups only: over each group
## just under its danger bar, and in the order pop-up under the danger bar with its words. It
## drains while they shoot and fills while they rest; at a quarter or less it turns red.
## As a Control (the pop-up) set `unit`; battle.gd draws the one over each group with paint().

const Rules = preload("res://scripts/rules/rules.gd")
const INK := Color("3b2611")
const FULL := Color(0.84, 0.70, 0.36)
const LOW := Color(0.86, 0.16, 0.11)
const TRACK := Color(0.17, 0.11, 0.07)

var unit = null
var _drawn: Array = []   # what it showed when last drawn


## How full (0 to 1).
static func fill_of(u) -> float:
	return clampf(u.ammo / Rules.AMMO_FULL, 0.0, 1.0)


## Are they getting arrows back now (9.2): not shooting, not fighting, not fleeing, not full.
static func refilling(u) -> bool:
	return not u.shooting and u.touches.is_empty() and not u.fleeing and u.ammo < Rules.AMMO_FULL


## The words (your words, 9.2): shooting "Arrows: 08:42 left (58%)"; filling "Arrows: 58% — Full
## in 15:45"; full "Arrows: 15:00 (Full)"; empty "Arrows: 00:00 — Full in 37:30".
static func line(u) -> String:
	var m: float = clampf(u.ammo, 0.0, Rules.AMMO_FULL)
	if m >= Rules.AMMO_FULL - 1e-6:
		return "Arrows: %s (Full)" % Rules.mm_ss(Rules.AMMO_FULL)
	var pct := roundi(100.0 * m / Rules.AMMO_FULL)
	if refilling(u):
		var full_in := Rules.mm_ss((Rules.AMMO_FULL - m) / Rules.AMMO_REFILL)
		if Rules.mm_ss(m) == "00:00":
			return "Arrows: 00:00 — Full in %s" % full_in
		return "Arrows: %d%% — Full in %s" % [pct, full_in]
	return "Arrows: %s left (%d%%)" % [Rules.mm_ss(m), pct]


static func colour(f: float) -> Color:
	return LOW if f <= Rules.AMMO_LOW + 1e-6 else FULL


## Draws the bar into rect r on canvas item ci (one unit a screen pixel).
static func paint(ci: CanvasItem, r: Rect2, f: float) -> void:
	ci.draw_rect(Rect2(r.position + Vector2(0, 1.5), r.size), Color(0, 0, 0, 0.35))   # its shadow
	ci.draw_rect(r, TRACK)
	if f > 0.0:
		var c := colour(f)
		var w := maxf(r.size.x * f, 1.5)
		ci.draw_rect(Rect2(r.position, Vector2(w, r.size.y)), c)
		ci.draw_rect(Rect2(r.position, Vector2(w, r.size.y * 0.4)), c.lightened(0.28))   # a sheen along its top
	ci.draw_rect(r, INK, false, 1.0)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(300, 36)


func _process(_delta: float) -> void:
	if unit == null:
		return
	var key := [snappedf(fill_of(unit), 0.001), line(unit)]
	if key != _drawn:
		_drawn = key
		queue_redraw()


func _draw() -> void:
	if unit == null:
		return
	var f := fill_of(unit)
	var font := get_theme_default_font()
	draw_string(font, Vector2(2, 15), line(unit), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, INK if f > Rules.AMMO_LOW else LOW.darkened(0.25))
	paint(self, Rect2(Vector2(3, size.y - 13), Vector2(size.x - 8, 11)), f)
