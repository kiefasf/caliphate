extends SceneTree
## Makes the camps' sheet: tents, lean-tos with their stores, fire pits and cooking pots, from
## rubberduck's "isometric props and tents" (CC0, assets_src/rubberduck/props/props_2x2.png),
## where they sit in cells 256 x 256, 8 to a row, 5 rows. Each is cut to its outline and set
## standing on the bottom edge of a 96 px cell of the new sheet (8 x 5); a list gives each
## one's true size in the source picture.
## Run: --headless --path . --script res://tools/make_camp_atlas.gd

const SRC := "res://assets_src/rubberduck/props/props_2x2.png"
const OUT := "res://assets/camp/"
const TOP := 0
const COLS := 8
const ROWS := 5
const C := 96


func _initialize() -> void:
	var src := Image.load_from_file(ProjectSettings.globalize_path(SRC))
	src.convert(Image.FORMAT_RGBA8)
	var atlas := Image.create(C * COLS, C * ROWS, false, Image.FORMAT_RGBA8)
	var list := []
	for row in ROWS:
		for col in COLS:
			var cell := Rect2i(col * 256, TOP + row * 256, 256, 256)
			var box := _alpha_box(src, cell)
			if box.size.x < 10 or box.size.y < 8:
				list.append({"kind": "none", "size": 0})
				continue
			var item := src.get_region(box)
			var k := minf(float(C - 2) / box.size.x, float(C - 2) / box.size.y)
			var w := maxi(1, roundi(box.size.x * k))
			var h := maxi(1, roundi(box.size.y * k))
			# the mean colour, before shrinking, says what it is
			var sum := Color(0, 0, 0)
			var n := 0
			for y in item.get_height():
				for x in item.get_width():
					var c := item.get_pixel(x, y)
					if c.a > 0.5:
						sum += c
						n += 1
			sum = sum / maxf(n, 1)
			var kind := "plant" if sum.g > sum.r * 1.12 else "stone"
			item.resize(w, h, Image.INTERPOLATE_LANCZOS)
			atlas.blend_rect(item, Rect2i(Vector2i.ZERO, item.get_size()), Vector2i(col * C + (C - w) / 2, row * C + C - h))
			list.append({"kind": kind, "size": maxi(box.size.x, box.size.y)})
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	_bleed(atlas, C, C)
	atlas.save_png(ProjectSettings.globalize_path(OUT + "camp.png"))
	var f := FileAccess.open(ProjectSettings.globalize_path(OUT + "camp.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(list))
	var plants := 0
	var stones := 0
	for e in list:
		plants += int(e["kind"] == "plant")
		stones += int(e["kind"] == "stone")
	print("made camp: %d plants, %d stones" % [plants, stones])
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
