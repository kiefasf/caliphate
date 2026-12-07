extends SceneTree
## How long one 2 km square of land takes to make, and that neighbouring squares agree.

const Battlefield = preload("res://scripts/battle/battlefield.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var f = Battlefield.new()
	root.add_child(f)
	await process_frame
	f.generate(12345)
	var g = f._ground
	var t := Time.get_ticks_usec()
	var n := 0
	for y in range(-3, 3):
		for x in range(-3, 3):
			g._build(Vector2i(x, y))
			n += 1
	print("%d squares in %.0f ms -> %.1f ms each" % [n, (Time.get_ticks_usec() - t) / 1000.0, (Time.get_ticks_usec() - t) / 1000.0 / n])
	# same seed, same land: ask a fresh world for a far square in a different order
	var f2 = Battlefield.new()
	root.add_child(f2)
	await process_frame
	f2.generate(12345)
	var p: Vector2 = f.features(Vector2i(-9, 9))["hills"][0][0] if not f.features(Vector2i(-9, 9))["hills"].is_empty() else f.features(Vector2i(7, -8))["forests"][0][0]
	print("same land again: elevation %.3f vs %.3f, forest %s vs %s" % [f.elevation(p), f2.elevation(p), f.in_forest(p), f2.in_forest(p)])
	var hills := 0
	var woods := 0
	for y in range(-10, 13):
		for x in range(-10, 14):
			hills += f.features(Vector2i(x, y))["hills"].size()
			woods += f.features(Vector2i(x, y))["forests"].size()
	print("whole world: %d hills, %d woods over %.0f km2 (field rule: ~0.16 hills, ~0.14 woods per km2)" % [hills, woods, 48.0 * 45.0])
	quit()
