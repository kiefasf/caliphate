extends RefCounted
## Painted brush shapes, made in code from a seed (style test, 18 Dec 2026): leaf clumps laid on in strokes,
## for the trees and shrubs. Four clumps side by side, 2 x 2, in one picture. Red = the tone of each stroke
## (some lighter, some darker), alpha = where paint is. The edges are broken: strokes poke out, and specks are
## flicked off past them, as a painter's brush leaves them.

const CELL := 256


static func leaf_clumps(seed_value: int) -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var img := Image.create(CELL * 2, CELL * 2, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for cell in 4:
		var ox := (cell % 2) * CELL
		var oy := (cell / 2) * CELL
		var centre := Vector2(CELL * 0.5, CELL * 0.55)
		var lean := rng.randf_range(-0.5, 0.5)
		# the mass of the clump first: one solid patch with a lumpy edge, darker below
		var ph: Array[float] = [rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU]
		var body := CELL * 0.30
		for y in CELL:
			for x in CELL:
				var d := (Vector2(x, y) - centre) / Vector2(1.0, 0.8)
				var a := atan2(d.y, d.x)
				var edge := body * (0.82 + 0.10 * sin(a * 3.0 + ph[0]) + 0.07 * sin(a * 7.0 + ph[1]) + 0.05 * sin(a * 13.0 + ph[2]))
				if d.length() < edge:
					var tone := clampf(0.42 - (y - centre.y) / CELL * 1.3, 0.04, 0.9)
					img.set_pixel(ox + x, oy + y, Color(tone, 0, 0, 1))
		# strokes over it: dabs across the clump and breaking out past its edge
		for s in rng.randi_range(170, 220):
			var r := pow(rng.randf(), 0.7) * CELL * 0.42
			var a := rng.randf() * TAU
			var p := centre + Vector2(cos(a), sin(a) * 0.8) * r
			var edge := r / (CELL * 0.40)
			var length := rng.randf_range(16.0, 42.0) * (1.15 - edge * 0.5)
			var width := rng.randf_range(6.0, 13.0) * (1.1 - edge * 0.5)
			var ang := lean + rng.randf_range(-0.7, 0.7) + (0.6 if rng.randf() < 0.3 else 0.0)
			# lighter strokes on top, darker under: the clump's own light, painted in
			var tone := clampf(0.55 - (p.y - centre.y) / CELL * 1.4 + rng.randf_range(-0.22, 0.22), 0.05, 1.0)
			_stroke(img, ox, oy, p, length, width, ang, tone, rng)
		# specks flicked off past the edge
		for s in rng.randi_range(25, 45):
			var a := rng.randf() * TAU
			var r := CELL * rng.randf_range(0.36, 0.48)
			var p := centre + Vector2(cos(a), sin(a) * 0.8) * r
			_stroke(img, ox, oy, p, rng.randf_range(3.0, 9.0), rng.randf_range(2.0, 4.5), rng.randf() * TAU, rng.randf_range(0.3, 0.9), rng)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## One brush stroke: a leaf-shaped dab, pointed at both ends, its edge a little ragged.
static func _stroke(img: Image, ox: int, oy: int, p: Vector2, length: float, width: float, ang: float, tone: float, rng: RandomNumberGenerator) -> void:
	var dir := Vector2(cos(ang), sin(ang))
	var nrm := Vector2(-dir.y, dir.x)
	var reach := int(ceil(length * 0.5 + width))
	var wobble := rng.randf() * 10.0
	for y in range(int(p.y) - reach, int(p.y) + reach + 1):
		if y < 1 or y >= CELL - 1:
			continue
		for x in range(int(p.x) - reach, int(p.x) + reach + 1):
			if x < 1 or x >= CELL - 1:
				continue
			var d := Vector2(x, y) - p
			var u := d.dot(dir) / (length * 0.5)
			if absf(u) >= 1.0:
				continue
			var half := width * 0.5 * (1.0 - u * u) * (1.0 + 0.25 * sin(u * 9.0 + wobble))
			var v := absf(d.dot(nrm))
			if v >= half:
				continue
			img.set_pixel(ox + x, oy + y, Color(tone, 0, 0, 1))
