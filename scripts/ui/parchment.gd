extends RefCounted
## Parchment look for interface panels, made in code (no image files needed):
## warm paper with grain, uneven tone, fibres, and darker aged edges.
## Buttons and number boxes are styled as ink on paper.

const INK := Color("3b2611")
const PAPER := Color(0.92, 0.85, 0.67)
const _AMIRI = preload("res://assets/fonts/Amiri-Regular.ttf")         # readable classical serif, also Arabic
const _AMIRI_BOLD = preload("res://assets/fonts/Amiri-Bold.ttf")
const TITLE_FONT = preload("res://assets/fonts/IMFellEnglish-Regular.ttf")  # old hand-printed look for titles

static var _texture: Texture2D
static var BODY_FONT: Font = _tight(_AMIRI)
static var BOLD_FONT: Font = _tight(_AMIRI_BOLD)


## Amiri leaves very tall gaps between lines (room for Arabic marks); pull them in.
static func _tight(base: Font) -> FontVariation:
	var v := FontVariation.new()
	v.base_font = base
	v.spacing_top = -3
	v.spacing_bottom = -5
	return v


## The paper image, made once and shared.
static func texture() -> Texture2D:
	if _texture != null:
		return _texture
	var w := 512
	var h := 512
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)

	var broad := FastNoiseLite.new()        # large blotches of uneven tone
	broad.seed = 11
	broad.frequency = 0.006
	broad.fractal_octaves = 4
	var grain := FastNoiseLite.new()        # fine paper grain
	grain.seed = 23
	grain.frequency = 0.25
	grain.fractal_octaves = 2
	var fibre := FastNoiseLite.new()        # long thin fibres, stretched sideways
	fibre.seed = 37
	fibre.frequency = 0.02
	fibre.fractal_octaves = 3

	for y in h:
		for x in w:
			var b := broad.get_noise_2d(x, y)
			var g := grain.get_noise_2d(x, y)
			var f := fibre.get_noise_2d(x * 0.15, y * 3.0)
			var tone := 1.0 + b * 0.10 + g * 0.035 + absf(f) * -0.05
			var c := Color(PAPER.r * tone, PAPER.g * tone, PAPER.b * (tone - 0.02), 1.0)
			img.set_pixel(x, y, c)
	_texture = ImageTexture.create_from_image(img)
	return _texture


## A panel background: the paper, tiled, with a darker burnt rim drawn by a border.
static func panel_style() -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = texture()
	sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH   # (tiled, the paper showed a seam)
	sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
	sb.set_content_margin_all(16)
	return sb


## Draw this on top of a panel (connect to its draw signal) for aged, darkened edges.
static func draw_edges(ci: Control) -> void:
	var s := ci.size
	var steps := 14
	for i in steps:
		var t := float(i) / steps
		var col := Color(0.35, 0.2, 0.06, 0.10 * (1.0 - t) * (1.0 - t))
		var inset := t * 22.0
		ci.draw_rect(Rect2(Vector2(inset, inset), s - Vector2(inset, inset) * 2.0), col, false, 2.0)
	ci.draw_rect(Rect2(Vector2.ZERO, s), Color(0.29, 0.17, 0.06, 0.9), false, 2.0)


## Ink-on-paper styles for buttons, number boxes and separators.
static func theme() -> Theme:
	var t := Theme.new()
	t.default_font = BODY_FONT
	t.default_font_size = 17
	t.set_color("font_color", "Label", INK)
	t.set_font("font", "Button", BOLD_FONT)

	var normal := _flat(Color(0.55, 0.38, 0.18, 0.12), Color(0.29, 0.17, 0.06, 0.7))
	var hover := _flat(Color(0.55, 0.38, 0.18, 0.25), Color(0.29, 0.17, 0.06, 0.9))
	var pressed := _flat(Color(0.45, 0.28, 0.12, 0.45), INK)
	pressed.set_border_width_all(2)
	var disabled := _flat(Color(0.55, 0.38, 0.18, 0.05), Color(0.29, 0.17, 0.06, 0.25))
	t.set_stylebox("normal", "Button", normal)
	t.set_stylebox("hover", "Button", hover)
	t.set_stylebox("pressed", "Button", pressed)
	t.set_stylebox("hover_pressed", "Button", pressed)
	t.set_stylebox("disabled", "Button", disabled)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		t.set_color(state, "Button", INK)
	t.set_color("font_disabled_color", "Button", Color(0.23, 0.15, 0.07, 0.4))

	var field := _flat(Color(1.0, 0.97, 0.88, 0.55), Color(0.29, 0.17, 0.06, 0.7))
	t.set_stylebox("normal", "LineEdit", field)
	t.set_stylebox("focus", "LineEdit", _flat(Color(1.0, 0.98, 0.9, 0.8), INK))
	t.set_stylebox("read_only", "LineEdit", _flat(Color(1.0, 0.97, 0.88, 0.2), Color(0.29, 0.17, 0.06, 0.3)))
	t.set_color("font_color", "LineEdit", INK)
	t.set_color("font_uneditable_color", "LineEdit", Color(0.23, 0.15, 0.07, 0.4))
	t.set_color("caret_color", "LineEdit", INK)

	var line := StyleBoxLine.new()
	line.color = Color(0.29, 0.17, 0.06, 0.45)
	line.thickness = 1
	t.set_stylebox("separator", "HSeparator", line)
	return t


static func _flat(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb
