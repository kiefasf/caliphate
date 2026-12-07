extends Node2D
## Dust over the men (Game Design 4.8.5): a group on the move kicks up a soft cloud that rises
## from its rear and drifts back the way it came; horses raise more than men on foot, and a
## fight raises it along the front where the lines meet. Drawn over the men, close in only
## (with the pieces). Each puff grows and thins as it drifts, then starts again.

const Rules = preload("res://scripts/rules/rules.gd")
const Ride = preload("res://scripts/battle/ride.gd")
const COLOUR := Color(0.88, 0.80, 0.64)

var battle
var men_zoom := 3.2
var _puff: Texture2D
var _last := {}   # group id -> [last place, way it is going]
var drawn := 0   # puffs drawn last frame (for the tests)


func _ready() -> void:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.45, Color(1, 1, 1, 0.55))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 64
	t.height = 64
	_puff = t


var _sig: Array = []
func _process(_delta: float) -> void:
	# the dust moves with the battle's steps: redrawn then, or when the view moves
	var sig := [get_viewport().get_canvas_transform(), battle.step_count if battle != null else 0]
	if sig != _sig:
		_sig = sig
		queue_redraw()


func _draw() -> void:
	if battle == null or battle._zoom() < men_zoom:
		return
	var view: Rect2 = battle._view_rect().grow(60.0)
	var tm: float = battle.time
	drawn = 0
	for u in battle.units:
		if u.state == "gone":
			continue
		var was = _last.get(u.id)
		var way: Vector2 = u.facing()   # most marches are forward
		if was != null:
			var moved: Vector2 = u.pos - was[0]
			way = was[1]
			if moved.length() > 0.001:
				way = way * 0.8 + moved.normalized() * 0.2   # (not normalised: a reversal passes through nought)
		_last[u.id] = [u.pos, way]
		if not u.spotted or not view.grow(u.radius()).has_point(u.pos):
			continue
		var moving: bool = (u.state == "moving" and u.speed_now > 0.05) or u.state == "routing"
		var fighting: bool = not u.engaged.is_empty()
		if not moving and not fighting:
			continue
		var cav: bool = Rules.KINDS[u.type]["cav"]
		if u.col and moving and u.trail.size() >= 2:
			_draw_column_dust(u, tm)
			continue
		var s: Vector2 = Rules.size_of(u.type, u.count(), u.shape())
		var across: Vector2 = u.facing().orthogonal()
		var n := clampi(int(s.x / 3.0), 4, 70)
		if moving:
			var back: Vector2 = -way.normalized() if way.length() > 0.05 else -u.facing()
			var strength: float = clampf(u.speed_now / (3.0 if cav else 1.5), 0.35, 1.0) * (1.0 if cav else 0.6)
			for i in n:
				var h := fposmod(sin(float(i * 7 + u.id * 13) * 12.9898) * 43758.5453, 1.0)
				var ph := fposmod(tm * 0.25 + h, 1.0)
				var lat: float = (-0.5 + (i + h * 0.8) / n) * s.x
				var p: Vector2 = u.pos + across * lat + back * (s.y * 0.3 + ph * (8.0 if cav else 5.0))
				_draw_puff(p, 2.5 + ph * 5.0 + h * 1.5, (1.0 - ph) * 0.55 * strength)
		if fighting:
			var front: Vector2 = u.facing()
			for i in n:
				var h := fposmod(sin(float(i * 5 + u.id * 31) * 78.233) * 43758.5453, 1.0)
				var ph := fposmod(tm * 0.18 + h, 1.0)
				var lat: float = (-0.5 + (i + h) / n) * s.x
				var p: Vector2 = u.pos + across * lat + front * (s.y * 0.5 + 0.5 - ph * 2.0)
				_draw_puff(p, 2.0 + ph * 4.0, (1.0 - ph) * 0.4)


## A column riding a route (6.5): the dust rises from under the riders all along the stream,
## each puff drifting back along the ground they have ridden over.
func _draw_column_dust(u, tm: float) -> void:
	var men := Ride.men_of(u, tm)   # where the riders are this moment (the loose stream)
	var n := clampi(men.size() / 11, 6, 90)
	var every := maxi(men.size() / n, 1)
	var strength: float = clampf(u.speed_now / 3.0, 0.35, 1.0)
	for i in n:
		var m: Vector3 = men[mini(i * every + (i * 7) % every, men.size() - 1)]
		var h := fposmod(sin(float(i * 7 + u.id * 13) * 12.9898) * 43758.5453, 1.0)
		var ph := fposmod(tm * 0.25 + h, 1.0)
		var dir := Vector2.from_angle(m.z)
		var p: Vector2 = Vector2(m.x, m.y) - dir * (1.5 + ph * 6.0)   # rising behind him, drifting back
		_draw_puff(p, 2.5 + ph * 4.5 + h * 1.5, (1.0 - ph) * 0.45 * strength)


func _draw_puff(p: Vector2, r: float, a: float) -> void:
	drawn += 1
	if a <= 0.005:
		return
	draw_texture_rect(_puff, Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), false, Color(COLOUR, a))
