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
var _prev := {}   # group id -> [battle time, where its men were]
var _pace := {}   # group id -> each man's pace, m/s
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
		if not moving and not fighting and not _prev.has(u.id):
			continue
		var cav: bool = Rules.KINDS[u.type]["cav"]
		# The dust rises from the men's own bodies, wherever they are, so it takes the shape they take
		# (your words, 13 Dec 2026: "dust lines are not accurate, It's going across, rather than the
		# shape they're taking": drawn from the group's outline, a band as wide as its line stood across
		# empty ground while its riders were still coming up as a stream).
		var at: PackedFloat32Array = battle._men_shown(u, false)   # (while a step's men walk, where they set off from: never waiting for them, 3.6)
		var men: int = at.size() / 3
		# each man's own pace since the battle last moved on: a man riding raises dust whatever his group
		# is doing (riders riding up to their places along an enemy's line while the group fights)
		var pv = _prev.get(u.id)
		var pace := PackedFloat32Array()
		if pv != null and (pv[1] as PackedFloat32Array).size() == at.size() and tm > float(pv[0]):
			var was_at: PackedFloat32Array = pv[1]
			var dtm: float = tm - float(pv[0])
			var n0 := clampi(men / 11, 4, 90)
			var ev0 := maxi(men / n0, 1)
			pace.resize(n0)
			for i in n0:
				var k: int = mini(i * ev0 + (i * 7) % ev0, men - 1)
				pace[i] = Vector2(at[k * 3] - was_at[k * 3], at[k * 3 + 1] - was_at[k * 3 + 1]).length() / dtm
			_pace[u.id] = pace
		elif pv != null and (pv[1] as PackedFloat32Array).size() == at.size() and _pace.has(u.id):
			pace = _pace[u.id]   # (paused, or no step since the last frame: as they were going)
		if pv == null or tm > float(pv[0]) or (pv[1] as PackedFloat32Array).size() != at.size():
			_prev[u.id] = [tm, at]
		if men == 0 or (not moving and not fighting and pace.is_empty()):
			continue
		var n := clampi(men / 11, 4, 90)
		var every := maxi(men / n, 1)
		if moving or not pace.is_empty():
			for i in n:
				var k: int = mini(i * every + (i * 7) % every, men - 1)
				var sp: float = pace[i] if i < pace.size() else u.speed_now
				if sp < 0.3:
					continue   # (standing: no dust)
				var strength: float = clampf(sp / (3.0 if cav else 1.5), 0.35, 1.0) * (1.0 if cav else 0.6)
				var h := fposmod(sin(float(i * 7 + u.id * 13) * 12.9898) * 43758.5453, 1.0)
				var ph := fposmod(tm * 0.25 + h, 1.0)
				var dir := Vector2.from_angle(at[k * 3 + 2])
				var p: Vector2 = Vector2(at[k * 3], at[k * 3 + 1]) - dir * (1.5 + ph * (6.0 if cav else 4.0))   # rising behind him, drifting back
				_draw_puff(p, 2.5 + ph * 4.5 + h * 1.5, (1.0 - ph) * 0.5 * strength)
		if fighting:
			# where the men meet the enemy: only those within a few paces of an enemy group
			var drawn_here := 0
			for k in range(0, men, maxi(men / 300, 1)):
				if drawn_here >= 70:
					break
				var b := Vector2(at[k * 3], at[k * 3 + 1])
				var near := false
				for e in u.engaged:
					if battle._dist_to_block(b, e) < 3.0:
						near = true
						break
				if not near:
					continue
				var h := fposmod(sin(float(k * 5 + u.id * 31) * 78.233) * 43758.5453, 1.0)
				var ph := fposmod(tm * 0.18 + h, 1.0)
				var p: Vector2 = b + Vector2.from_angle(at[k * 3 + 2]) * (1.0 - ph * 2.0)
				_draw_puff(p, 2.0 + ph * 4.0, (1.0 - ph) * 0.4)
				drawn_here += 1



func _draw_puff(p: Vector2, r: float, a: float) -> void:
	drawn += 1
	if a <= 0.005:
		return
	draw_texture_rect(_puff, Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), false, Color(COLOUR, a))
