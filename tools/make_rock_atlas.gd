extends SceneTree
## Makes the sheet of rock outcrops: the 16 small rock spires (bare, and with grass at the
## foot) from the top half of rubberduck's "updated grassland tileset (stylized)" (CC0,
## assets_src/rubberduck/grassland/grassland_1x1.png), where they sit in cells 128 x 256.
## Each is cut to its outline and set standing on the bottom edge of a 128 px cell (4 x 4).
## Run: --headless --path . --script res://tools/make_rock_atlas.gd

const SRC := "res://assets_src/rubberduck/grassland/grassland_1x1.png"
const OUT := "res://assets/scatter/"
const C := 128
## [column, row] of each spire on the source sheet (rows of 256 px from the top)
const CELLS := [[8, 2], [9, 2], [10, 2], [11, 2], [2, 4], [3, 4], [4, 4], [5, 4],
	[8, 5], [9, 5], [10, 5], [11, 5], [2, 7], [3, 7], [4, 7], [5, 7]]


func _initialize() -> void:
	var src := Image.load_from_file(ProjectSettings.globalize_path(SRC))
	src.convert(Image.FORMAT_RGBA8)
	var atlas := Image.create(C * 4, C * 4, false, Image.FORMAT_RGBA8)
	var list := []
	for i in CELLS.size():
		var cell := Rect2i(CELLS[i][0] * 128, CELLS[i][1] * 256, 128, 256)
		var box := _alpha_box(src, cell)
		var item := src.get_region(box)
		var k := minf(1.0, minf(float(C - 2) / box.size.x, float(C - 2) / box.size.y))
		var w := maxi(1, roundi(box.size.x * k))
		var h := maxi(1, roundi(box.size.y * k))
		item.resize(w, h, Image.INTERPOLATE_LANCZOS)
		var col := i % 4
		var row := i / 4
		atlas.blend_rect(item, Rect2i(Vector2i.ZERO, item.get_size()), Vector2i(col * C + (C - w) / 2, row * C + C - h))
		list.append({"kind": "rock", "size": maxi(box.size.x, box.size.y), "w": box.size.x, "h": box.size.y})
	_bleed(atlas, C, C)
	atlas.save_png(ProjectSettings.globalize_path(OUT + "rocks.png"))
	var f := FileAccess.open(ProjectSettings.globalize_path(OUT + "rocks.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(list))
	print("made rocks: ", list)
	quit()

func _alpha_box(img: Image, cell: Rect2i) -> Rect2i:
	var lo := cell.end
	var hi := cell.position
	for y in range(cell.position.y, cell.end.y):
		for x in range(cell.position.x, cell.end.x):
			if img.get_pixel(x, y).a > 0.15:
				lo = Vector2i(mini(lo.x, x), mini(lo.y, y))
				hi = Vector2i(maxi(hi.x, x + 1), maxi(hi.y, y + 1))
	if hi.x <= lo.x:
		return Rect2i()
	return Rect2i(lo, hi - lo)


## The see-through parts of each cell take the cell's own average colour (they stay
## see-through): shrunk for the distance, a picture would otherwise mix with black at its
## edges and look dark.
func _bleed(img: Image, cw: int, ch: int) -> void:
	for cy in img.get_height() / ch:
		for cx in img.get_width() / cw:
			var sum := Color(0, 0, 0)
			var n := 0
			for y in range(cy * ch, cy * ch + ch):
				for x in range(cx * cw, cx * cw + cw):
					var c := img.get_pixel(x, y)
					if c.a > 0.5:
						sum += c
						n += 1
			if n == 0:
				continue
			var avg := sum / float(n)
			for y in range(cy * ch, cy * ch + ch):
				for x in range(cx * cw, cx * cw + cw):
					var c := img.get_pixel(x, y)
					if c.a < 0.5:
						var k := c.a * 2.0
						img.set_pixel(x, y, Color(lerpf(avg.r, c.r, k), lerpf(avg.g, c.g, k), lerpf(avg.b, c.b, k), c.a))
