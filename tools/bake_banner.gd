extends SceneTree
## Bakes the pieces of the generals' banners in the Solid look (Game Design 4.8.8), from the
## CC0 textures in assets/banner (SOURCES.txt), into one sheet, assets/banner/baked/banner.png:
##   cloth_0.png, cloth_1.png  woven jacquard cloth, deep green / deep red, with a raised gold
##                             border and a gold rosette (no sign of any faith)
##   pole.png, bar.png         dark lacquered wood, carved in a twist, gold-capped at both ends
##   finial.png                the pole's head in gold: a gothic lancet blade with a raised rib
##                             and fullers, scroll wings curling down from its guard like ram's horns, an orb,
##                             a collar and the socket
##   knob.png                  a gold ball for the crossbar's ends
##   trim.png                  a gold braid with a fringe of threads, for the big banner's hem
## Every piece is lit once here, from the upper left as the map's pieces are, so drawing a
## banner costs only a few textured shapes (frame rate).
## Run: godot --headless --path . --script res://tools/bake_banner.gd

const SRC := "res://assets/banner/"
const OUT := "res://assets/banner/baked/"
const SUN := Vector3(-0.50, -0.62, 0.60)
const GOLD := Color(0.80, 0.60, 0.25)
const CLOTH := [Color("185429"), Color("700e22")]   # deep green (us), deep crimson (them)

var _metal: Image
var _satin: Image

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	_metal = _load("Metal034_1K-JPG_Color.jpg")
	_satin = _load("crepe_satin_diff_1k.jpg")
	_finial()
	_pole()
	_knob()
	_trim()
	for side in 2:
		_cloth(side)
	_atlas()
	quit()


func _load(f: String) -> Image:
	var img := Image.load_from_file(ProjectSettings.globalize_path(SRC + f))
	img.convert(Image.FORMAT_RGB8)
	return img


var _made := {}

func _save(img: Image, f: String) -> void:
	_made[f] = img


## All the pieces on one sheet, so every banner on the field is drawn in one go (frame rate).
## Where each piece lies is ATLAS, which battle.gd keeps a copy of (B_AT); a gap between
## pieces keeps them from bleeding into each other when drawn small.
const ATLAS := {"cloth_0.png": Vector2i(0, 0), "cloth_1.png": Vector2i(168, 0), "pole.png": Vector2i(336, 0),
	"finial.png": Vector2i(376, 0), "knob.png": Vector2i(376, 200), "trim.png": Vector2i(376, 256), "bar.png": Vector2i(376, 304)}

func _atlas() -> void:
	var sheet := Image.create(632, 512, false, Image.FORMAT_RGBA8)
	for f in ATLAS:
		var img: Image = _made[f]
		img.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), ATLAS[f])
		print(f, " at ", ATLAS[f], " size ", img.get_size())
	sheet.save_png(ProjectSettings.globalize_path(OUT + "banner.png"))
	print("baked ", OUT + "banner.png")


## Gold lit by its surface normal: dull in shade, bright and warm where it faces the light.
func _gold(n: Vector3, x: int, y: int, shine := 1.0) -> Color:
	var m := _metal.get_pixel(posmod(x * 3, 1024), posmod(y * 3, 1024))
	var base := Color(m.r, m.g, m.b).lerp(GOLD, 0.55)
	var l := SUN.normalized()
	var diff := maxf(n.dot(l), 0.0)
	var hv := (l + Vector3(0, 0, 1)).normalized()
	var spec := pow(maxf(n.dot(hv), 0.0), 26.0) * shine
	var c := base * (0.22 + 0.95 * diff)
	c += Color(1.0, 0.93, 0.72) * spec * 0.85
	return Color(clampf(c.r, 0, 1), clampf(c.g, 0, 1), clampf(c.b, 0, 1))


func _normals(hf: PackedFloat32Array, w: int, h: int, x: int, y: int, k: float) -> Vector3:
	var hx0 := hf[y * w + maxi(x - 1, 0)]
	var hx1 := hf[y * w + mini(x + 1, w - 1)]
	var hy0 := hf[maxi(y - 1, 0) * w + x]
	var hy1 := hf[mini(y + 1, h - 1) * w + x]
	return Vector3(-(hx1 - hx0) * k, -(hy1 - hy0) * k, 1.0).normalized()


# ---------------------------------------------------------------- the finial

## Height of a round tube of radius r at distance d from its middle line (0 outside).
func _tube(d: float, r: float) -> float:
	return sqrt(r * r - d * d) if d < r else 0.0


func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _finial() -> void:
	# designed on a grid of 64 x 96 units; baked at 6 pixels a unit, kept at 2
	const R := 6
	var w := 64 * R
	var h := 96 * R
	# the scroll wings, as chains of points (each a tube)
	var spirals := []
	for sx in [-1.0, 1.0]:
		var c := Vector2(32.0 + sx * 19.0, 64.2)   # below the guard: the wings curl down, as ram's horns
		var pts := PackedVector2Array()
		var rads := PackedFloat32Array()
		var turns := 1.75 * TAU
		for i in 90:
			var th := turns * i / 89.0
			var r := 5.6 * (1.0 - th / (turns * 1.15))
			var phi := -PI / 2.0 + th
			pts.append(c + Vector2(sx * cos(phi), sin(phi)) * r)
			rads.append(lerpf(1.9, 1.05, float(i) / 89.0))
		spirals.append([pts, rads])
	var hf := PackedFloat32Array()
	hf.resize(w * h)
	for py in h:
		for px in w:
			var p := Vector2((px + 0.5) / R, (py + 0.5) / R)
			var dx := absf(p.x - 32.0)
			var best := 0.0
			# the blade: a gothic lancet, widest two thirds down, with a raised rib and two fullers
			if p.y > 2.0 and p.y < 51.0:
				var t := (p.y - 2.0) / 48.0
				# a pointed arch to the widest place, then drawn in to the neck
				var s := pow(sin(PI / 2.0 * t / 0.66), 1.25) if t < 0.66 else pow(cos(PI / 2.0 * (t - 0.66) / 0.34), 0.8)
				var hw := 11.5 * s + 3.0 * pow(t, 6.0)
				if dx < hw:
					var e := hw - dx
					var hb := 2.2 * minf(1.0, e / 2.2) + 1.8 * maxf(0.0, 1.0 - dx / 1.6)
					hb -= 0.6 * exp(-pow((dx - hw * 0.55) / 1.0, 2.0))
					best = maxf(best, maxf(hb, 0.15))
			# a bead at the blade's neck
			best = maxf(best, _tube(p.distance_to(Vector2(32, 52.5)), 3.2))
			# the guard, its ends running into the scrolls
			best = maxf(best, _tube(_seg_dist(p, Vector2(13, 58.6), Vector2(51, 58.6)), 1.9))
			for s in spirals:
				var pts: PackedVector2Array = s[0]
				if p.distance_to(pts[0] + (pts[45] - pts[0]) * 0.5) > 9.5:
					continue
				var rads: PackedFloat32Array = s[1]
				for i in pts.size() - 1:
					var d := _seg_dist(p, pts[i], pts[i + 1])
					if d < rads[i]:
						best = maxf(best, _tube(d, rads[i]))
			# the orb, a collar and the socket with a band round it
			best = maxf(best, _tube(p.distance_to(Vector2(32, 66.0)), 5.2))
			if p.y > 71.0 and p.y < 74.5:
				best = maxf(best, _tube(dx, 6.4) * 0.8)
			if p.y >= 74.5 and p.y < 96.0:
				var sw := lerpf(4.6, 3.6, (p.y - 74.5) / 21.5)
				if p.y > 83.0 and p.y < 85.5:
					sw = 5.6
				best = maxf(best, _tube(dx, sw))
			hf[py * w + px] = best
	var big := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for py in h:
		for px in w:
			var hv := hf[py * w + px]
			if hv <= 0.0:
				# a dark rim just outside the gold, so it reads against any ground
				var near := 0.0
				for o in [Vector2i(-4, 0), Vector2i(4, 0), Vector2i(0, -4), Vector2i(0, 4), Vector2i(-3, -3), Vector2i(3, 3), Vector2i(3, -3), Vector2i(-3, 3)]:
					var qx: int = clampi(px + o.x, 0, w - 1)
					var qy: int = clampi(py + o.y, 0, h - 1)
					if hf[qy * w + qx] > 0.0:
						near = 1.0
						break
				big.set_pixel(px, py, Color(0.16, 0.10, 0.04, 0.55 * near))
				continue
			var n := _normals(hf, w, h, px, py, float(R) * 0.5)
			var c := _gold(n, px, py)
			c = c.darkened(0.35 * (1.0 - smoothstep(0.0, 0.9, hv)))   # the crevices
			big.set_pixel(px, py, Color(c, 1.0))
	big.resize(64 * 2, 96 * 2, Image.INTERPOLATE_LANCZOS)
	_save(big, "finial.png")


# ---------------------------------------------------------------- the pole and the crossbar

func _pole() -> void:
	const W := 32
	const H := 512
	var wood := _load("lacquered_cherry_wood_diff_1k.jpg")
	var hf := PackedFloat32Array()
	hf.resize(W * H)
	for y in H:
		for x in W:
			var u := (x + 0.5) / W * 2.0 - 1.0
			var v := (y + 0.5) / H
			var cyl := sqrt(maxf(1.0 - u * u, 0.0))
			var groove := 0.5 + 0.5 * cos(TAU * (v * 30.0 + u * 0.45))
			hf[y * W + x] = cyl * 6.0 + groove * 1.6
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	var l := SUN.normalized()
	for y in H:
		for x in W:
			var u := (x + 0.5) / W * 2.0 - 1.0
			var v := (y + 0.5) / H
			var n := _normals(hf, W, H, x, y, 1.0)
			var cap := v < 0.035 or v > 0.965 or absf(v - 0.5) < 0.012
			var c: Color
			if cap:
				var ring := 0.5 + 0.5 * cos(TAU * v * 140.0)
				c = _gold(Vector3(u, (ring - 0.5) * 0.6, sqrt(maxf(1.0 - u * u, 0.05))).normalized(), x, y)
			else:
				var g := wood.get_pixel(posmod(y * 2, 1024), posmod(x * 4 + 300, 1024))   # the grain along the pole
				var base := Color(g.r, g.g, g.b) * 1.35
				var diff := maxf(n.dot(l), 0.0)
				var hv := (l + Vector3(0, 0, 1)).normalized()
				var spec := pow(maxf(n.dot(hv), 0.0), 40.0) * 0.45   # the lacquer's gleam
				c = base * (0.30 + 0.95 * diff) + Color(1.0, 0.9, 0.8) * spec
			var edge := smoothstep(1.0, 0.82, absf(u))   # the pole's round edge, soft
			img.set_pixel(x, y, Color(clampf(c.r, 0, 1), clampf(c.g, 0, 1), clampf(c.b, 0, 1), edge))
	_save(img, "pole.png")
	# the crossbar: the same wood laid on its side, its gold caps left to the knobs
	var bar := Image.create(H / 2, W, false, Image.FORMAT_RGBA8)
	for y in W:
		for x in H / 2:
			var sy := 64 + x
			bar.set_pixel(x, y, img.get_pixel(W - 1 - y, sy))
	_save(bar, "bar.png")


func _knob() -> void:
	const S := 48
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	for y in S:
		for x in S:
			var p := Vector2((x + 0.5) / S * 2.0 - 1.0, (y + 0.5) / S * 2.0 - 1.0)
			var d := p.length()
			if d >= 1.0:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			var n := Vector3(p.x, p.y, sqrt(1.0 - d * d))
			img.set_pixel(x, y, Color(_gold(n, x, y), smoothstep(1.0, 0.9, d)))
	_save(img, "knob.png")


func _trim() -> void:
	const W := 128
	const H := 40
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	for y in H:
		for x in W:
			var c := Color(0, 0, 0, 0)
			if y < 12:
				# a twisted gold braid
				var v := (y + 0.5) / 12.0 * 2.0 - 1.0
				var twist := 0.5 + 0.5 * sin(TAU * (x / 9.0 + v * 0.6))
				var n := Vector3(0.0, v * 0.8 + (twist - 0.5) * 0.7, sqrt(maxf(1.0 - v * v * 0.64, 0.1))).normalized()
				c = Color(_gold(n, x, y).darkened(0.25 * (1.0 - twist)), 1.0)
			else:
				# the fringe: gold threads hanging, ends ragged
				var th := fposmod(x / 3.0, 1.0)
				var len_t := 0.75 + 0.25 * fposmod(sin(x * 12.9898) * 43758.5, 1.0)
				var t := float(y - 12) / float(H - 12)
				if absf(th - 0.5) < 0.32 and t < len_t:
					var s := _satin.get_pixel((x * 7) % 1024, (y * 7) % 1024)
					var base := Color(s.r, s.g, s.b).lerp(GOLD, 0.6)
					var lit := 1.0 - absf(th - 0.42) * 1.6
					c = Color(base * (0.55 + 0.5 * lit) * (1.0 - 0.35 * t), 1.0 - smoothstep(len_t - 0.12, len_t, t))
			img.set_pixel(x, y, c)
	_save(img, "trim.png")


# ---------------------------------------------------------------- the cloth

func _cloth(side: int) -> void:
	const S := 160
	const T := 320   # long: twice as tall as wide
	var weave := _load("quatrefoil_jacquard_fabric_diff_1k.jpg")
	weave.resize(S * 2, T * 2, Image.INTERPOLATE_LANCZOS)
	var nrm := _load("quatrefoil_jacquard_fabric_nor_gl_1k.jpg")
	nrm.resize(S * 2, T * 2, Image.INTERPOLATE_LANCZOS)
	var mean := 0.0
	for y in T:
		for x in S:
			mean += weave.get_pixel(x, y).get_luminance()
	mean /= float(S * T)
	# the gold work: a raised border down the sides and along the top, a fine line inside it,
	# and a rosette at the heart; heights for its light, coverage for its shadow
	var hf := PackedFloat32Array()
	hf.resize(S * T)
	var centre := Vector2(S * 0.5, T * 0.36)
	for y in T:
		for x in S:
			var p := Vector2(x + 0.5, y + 0.5)
			var hv := 0.0
			var edge := minf(minf(p.x, S - p.x), p.y)   # distance in from the sides and the top
			hv = maxf(hv, _tube(absf(edge - 11.0), 4.5))
			hv = maxf(hv, _tube(absf(edge - 20.0), 1.3))
			# two gold bands across, low down
			if p.x > 20.0 and p.x < S - 20.0:
				hv = maxf(hv, _tube(absf(p.y - T * 0.66), 2.6))
				hv = maxf(hv, _tube(absf(p.y - T * 0.66 - 9.0), 1.1))
			var d := p.distance_to(centre)
			var a := atan2(p.y - centre.y, p.x - centre.x)
			hv = maxf(hv, _tube(absf(d - 33.0), 3.0))
			hv = maxf(hv, _tube(absf(d - 26.5), 1.1))
			hv = maxf(hv, _tube(d, 6.5))
			if d > 9.0 and d < 24.0:
				var petal := fposmod(a / TAU * 8.0, 1.0) - 0.5   # eight petals
				var span := 0.36 * sin(PI * (d - 9.0) / 15.0)
				if absf(petal) < span:
					hv = maxf(hv, 2.2 * sqrt(1.0 - pow(absf(petal) / span, 2.0)) * sin(PI * (d - 9.0) / 15.0))
			hf[y * S + x] = hv
	var img := Image.create(S, T, false, Image.FORMAT_RGBA8)
	var l := SUN.normalized()
	var tint: Color = CLOTH[side]
	for y in T:
		for x in S:
			var hv := hf[y * S + x]
			var c: Color
			if hv > 0.0:
				var n := _normals(hf, S, T, x, y, 0.8)
				var s := _satin.get_pixel((x * 5) % 1024, (y * 5) % 1024)
				c = _gold(n, x, y, 0.6).lerp(Color(s.r, s.g, s.b) * GOLD * 1.3, 0.2)   # gold thread, a touch of satin
			else:
				var wv := weave.get_pixel(x, y).get_luminance() - mean
				var nc := nrm.get_pixel(x, y)
				var n := Vector3(nc.r * 2.0 - 1.0, -(nc.g * 2.0 - 1.0), nc.b * 2.0 - 1.0).normalized()
				var lit := 0.82 + 0.32 * maxf(n.dot(l), 0.0)
				c = tint * (1.0 + wv * 2.4) * lit
				# the shadow the gold work throws, down and to the right
				var sx := clampi(x - 2, 0, S - 1)
				var sy := clampi(y - 3, 0, T - 1)
				if hf[sy * S + sx] > 0.0:
					c = c.darkened(0.45)
			img.set_pixel(x, y, Color(clampf(c.r, 0, 1), clampf(c.g, 0, 1), clampf(c.b, 0, 1), 1.0))
	_save(img, "cloth_%d.png" % side)
