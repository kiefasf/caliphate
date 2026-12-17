extends SceneTree
## Checks the baked land heights against the CPU's own: run --path . --script res://tests/bake_check.gd
const Grassland = preload("res://scripts/paint/grassland.gd")
func _init() -> void:
	_run.call_deferred()
func _run() -> void:
	var land := Grassland.new()
	root.add_child(land)
	await land.paint(1)
	for i in 4:
		await process_frame
	var img: Image = land._bake_near.get_texture().get_image()
	print("format ", img.get_format())
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var worst := 0.0
	var sum := 0.0
	for k in 400:
		var p := Vector2(rng.randf_range(-2900, 2900), rng.randf_range(-2900, 2900))
		var d := absf(land.baked_height_at(p, img) - land.height_at(p))
		worst = maxf(worst, d)
		sum += d
	print("baked vs cpu: mean %.4f m, worst %.4f m" % [sum / 400.0, worst])
	quit()
