extends SceneTree
## Makes the ground's tile sheets from rubberduck's "updated grassland tileset (stylized)"
## (CC0, assets_src/rubberduck/grassland). Each source sheet holds 2:1 diamond tiles 128 x 64,
## 8 to a row; two rows of plain ground (16 tiles that fit together any way) per shade. Each
## of those 16 is read back into a flat square (as tools/make_ground_tiles.gd does), with a
## border of PAD pixels wrapped from its other side so it blends cleanly when seen from far,
## and laid into a 4 x 4 sheet. The ground shader gives every tile square of the world one of
## the 16 at random, so the land never repeats.
## Run: --headless --path . --script res://tools/make_rd_ground.gd

const SRC := "res://assets_src/rubberduck/grassland/"
const OUT := "res://assets/ground/rd/"
const N := 96     # tile square in pixels (the diamond's edge is about 90 px)
const PAD := 4
const CELL := N + PAD * 2

## name -> [sheet, first of its two rows]
const PICK := {
	"grass": ["grass_tiles.png", 12],   # muted summer grass
	"grass2": ["grass_tiles.png", 18],  # paler, drier grass
	"dirt": ["dirt_tiles.png", 0],      # light bare earth
	"dirt2": ["dirt_tiles.png", 6],     # darker earth
	"sand": ["sand_tiles.png", 0],      # sand
}


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	for name in PICK:
		var p: Array = PICK[name]
		var src := Image.load_from_file(ProjectSettings.globalize_path(SRC + p[0]))
		src.convert(Image.FORMAT_RGBA8)
		var out := Image.create(CELL * 4, CELL * 4, false, Image.FORMAT_RGB8)
		for t in 16:
			var ox := float(t % 8) * 128.0
			var oy := float(int(p[1]) + t / 8) * 64.0
			var cx := (t % 4) * CELL
			var cy := (t / 4) * CELL
			for y in CELL:
				for x in CELL:
					var u := 0.02 + 0.96 * fposmod((x - PAD + 0.5) / N, 1.0)
					var v := 0.02 + 0.96 * fposmod((y - PAD + 0.5) / N, 1.0)
					var sx := ox + 64.0 + (u - v) * 64.0
					var sy := oy + (u + v) * 32.0
					out.set_pixel(cx + x, cy + y, _bilinear(src, sx - 0.5, sy - 0.5))
		_even_out(out)
		out.save_png(ProjectSettings.globalize_path(OUT + name + ".png"))
		print("made ", name)
	_make_water()
	quit()


## The river's water: the pack's one big water tile (a 768 x 384 diamond) read back into a
## 256 px square, its deep teal turned to the murky olive of a summer river.
func _make_water() -> void:
	var src := Image.load_from_file(ProjectSettings.globalize_path(SRC + "water_v01.png"))
	src.convert(Image.FORMAT_RGBA8)
	var n := 256
	var out := Image.create(n, n, false, Image.FORMAT_RGB8)
	for y in n:
		for x in n:
			var u := 0.01 + 0.98 * (x + 0.5) / n
			var v := 0.01 + 0.98 * (y + 0.5) / n
			var c := _bilinear(src, 384.0 + (u - v) * 384.0 - 0.5, (u + v) * 192.0 - 0.5)
			var l := c.r * 0.3 + c.g * 0.59 + c.b * 0.11
			var m := Color(lerpf(c.r, l, 0.5), lerpf(c.g, l, 0.5), lerpf(c.b, l, 0.5))
			out.set_pixel(x, y, Color(m.r * 1.35, m.g * 1.25, m.b * 0.85))
	out.save_png(ProjectSettings.globalize_path(OUT + "water.png"))
	print("made water")


## The 16 tiles differ a little in colour; side by side, at random, that reads as a mottled
## pattern. Each tile is scaled so its average colour is the sheet's average.
func _even_out(img: Image) -> void:
	var means: Array[Color] = []
	var all := Color(0, 0, 0)
	for t in 16:
		var s := Color(0, 0, 0)
		for y in CELL:
			for x in CELL:
				s += img.get_pixel((t % 4) * CELL + x, (t / 4) * CELL + y)
		s = s / float(CELL * CELL)
		means.append(s)
		all += s / 16.0
	for t in 16:
		var k := Color(all.r / means[t].r, all.g / means[t].g, all.b / means[t].b)
		for y in CELL:
			for x in CELL:
				var px := (t % 4) * CELL + x
				var py := (t / 4) * CELL + y
				var c := img.get_pixel(px, py)
				img.set_pixel(px, py, Color(minf(c.r * k.r, 1.0), minf(c.g * k.g, 1.0), minf(c.b * k.b, 1.0)))


func _bilinear(img: Image, x: float, y: float) -> Color:
	var x0 := int(floor(x))
	var y0 := int(floor(y))
	var fx := x - x0
	var fy := y - y0
	var a := img.get_pixel(x0, y0)
	var b := img.get_pixel(x0 + 1, y0)
	var c := img.get_pixel(x0, y0 + 1)
	var d := img.get_pixel(x0 + 1, y0 + 1)
	var col := a.lerp(b, fx).lerp(c.lerp(d, fx), fy)
	col.a = 1.0
	return col
