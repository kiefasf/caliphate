extends Node2D
## All the people of the city, drawn as dots. They follow a daily routine:
## home at night, work by day, the mosque at prayer times, the market in the evening.

enum Role { FARMER, MERCHANT, CRAFTSMAN, GUARD, SCHOLAR, TOWNSFOLK }
enum Act { HOME, WORK, MOSQUE, MARKET, PATROL }

const ROLE_NAMES := ["Farmer", "Merchant", "Craftsman", "Guard", "Scholar", "Townsperson"]
const ACT_TEXT := ["at home", "working", "at the mosque", "at the market", "on patrol"]
const MALE_NAMES := ["Abdullah", "Ahmad", "Ali", "Bilal", "Hamza", "Hasan", "Husayn", "Ibrahim", "Ismail", "Khalid",
	"Muadh", "Musa", "Nuh", "Saad", "Salim", "Talha", "Umar", "Usman", "Yahya", "Yusuf", "Zayd", "Zubayr"]
const FEMALE_NAMES := ["Aisha", "Asma", "Fatimah", "Hafsa", "Khadijah", "Maryam", "Ruqayyah", "Safiyyah",
	"Sumayyah", "Umm Kulthum", "Zaynab", "Hind", "Layla", "Amina"]

var role_colors := [Color("e8c170"), Color("e07a3f"), Color("7fc4e0"), Color("d23c3c"), Color("f7f3e8"), Color("c9a2d6")]
var outline := Color(0.15, 0.1, 0.05, 0.9)


class Person:
	var name := ""
	var role := 0
	var home := Rect2()
	var work := Rect2()
	var pos := Vector2.ZERO
	var target := Vector2.ZERO
	var act := -1
	var speed := 30.0
	var wait := 0.0
	var offset := 0.0      # hours; so people don't all move at the same instant
	var attends := false   # goes to the mosque for congregational prayer
	var social := false    # visits the market in the evening
	var night_guard := false
	var inside := false


var world
var clock
var rng := RandomNumberGenerator.new()
var people: Array[Person] = []
var hovered := -1


func setup(p_world, p_clock) -> void:
	world = p_world
	clock = p_clock
	rng.seed = 1234
	people.clear()
	hovered = -1
	for house in world.houses:
		for i in rng.randi_range(3, 6):
			people.append(_make_person(house))


func _make_person(house: Rect2) -> Person:
	var p := Person.new()
	var roll := rng.randf()
	if roll < 0.30:
		p.role = Role.FARMER
	elif roll < 0.42:
		p.role = Role.MERCHANT
	elif roll < 0.57:
		p.role = Role.CRAFTSMAN
	elif roll < 0.64:
		p.role = Role.GUARD
	elif roll < 0.68:
		p.role = Role.SCHOLAR
	else:
		p.role = Role.TOWNSFOLK

	var female := p.role == Role.TOWNSFOLK and rng.randf() < 0.7
	var pool: Array = FEMALE_NAMES if female else MALE_NAMES
	p.name = pool[rng.randi() % pool.size()]

	p.home = house
	match p.role:
		Role.FARMER:
			p.work = world.fields[rng.randi() % world.fields.size()] if world.fields.size() > 0 else house
		Role.MERCHANT:
			p.work = world.market
		Role.CRAFTSMAN:
			p.work = world.workshops[rng.randi() % world.workshops.size()] if world.workshops.size() > 0 else world.market
		Role.GUARD:
			p.work = world.barracks
			p.night_guard = rng.randf() < 0.4
		Role.SCHOLAR:
			p.work = world.mosque
		_:
			p.work = house

	p.attends = p.role == Role.SCHOLAR or (not female and rng.randf() < 0.45)
	p.social = rng.randf() < 0.35
	p.offset = rng.randf_range(-0.35, 0.15)
	p.speed = rng.randf_range(24.0, 36.0)
	p.pos = _door(house)
	p.target = p.pos
	return p


func _door(house: Rect2) -> Vector2:
	return Vector2(house.get_center().x, house.end.y + 6.0)


## What this person should be doing at hour h.
func _activity(p: Person, h: float) -> int:
	if p.attends and clock.prayer_at(h) != "":
		return Act.MOSQUE
	if p.role == Role.GUARD:
		if p.night_guard:
			return Act.PATROL if (h >= 20.0 or h < 6.0) else Act.HOME
		return Act.PATROL if (h >= 7.0 and h < 19.0) else Act.HOME
	if h < 6.0 or h >= 21.0:
		return Act.HOME
	if p.role == Role.TOWNSFOLK:
		if (h >= 9.0 and h < 11.5) or (h >= 16.0 and h < 18.4):
			return Act.MARKET
		return Act.HOME
	if h >= 7.0 and h < 17.5:
		return Act.WORK
	if p.social and h < 20.5:
		return Act.MARKET
	return Act.HOME


func _pick_target(p: Person) -> Vector2:
	match p.act:
		Act.HOME:
			return _door(p.home) + Vector2(rng.randf_range(-14, 14), rng.randf_range(0, 10))
		Act.WORK:
			return world.point_in(p.work)
		Act.MOSQUE:
			return world.point_in(world.mosque, 10.0)
		Act.MARKET:
			return world.point_in(world.market.grow(30.0), 4.0)
		Act.PATROL:
			return world.patrol_points[rng.randi() % world.patrol_points.size()]
	return p.pos


func _is_night(h: float) -> bool:
	return h < 5.0 or h >= 21.0


func _process(delta: float) -> void:
	var dt: float = delta * clock.scaled_speed()
	if dt > 0.0:
		for p in people:
			var h: float = fposmod(clock.hour() + p.offset, 24.0)
			var a := _activity(p, h)
			if a != p.act:
				p.act = a
				p.inside = false
				p.target = _pick_target(p)
				p.wait = 0.0
			var to := p.target - p.pos
			var d := to.length()
			var step := p.speed * dt
			if d > step:
				p.pos += to / d * step
			else:
				p.pos = p.target
				if p.act == Act.HOME and _is_night(h):
					p.inside = true  # gone indoors for the night
					continue
				p.wait -= dt
				if p.wait <= 0.0:
					p.wait = rng.randf_range(3.0, 10.0)
					p.target = _pick_target(p)
	_update_hover()
	queue_redraw()


func _update_hover() -> void:
	var scale_now := get_viewport().get_canvas_transform().get_scale().x
	var mouse := get_global_mouse_position()
	var best_d := 10.0 / scale_now
	hovered = -1
	for i in people.size():
		if people[i].inside:
			continue
		var d := people[i].pos.distance_to(mouse)
		if d < best_d:
			best_d = d
			hovered = i


func hover_text() -> String:
	if hovered < 0:
		return ""
	var p := people[hovered]
	return "%s\n%s, %s" % [p.name, ROLE_NAMES[p.role], ACT_TEXT[p.act]]


func visible_count() -> int:
	var n := 0
	for p in people:
		if not p.inside:
			n += 1
	return n


func _draw() -> void:
	for p in people:
		if p.inside:
			continue
		draw_circle(p.pos, 4.6, outline)
		draw_circle(p.pos, 3.4, role_colors[p.role])
	if hovered >= 0:
		draw_arc(people[hovered].pos, 9.0, 0.0, TAU, 24, Color.WHITE, 1.5, true)
