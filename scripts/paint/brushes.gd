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


## Soft grass, painted as a mass the way the paintings show it: a low mound with a fine fringe of hair along
## its top edge, so no single blade is seen. Four mounds, 2 x 2. Red = how high up the mound (0 at its foot,
## 1 at its crest and fringe), alpha = where paint is.
static func fur_mounds(seed_value: int) -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var img := Image.create(CELL * 2, CELL * 2, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for cell in 4:
		var ox := (cell % 2) * CELL
		var oy := (cell / 2) * CELL
		var peak := rng.randf_range(0.40, 0.55)
		var ph := rng.randf() * TAU
		var base := CELL - 2
		# the crest of the mound across the card: a soft hump with a few lumps in it
		var crest: Array[float] = []
		for x in CELL:
			var u := (float(x) / (CELL - 1)) * 2.0 - 1.0
			var hump := sqrt(maxf(0.0, 1.0 - u * u)) * (0.85 + 0.15 * sin(u * 5.0 + ph))
			crest.append(base - hump * peak * CELL)
		for x in CELL:
			# fine streaks down the mound, as a brush drawn through grass leaves them
			var streak := rng.randf_range(-0.12, 0.12)
			for y in range(int(crest[x]), base + 1):
				var t := clampf((base - y) / maxf(1.0, base - crest[x]), 0.0, 1.0)
				img.set_pixel(ox + x, oy + y, Color(clampf(t * 0.85 + streak * t, 0.0, 1.0), 0, 0, 1))
		# the fringe: many fine hairs rising from the crest, leaning a little the same way
		var lean := rng.randf_range(-0.35, 0.35)
		for h in 1400:
			var x := rng.randi_range(2, CELL - 3)
			if crest[x] >= base - 3:
				continue
			var len := rng.randf_range(3.0, 30.0) * rng.randf_range(0.4, 1.0)
			var dx := lean + rng.randf_range(-0.3, 0.3)
			var y0 := crest[x] + rng.randf_range(-2.0, 14.0)
			for k in int(len):
				var px := int(x + dx * k)
				var py := int(y0 - k)
				if px < 1 or px >= CELL - 1 or py < 1:
					break
				var hv := rng.randf_range(0.75, 1.0)
				img.set_pixel(ox + px, oy + py, Color(hv, 0, 0, 1))
				img.set_pixel(ox + px + 1, oy + py, Color(hv, 0, 0, 1))
				if k < len * 0.5:
					img.set_pixel(ox + px - 1, oy + py, Color(hv * 0.9, 0, 0, 1))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
