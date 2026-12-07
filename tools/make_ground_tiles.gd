extends SceneTree
## Turns chosen tiles of the Isometric Overworld Pack (Screaming Brain Studios, CC0) back into
## flat square textures for the ground shader. Each tile is a square of ground drawn the 2:1
## isometric way (a diamond 256 x 128 inside its box); here every pixel of the square is read
## back from the diamond, so the ground can be painted and blended freely and then shown
## through either camera (Game Design 4.7.7).
## Run: --headless --path . --script res://tools/make_ground_tiles.gd

const SRC := "res://assets/ground/sbs_overworld/flat/"
const OUT := "res://assets/ground/sbs_overworld/square/"
const N := 180   # square size in pixels (the diamond's edge is 143 px; a little over keeps detail)

## name -> [sheet, column, row]. Sheets are 3 tiles across, 6 down.
const PICK := {
	"grass": ["Overworld - Terrain 1 - Flat 256x128.png", 0, 1],    # dry olive grass
	"grass2": ["Overworld - Terrain 1 - Flat 256x128.png", 1, 0],   # olive grass, darker
	"earth": ["Overworld - Terrain 1 - Flat 256x128.png", 1, 5],    # bare grey-brown earth
	"sand": ["Overworld - Terrain 1 - Flat 256x128.png", 0, 5],     # dry reddish sand
	"rock": ["Overworld - Terrain 1 - Flat 256x128.png", 0, 2],     # rocky ground
	"rock2": ["Overworld - Terrain 1 - Flat 256x128.png", 2, 1],    # grass with grey stone breaking through
	"cracked": ["Overworld - Terrain 1 - Flat 256x128.png", 2, 5],  # cracked dry earth
	"pale": ["Overworld - Terrain 1 - Flat 256x128.png", 0, 4],     # pale dry grass
	"forest": ["Overworld - Forest - Flat 256x128.png", 2, 0],      # pine wood
	"water": ["Overworld - Water - Flat 256x128.png", 0, 0],        # river water
}


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var sheets := {}
	for name in PICK:
		var p: Array = PICK[name]
		if not sheets.has(p[0]):
			var img := Image.load_from_file(ProjectSettings.globalize_path(SRC + p[0]))
			img.convert(Image.FORMAT_RGB8)
			sheets[p[0]] = img
		var sheet: Image = sheets[p[0]]
		var ox := float(p[1]) * 256.0
		var oy := float(p[2]) * 128.0
		var out := Image.create(N, N, false, Image.FORMAT_RGB8)
		for y in N:
			for x in N:
				# the square's (u, v), kept a pixel and a half inside the diamond's edge so no
				# background colour bleeds in
				var u := 0.012 + 0.976 * (x + 0.5) / N
				var v := 0.012 + 0.976 * (y + 0.5) / N
				var sx := ox + 128.0 + (u - v) * 128.0
				var sy := oy + (u + v) * 64.0
				out.set_pixel(x, y, _bilinear(sheet, sx - 0.5, sy - 0.5))
		out.save_png(ProjectSettings.globalize_path(OUT + name + ".png"))
		print("made ", name)
	quit()


func _bilinear(img: Image, x: float, y: float) -> Color:
	var x0 := int(floor(x))
	var y0 := int(floor(y))
	var fx := x - x0
	var fy := y - y0
	var w := img.get_width() - 1
	var h := img.get_height() - 1
	var a := img.get_pixel(clampi(x0, 0, w), clampi(y0, 0, h))
	var b := img.get_pixel(clampi(x0 + 1, 0, w), clampi(y0, 0, h))
	var c := img.get_pixel(clampi(x0, 0, w), clampi(y0 + 1, 0, h))
	var d := img.get_pixel(clampi(x0 + 1, 0, w), clampi(y0 + 1, 0, h))
	return a.lerp(b, fx).lerp(c.lerp(d, fx), fy)
