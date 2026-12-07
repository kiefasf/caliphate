extends SceneTree
## Checks that a group reforms correctly and in a realistic time.
const Group = preload("res://scripts/deploy/group.gd")
const Rules = preload("res://scripts/rules/rules.gd")

func _initialize() -> void:
	_case("infantry 1200: 8 ranks -> 4 ranks", "infantry", 1200, 8, 4, Vector2.ZERO, 0.0)
	_case("infantry 1200: 8 ranks -> 16 ranks", "infantry", 1200, 8, 16, Vector2.ZERO, 0.0)
	_case("cavalry 500: turn 90 degrees in place", "cavalry", 500, 4, 4, Vector2.ZERO, PI / 2.0)
	_case("archers 600: move 100 m forward", "archers", 600, 4, 4, Vector2(0, -100), 0.0)
	quit()

func _case(what: String, kind: String, men: int, r0: int, r1: int, move: Vector2, turn: float) -> void:
	var g = Group.new()
	g.setup(kind, men, r0, Vector2(1000, 1000), 0.0, 10.0)
	g.order(r1, Vector2(1000, 1000) + move, turn, 10.0)
	var predicted: float = g.time_left()
	var t := 0.0
	while g.moving and t < 3600.0:
		g.update(0.25)
		t += 0.25
	# every man on a distinct slot
	var seen := {}
	var dup := 0
	for p in g.pos:
		var key := Vector2i(roundi(p.x * 10), roundi(p.y * 10))
		if seen.has(key): dup += 1
		seen[key] = true
	var max_walk := 0.0
	print("%s: predicted %s, took %s, men sharing a place: %d" % [what, Rules.time_text(predicted), Rules.time_text(t), dup])
