extends SceneTree
## Bakes the two worn-paint sheets the map symbols use (assets/map/paint/worn_green.png and
## worn_red.png) from the downloaded photographs: each sheet brought to one deep side colour on
## average, its wear (chips, scratches, stains) kept and made stronger so it still reads on a
## symbol a few dozen pixels across. The maroon photograph's wear is too fine to show at that
## size, so the red sheet also takes the green photograph's chips and scratches, turned a
## quarter and mirrored so the two sides never show the same marks in the same place.
## Run: godot --headless --path . --script res://tools/bake_paint.gd

const GREEN := "res://assets/map/paint/green_metal_rust_diff_2k.jpg"
const RED := "res://assets/map/paint/maroon_worn_metal.jpg"
const SIZE := 1024
const GAIN := 2.2        # how much stronger the wear is than in the photograph
const BORROWED := 0.8    # how much of the green sheet's wear the red sheet takes

func _initialize() -> void:
	var green := _wear(GREEN)
	var red := _wear(RED)
	var turned := PackedFloat32Array()
	turned.resize(SIZE * SIZE)
	for y in SIZE:
		for x in SIZE:
			turned[y * SIZE + x] = green["lum"][x * SIZE + (SIZE - 1 - y)]   # a quarter turn, mirrored
	_save(green, null, Color("2f7437"), "res://assets/map/paint/worn_green.png")
	_save(red, turned, Color("9c1e31"), "res://assets/map/paint/worn_red.png")
	quit()

## A photograph at SIZE: its pixels, its average colour, and each spot's light against the average.
func _wear(path: String) -> Dictionary:
	var img := Image.load_from_file(ProjectSettings.globalize_path(path))
	img.convert(Image.FORMAT_RGB8)
	img.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	var mean := Vector3.ZERO
	for y in SIZE:
		for x in SIZE:
			var c := img.get_pixel(x, y)
			mean += Vector3(c.r, c.g, c.b)
	mean /= float(SIZE * SIZE)
	var lm := mean.dot(Vector3(0.299, 0.587, 0.114))
	var lum := PackedFloat32Array()
	lum.resize(SIZE * SIZE)
	for y in SIZE:
		for x in SIZE:
			var c := img.get_pixel(x, y)
			lum[y * SIZE + x] = (c.r * 0.299 + c.g * 0.587 + c.b * 0.114 - lm) / maxf(lm, 0.05)
	return {"img": img, "mean": mean, "lum": lum}

func _save(w: Dictionary, borrowed, target: Color, out: String) -> void:
	var img: Image = w["img"]
	var mean: Vector3 = w["mean"]
	var lum: PackedFloat32Array = w["lum"]
	var t := Vector3(target.r, target.g, target.b)
	for y in SIZE:
		for x in SIZE:
			var i := y * SIZE + x
			var c := img.get_pixel(x, y)
			var dl := lum[i] * GAIN
			if borrowed != null:
				dl += borrowed[i] * GAIN * BORROWED
			var o := t * (1.0 + dl) + (Vector3(c.r, c.g, c.b) - mean) * 0.6
			img.set_pixel(x, y, Color(clampf(o.x, 0.0, 1.0), clampf(o.y, 0.0, 1.0), clampf(o.z, 0.0, 1.0)))
	img.save_png(ProjectSettings.globalize_path(out))
	print("baked ", out)
