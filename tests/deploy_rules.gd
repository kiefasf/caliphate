extends SceneTree
## Headless checks of the deployment rules.
const Battlefield = preload("res://scripts/battle/battlefield.gd")
const Deploy = preload("res://scripts/deploy/deploy.gd")

func _initialize() -> void:
	var field = Battlefield.new()
	var seed_value := 5
	for s in range(1, 60):
		field.generate(s)
		var hit := false
		for p in field.river:
			if Deploy.ZONE.grow(-200).has_point(p) and not field.at_ford(p):
				hit = true
		if hit:
			seed_value = s
			break
	field.generate(seed_value)
	var d = Deploy.new()
	d.field = field
	d.begin("infantry")
	d.set_count(1200)
	d.set_ranks(8)
	d.mouse_world = Vector2(4000, 3700)
	_expect(d, d._check("infantry", 1200, 8, d.mouse_world, 0.0), "", "empty ground")
	d.rot = 0.0
	d._place()
	_expect(d, d._check("infantry", 500, 5, Vector2(4000, 3700), 0.0), "Too close", "on top of a group")
	_expect(d, d._check("infantry", 100, 10, Vector2(4000 + 75 + 5 + 5, 3700), 0.0), "Too close", "5 m from a group")
	_expect(d, d._check("infantry", 100, 10, Vector2(4000 + 75 + 12 + 5, 3700), 0.0), "", "12 m from a group")
	_expect(d, d._check("infantry", 100, 10, Vector2(4000, 3100), 0.0), "Outside", "outside the area")
	_expect(d, d._check("infantry", 4000, 1, Vector2(1500, 4000), 0.0), "Outside", "4 km line hanging off the edge")
	# find a river point inside the area, away from fords
	var found := false
	for p in field.river:
		if Deploy.ZONE.grow(-200).has_point(p) and not field.at_ford(p):
			_expect(d, d._check("archers", 200, 4, p, 0.0), "river", "in the river")
			found = true
			break
	if not found:
		print("(no river in the area on this map)")
	print("remaining infantry: ", d.remaining("infantry"), " (expect 2800)")
	d.free()
	field.free()
	quit()

func _expect(_d, got: String, want: String, what: String) -> void:
	var ok := got == "" if want == "" else got.containsn(want)
	print("%s  %s: '%s'" % ["PASS" if ok else "FAIL", what, got])
