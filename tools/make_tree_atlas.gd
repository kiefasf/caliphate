extends SceneTree
## Makes the trees' sheet from rubberduck's "isometric trees" (CC0, assets_src/rubberduck):
## the darker oaks, rows 4 to 7 of the 10 x 14 sheet (40 trees), each cropped to the tree and
## shrunk into a 128 x 192 cell, standing on the cell's bottom edge, centred.
## Run: --headless --path . --script res://tools/make_tree_atlas.gd

const SRC := "res://assets_src/rubberduck/trees_01.png"
const OUT := "res://assets/trees/oaks.png"
const ROWS := [4, 5, 6, 7]
const COLS := 10
const CW := 128
const CH := 192


func _initialize() -> void:
	var src := Image.load_from_file(ProjectSettings.globalize_path(SRC))
	src.convert(Image.FORMAT_RGBA8)
	var atlas := Image.create(CW * COLS, CH * ROWS.size(), false, Image.FORMAT_RGBA8)
	for ri in ROWS.size():
		for col in COLS:
			var cell := Rect2i(col * 384, int(ROWS[ri]) * 768, 384, 768)
			var box := _alpha_box(src, cell)
			var tree := src.get_region(box)
			var k := minf(float(CW - 4) / box.size.x, float(CH - 2) / box.size.y)
			var w := maxi(1, roundi(box.size.x * k))
			var h := maxi(1, roundi(box.size.y * k))
			tree.resize(w, h, Image.INTERPOLATE_LANCZOS)
			var dst := Vector2i(col * CW + (CW - w) / 2, ri * CH + CH - h)
			atlas.blend_rect(tree, Rect2i(Vector2i.ZERO, tree.get_size()), dst)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://assets/trees"))
	_bleed(atlas, CW, CH)
	atlas.save_png(ProjectSettings.globalize_path(OUT))
	print("made ", OUT, " ", atlas.get_size())
	quit()


## The smallest box holding everything not see-through in the cell.
func _alpha_box(img: Image, cell: Rect2i) -> Rect2i:
	var lo := cell.end
	var hi := cell.position
	for y in range(cell.position.y, cell.end.y):
		for x in range(cell.position.x, cell.end.x, 2):
			if img.get_pixel(x, y).a > 0.08:
				lo = Vector2i(mini(lo.x, x), mini(lo.y, y))
				hi = Vector2i(maxi(hi.x, x + 2), maxi(hi.y, y + 1))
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
