extends SceneTree
## Makes the sheet of cliff pieces for the river's gorge: the cliff faces and rock pillars
## from the top half of rubberduck's "updated grassland tileset (stylized)" (CC0,
## assets_src/rubberduck/grassland/grassland_1x1.png), where they sit in cells 128 x 256.
## Each is cut to its outline and set standing on the bottom edge of a 256 px cell (8 x 5).
## Cells 0-31 are cliff faces, 32-39 pillars.
## Run: --headless --path . --script res://tools/make_cliff_atlas.gd

const SRC := "res://assets_src/rubberduck/grassland/grassland_1x1.png"
const OUT := "res://assets/scatter/"
const C := 256
const COLS := 8
## [column, row] on the source sheet (rows of 256 px from the top)
const CELLS := [
	[0, 0], [1, 0], [2, 0], [3, 0], [4, 0], [5, 0], [6, 0], [7, 0],
	[0, 3], [1, 3], [2, 3], [3, 3], [4, 3], [5, 3], [6, 3], [7, 3],
	[6, 4], [7, 4], [8, 4], [9, 4], [10, 4], [11, 4], [0, 5], [1, 5],
	[0, 6], [1, 6], [2, 6], [3, 6], [4, 6], [5, 6], [6, 6], [7, 6],
	[0, 2], [1, 2], [8, 3], [9, 3], [2, 5], [3, 5], [8, 6], [9, 6]]


func _initialize() -> void:
	var src := Image.load_from_file(ProjectSettings.globalize_path(SRC))
	src.convert(Image.FORMAT_RGBA8)
	var rows := ceili(CELLS.size() / float(COLS))
	var atlas := Image.create(C * COLS, C * rows, false, Image.FORMAT_RGBA8)
	var list := []
	for i in CELLS.size():
		var cell := Rect2i(CELLS[i][0] * 128, CELLS[i][1] * 256, 128, 256)
		var box := _alpha_box(src, cell)
		var item := src.get_region(box)
		var k := minf(1.0, minf(float(C - 2) / box.size.x, float(C - 2) / box.size.y))
		var w := maxi(1, roundi(box.size.x * k))
		var h := maxi(1, roundi(box.size.y * k))
		item.resize(w, h, Image.INTERPOLATE_LANCZOS)
		atlas.blend_rect(item, Rect2i(Vector2i.ZERO, item.get_size()), Vector2i((i % COLS) * C + (C - w) / 2, (i / COLS) * C + C - h))
		list.append({"kind": "cliff" if i < 32 else "pillar", "size": maxi(box.size.x, box.size.y), "w": box.size.x, "h": box.size.y})
	_bleed(atlas, C, C)
	atlas.save_png(ProjectSettings.globalize_path(OUT + "cliffs.png"))
	var f := FileAccess.open(ProjectSettings.globalize_path(OUT + "cliffs.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(list))
	print("made cliffs: ", list.size())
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
