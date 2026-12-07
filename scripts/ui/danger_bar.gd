extends Control
## The danger bar (Game Design 8.5), one look everywhere: over each group, in the order pop-up
## and in the sidebar. It fills as the group's danger rises. Its two points, each a line across
## the bar with its words over it:
##   Fall back (the mark): past it they fall back a bowshot and re-form.
##   Flee (the end): they flee the field.
## Calm it is green; it turns amber towards the mark and red past it, where the bar's ground is
## stained red and the whole bar throbs, faster the nearer the end.
## As a Control (pop-up, sidebar) set `unit` and `detailed`; battle.gd draws the one over each
## group with paint().

const Rules = preload("res://scripts/rules/rules.gd")
const INK := Color("3b2611")
const CALM := Color(0.42, 0.66, 0.34)
const WARN := Color(0.93, 0.66, 0.18)
const DANGER := Color(0.86, 0.16, 0.11)
const DIRE := Color(0.55, 0.03, 0.03)
const LIGHT := Color(0.98, 0.93, 0.8)
const TRACK := Color(0.17, 0.11, 0.07)
## The two points' words: short (over the groups, the sidebar) and long (the pop-up).
const SHORT := ["Fall back", "Flee"]
const LONG := ["Fall back and regroup", "Flee the field"]

var unit = null
var detailed := true   # the pop-up's: a line of words over it and the points' long names
var _drawn: Array = []   # what it showed when last drawn


## How full the bar is (0 to 1: its end is Rules.BAR_FLEE) and where the mark is.
static func fill_of(u) -> float:
	if u.fleeing:
		return 1.0
	return clampf(u.bar / Rules.BAR_FLEE, 0.0, 1.0)


static func mark() -> float:
	return Rules.BAR_BACK / Rules.BAR_FLEE


## The colour for a fill f (0 to 1).
static func colour(f: float) -> Color:
	var m := mark()
	if f < m:
		return CALM.lerp(WARN, clampf((f / m - 0.35) / 0.65, 0.0, 1.0))
	return DANGER.lerp(DIRE, clampf((f - m) / (1.0 - m), 0.0, 1.0))


## What the bar says of the group, in a word or two.
static func word(u) -> String:
	if u.fleeing:
		return "Fleeing the field"
	if u.state == "routing":
		return "Regrouping" if u.run_stop else "Falling back"
	var f := fill_of(u)
	if f <= 0.0:
		return "Not fighting"
	if f < mark() * 0.5:
		return "Steady"
	if f < mark():
		return "Shaken"
	return "Cornered"   # past the mark with no way out: they stand until the end


## Draws the bar into rect r on canvas item ci (in its present transform; one unit a screen
## pixel), with each point's line and, if fs > 0, its words over it at that size. on_map: the
## words light with a dark edge (over the land), else ink (on parchment).
static func paint(ci: CanvasItem, r: Rect2, f: float, fleeing := false, fs := 0, long := false, on_map := false) -> void:
	var m := mark()
	var now := Time.get_ticks_msec() / 1000.0
	# past the mark it throbs: a red glow round it, quicker the nearer the end
	if f >= m:
		var beat := 0.5 + 0.5 * sin(now * TAU * lerpf(1.2, 3.0, (f - m) / (1.0 - m)))
		ci.draw_rect(r.grow(2.5), Color(DANGER, 0.25 + 0.35 * beat))
	ci.draw_rect(Rect2(r.position + Vector2(0, 1.5), r.size), Color(0, 0, 0, 0.35))   # its shadow
	ci.draw_rect(r, TRACK)
	# the ground past the mark: faintly stained while all is well, redder as the mark nears
	var zone := Rect2(r.position.x + r.size.x * m, r.position.y, r.size.x * (1.0 - m), r.size.y)
	ci.draw_rect(zone, Color(0.5, 0.07, 0.05, lerpf(0.28, 0.8, clampf(f / m, 0.0, 1.0))))
	if f > 0.0:
		var c := colour(f)
		var w := maxf(r.size.x * f, 1.5)
		ci.draw_rect(Rect2(r.position, Vector2(w, r.size.y)), c)
		ci.draw_rect(Rect2(r.position, Vector2(w, r.size.y * 0.4)), c.lightened(0.28))   # a sheen along its top
	ci.draw_rect(r, INK, false, 1.0)
	# the two points: a line across the bar for each, reaching up to its words
	var up := (fs + 3.0) if fs > 0 else 2.0
	var xs := [r.position.x + r.size.x * m, r.end.x]
	var words: Array = LONG if long else SHORT
	var font := ThemeDB.fallback_font
	for i in 2:
		var x: float = xs[i]
		var tick := LIGHT if on_map else INK
		ci.draw_rect(Rect2(x - 1.0, r.position.y - up, 2.0, r.size.y + up + 2.0), tick)
		if fs <= 0:
			continue
		# the words end at their line (so the end's stay over the bar)
		var t: String = words[i]
		var tw := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var at := Vector2(x - tw - 3.0, r.position.y - 4.0)
		var col := (LIGHT if i == 0 else Color(1.0, 0.72, 0.66)) if on_map else (INK if i == 0 else DANGER.darkened(0.3))
		if on_map:   # (on a dark plate, so the words read over the land and the blocks)
			ci.draw_rect(Rect2(at.x - 2.0, at.y - fs + 1.0, tw + 4.0, fs + 2.0), Color(0.1, 0.06, 0.03, 0.6))
			ci.draw_string_outline(font, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, Color(0.1, 0.06, 0.03, 0.9))
		ci.draw_string(font, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(300, 58) if detailed else Vector2(120, 26)


func _process(_delta: float) -> void:
	if unit == null:
		return
	var key := [fill_of(unit), word(unit)]
	if key != _drawn or key[0] >= mark():   # (past the mark it throbs: every frame)
		_drawn = key
		queue_redraw()


func _draw() -> void:
	if unit == null:
		return
	var f := fill_of(unit)
	if not detailed:
		paint(self, Rect2(Vector2(2, size.y - 10), Vector2(size.x - 6, 8)), f, unit.fleeing, 11)
		return
	# a line of words, then the bar with its points named over it
	var font := get_theme_default_font()
	var top := "Danger %d%%  ·  %s" % [roundi(100.0 * minf(unit.bar, Rules.BAR_FLEE)), word(unit)]
	draw_string(font, Vector2(2, 15), top, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, INK if f < mark() else DANGER.darkened(0.25))
	paint(self, Rect2(Vector2(3, size.y - 13), Vector2(size.x - 8, 11)), f, unit.fleeing, 13, true)
