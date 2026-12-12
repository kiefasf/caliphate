extends Control
## The guidebook (Game Design 13.1): an explorer's book bound in deep brown leather, gilt
## plates on its corners and a gilt rule tooled round its boards, opening in the middle of the
## screen on two parchment pages. Its cover swings open, and its pages turn with a curl across
## the spine, each with the sound of a real page. Ink-brown text, chapter titles in the old
## printed face, a red drop capital to open each chapter, and pictures from the game itself.
##
## Opened from the main menu (Guide) and in battle with F1; alone against the AI the battle
## waits while it is open. Click a page or press the arrows to turn; Esc or F1 closes it.
##
## Each page is drawn once into its own picture (a SubViewport, then left alone), so an open
## book costs two pictures and, while one turns, a few dozen textured strips a frame.

signal closed

const GuideText = preload("res://scripts/ui/guide_text.gd")
const Parchment = preload("res://scripts/ui/parchment.gd")
const DangerBar = preload("res://scripts/ui/danger_bar.gd")
const Rules = preload("res://scripts/rules/rules.gd")
const LEATHER = preload("res://assets/book/leather/Leather030_2K-JPG_Color.jpg")
const LEATHER_N = preload("res://assets/book/leather/Leather030_2K-JPG_NormalGL.jpg")
const PAPER = preload("res://assets/book/parchment/stained-old-parchment-2k.jpg")
const RING = preload("res://assets/book/ornament/gold-ring.png")
const ITALIC = preload("res://assets/fonts/IMFellEnglish-Italic.ttf")
const SH_LEATHER = preload("res://shaders/book_leather.gdshader")
const SH_PAGE = preload("res://shaders/book_page.gdshader")
const SH_PLATE = preload("res://shaders/book_plate.gdshader")
## (with the RPG pack's book sounds as more of each, 13 Dec 2026: "Use all the soundpacks")
const SND_OPEN := [preload("res://assets/book/sounds/book-open.ogg"), preload("res://assets/sounds/rpg/bookOpen.ogg")]
const SND_CLOSE := [preload("res://assets/book/sounds/close-book.ogg"), preload("res://assets/sounds/rpg/bookClose.ogg"),
	preload("res://assets/sounds/rpg/bookPlace1.ogg"), preload("res://assets/sounds/rpg/bookPlace2.ogg"), preload("res://assets/sounds/rpg/bookPlace3.ogg")]
const SND_PAGES := [
	preload("res://assets/book/sounds/pg1.ogg"), preload("res://assets/book/sounds/pg2.ogg"),
	preload("res://assets/book/sounds/pg3.ogg"), preload("res://assets/book/sounds/pg4.ogg"),
	preload("res://assets/book/sounds/pg5.ogg"), preload("res://assets/book/sounds/pg6.ogg"),
	preload("res://assets/sounds/rpg/bookFlip1.ogg"), preload("res://assets/sounds/rpg/bookFlip2.ogg"), preload("res://assets/sounds/rpg/bookFlip3.ogg"),
]

const PAGE := Vector2(600, 830)   # a page, in the book's own units (drawn to fit the screen)
const MARGIN := 24.0              # the leather showing beyond the pages
const INK := Color(0.20, 0.13, 0.07)
const RUBRIC := Color(0.56, 0.14, 0.08)
const GILT := Color(0.88, 0.70, 0.36)
const FLIP_TIME := 0.78
const RIFFLE_TIME := 1.5           # going to a chapter far off: all the pages between turn in about this long
const CONTENTS_AT := Rect2(44, 22, 130, 40)   # the "Contents" word at the top of every left page (page units)
const COVER_TIME := 1.05
const BEND := 1.15                # how much a page curls as it turns (radians across it)

static var _last_spread := 0      # the book opens where it was left

var _pages: Array = []
var _vps: Array = []              # one SubViewport a page
var _links: Array = []            # contents page: [Control, page]
var _cover_front: SubViewport
var _cover_back: SubViewport
var _cover_back_page: TextureRect
var _board_l: ColorRect
var _board_r: ColorRect
var _layer: Control
var _hint: Label
var _spread := 0
var _n_spreads := 1
var _s := 1.0                     # screen pixels per book unit
var _pw := Vector2.ZERO           # a page on the screen
var _book := Rect2()              # the two pages on the screen
var _flip := {}                   # the page turning now
var _queue: Array = []            # turns asked for while one is under way
var _state := "opening"           # opening, open, closing
var _t := 0.0                     # time into the opening or closing
var _hover := 0                   # -1 over the left page, 1 the right
var _hover_t := 0.0
var _frames := 0                  # frames the page pictures have been drawn (they stop at 6)
var _plate_n := 0
var _audio: AudioStreamPlayer


func _ready() -> void:
	position = Vector2.ZERO
	size = get_viewport_rect().size   # (under a CanvasLayer the anchors alone leave it unsized)
	get_viewport().size_changed.connect(func() -> void: size = get_viewport_rect().size)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	Engine.set_meta("book_open", true)
	_pages = GuideText.pages()
	if _pages.size() % 2 == 1:
		_pages.append({"head": "", "blocks": []})
	_n_spreads = _pages.size() / 2
	_spread = clampi(_last_spread, 0, _n_spreads - 1)
	_layout()
	_board_l = _board(1.0)
	_board_r = _board(0.0)
	_board_l.visible = false
	_layer = Control.new()
	_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_layer.draw.connect(_draw_book)
	add_child(_layer)
	_hint = Label.new()
	_hint.text = "Click a page to turn it. Click a chapter to go there, Contents to come back.      Esc closes the book."
	_hint.add_theme_font_override("font", ITALIC)
	_hint.add_theme_font_size_override("font_size", 17)
	_hint.add_theme_color_override("font_color", Color(0.94, 0.88, 0.76, 0.0))
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hint)
	for i in _pages.size():
		_vps.append(_page_viewport(i))
	_cover_front = _cover_viewport(true)
	_cover_back = _cover_viewport(false)
	_audio = AudioStreamPlayer.new()
	_audio.bus = "UI" if AudioServer.get_bus_index("UI") != -1 else "Master"
	add_child(_audio)
	_place()
	resized.connect(_on_resize)
	_play(SND_OPEN[randi() % SND_OPEN.size()], -4.0)


func _exit_tree() -> void:
	Engine.remove_meta("book_open")


func _on_resize() -> void:
	_layout()
	for i in _vps.size():
		_vps[i].size = Vector2i(_pw.round())
	var cs := Vector2i(((PAGE + Vector2(MARGIN, 2.0 * MARGIN)) * _s).round())
	_cover_front.size = cs
	_cover_back.size = cs
	_redraw_pages()
	_place()


## Fits the book to the screen: as large as leaves room round it.
func _layout() -> void:
	var vp := get_viewport_rect().size if size == Vector2.ZERO else size
	var whole := Vector2(2.0 * PAGE.x + 2.0 * MARGIN, PAGE.y + 2.0 * MARGIN)
	_s = minf(vp.y * 0.86 / whole.y, vp.x * 0.94 / whole.x)
	_pw = PAGE * _s
	var c := vp * 0.5 - Vector2(0, 12)
	_book = Rect2(c - Vector2(_pw.x, _pw.y * 0.5), Vector2(2.0 * _pw.x, _pw.y))


func _place() -> void:
	var m := MARGIN * _s
	_board_l.position = _book.position - Vector2(m, m)
	_board_l.size = Vector2(_pw.x + m, _pw.y + 2.0 * m)
	_board_r.position = Vector2(_book.position.x + _pw.x, _book.position.y - m)
	_board_r.size = _board_l.size
	for b in [_board_l, _board_r]:
		(b.material as ShaderMaterial).set_shader_parameter("size", b.size)
		(b.material as ShaderMaterial).set_shader_parameter("tile", 420.0 * _s)
	_hint.position = Vector2(0, _book.end.y + m + 14.0)
	_hint.size = Vector2(size.x, 24)


## A board of the cover: leather, its spine edge shaded into the fold.
func _board(spine: float) -> ColorRect:
	var r := ColorRect.new()
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = SH_LEATHER
	m.set_shader_parameter("leather", LEATHER)
	m.set_shader_parameter("leather_n", LEATHER_N)
	m.set_shader_parameter("spine_side", spine)
	m.set_shader_parameter("offset", Vector2(173.0, 61.0) if spine > 0.5 else Vector2(911.0, 402.0))
	r.material = m
	add_child(r)
	return r


# ================================================================ the pages, drawn once

func _viewport(px: Vector2, design: Vector2) -> SubViewport:
	var v := SubViewport.new()
	v.size = Vector2i(px.round())
	v.size_2d_override = Vector2i(design)
	v.size_2d_override_stretch = true
	v.transparent_bg = true
	v.disable_3d = true
	v.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	v.gui_disable_input = true
	add_child(v)
	return v


func _redraw_pages() -> void:
	_frames = 0
	for v in _vps + [_cover_front, _cover_back]:
		v.render_target_update_mode = SubViewport.UPDATE_ALWAYS


func _page_viewport(i: int) -> SubViewport:
	var v := _viewport(_pw, PAGE)
	var root := Control.new()
	root.size = PAGE
	v.add_child(root)
	var left := i % 2 == 0
	var paper := ColorRect.new()
	paper.size = PAGE
	var m := ShaderMaterial.new()
	m.shader = SH_PAGE
	m.set_shader_parameter("paper", PAPER)
	m.set_shader_parameter("size", PAGE)
	m.set_shader_parameter("spine_right", 1.0 if left else 0.0)
	m.set_shader_parameter("offset", Vector2(fmod(i * 337.0, 1400.0), fmod(i * 571.0, 1300.0)))
	paper.material = m
	root.add_child(paper)
	var page: Dictionary = _pages[i]
	# the running head and the page's number
	if i > 1 and String(page["head"]) != "":
		var head := _label((GuideText.BOOK if left else String(page["head"])).to_upper(), Parchment.TITLE_FONT, 13, Color(INK, 0.62))
		head.add_theme_font_override("font", _spaced(Parchment.TITLE_FONT, 2))
		head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		head.position = Vector2(60, 34)
		head.size = Vector2(PAGE.x - 120, 20)
		root.add_child(head)
		if left:
			# back to the contents from anywhere: one click (_gui_input)
			var back := _label("‹ Contents", ITALIC, 19, RUBRIC)
			back.position = CONTENTS_AT.position + Vector2(14, 6)
			root.add_child(back)
		var deco := Control.new()
		deco.position = Vector2(0, 0)
		deco.size = PAGE
		deco.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var num := i + 1
		deco.draw.connect(func() -> void:
			_rule(deco, Vector2(PAGE.x * 0.5, 60), 150.0, Color(INK, 0.35))
			_page_number(deco, Vector2(PAGE.x * 0.5, PAGE.y - 40), num))
		root.add_child(deco)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	var inner := 54.0   # the spine side
	var outer := 62.0
	box.position = Vector2(outer if left else inner, 84)
	box.size = Vector2(PAGE.x - inner - outer, PAGE.y - 84 - 76)
	root.add_child(box)
	var first := false
	for b in page["blocks"]:
		var n := _block(b, box.size.x, first, i)
		first = b[0] == "h1"
		if n != null:
			box.add_child(n)
	return v


func _label(text: String, font: Font, px: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _spaced(f: Font, px: int) -> FontVariation:
	var v := FontVariation.new()
	v.base_font = f
	v.spacing_glyph = px
	return v


## The text of a paragraph: [r]...[/r] is red ink; the first after a chapter's title opens
## with a red drop capital.
func _rich(text: String, w: float, drop: bool, px := 19) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.custom_minimum_size = Vector2(w, 0)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.horizontal_alignment = HORIZONTAL_ALIGNMENT_FILL
	# (a paragraph's last line, and a paragraph of one line, are not stretched)
	r.justification_flags = TextServer.JUSTIFICATION_WORD_BOUND | TextServer.JUSTIFICATION_KASHIDA | TextServer.JUSTIFICATION_SKIP_LAST_LINE
	r.add_theme_font_override("normal_font", Parchment.BODY_FONT)
	r.add_theme_font_override("italics_font", ITALIC)
	r.add_theme_font_size_override("normal_font_size", px)
	r.add_theme_font_size_override("italics_font_size", px + 1)
	r.add_theme_color_override("default_color", INK)
	r.add_theme_constant_override("line_separation", 3)
	var red := "#%s" % RUBRIC.to_html(false)
	var t := text.replace("[r]", "[color=%s]" % red).replace("[/r]", "[/color]")
	if drop and t.length() > 1 and t[0] != "[":
		t = "[dropcap font=res://assets/fonts/IMFellEnglish-Regular.ttf font_size=62 color=%s margins=0,6,10,0]%s[/dropcap]%s" % [red, t[0], t.substr(1)]
	r.text = t
	return r


func _block(b: Array, w: float, after_title: bool, page_i: int) -> Control:
	match b[0]:
		"title":
			return _title_page(w)
		"contents":
			return _contents(w)
		"h1":
			var v := VBoxContainer.new()
			v.add_theme_constant_override("separation", 2)
			var num := _label("CHAPTER  " + String(b[1]), Parchment.TITLE_FONT, 15, RUBRIC)
			num.add_theme_font_override("font", _spaced(Parchment.TITLE_FONT, 3))
			num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			v.add_child(num)
			var t := _label(String(b[2]), Parchment.TITLE_FONT, 38, INK)
			t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			t.custom_minimum_size = Vector2(w, 0)
			v.add_child(t)
			var fl := Control.new()
			fl.custom_minimum_size = Vector2(w, 22)
			fl.draw.connect(func() -> void: _flourish(fl, Vector2(w * 0.5, 11), 120.0))
			v.add_child(fl)
			return v
		"h2":
			var t := _label(String(b[1]), Parchment.TITLE_FONT, 22, RUBRIC)
			return t
		"p":
			return _rich(String(b[1]), w, after_title)
		"quote":
			var v := VBoxContainer.new()
			v.add_theme_constant_override("separation", 4)
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 14)
			var bar := Control.new()
			bar.custom_minimum_size = Vector2(3, 0)
			bar.draw.connect(func() -> void: bar.draw_rect(Rect2(0, 4, 2, bar.size.y - 8), Color(RUBRIC, 0.7)))
			row.add_child(bar)
			var q := _rich("[i]" + String(b[1]) + "[/i]", w - 20, false, 18)
			row.add_child(q)
			v.add_child(row)
			if String(b[2]) != "":
				var who := _label("~ " + String(b[2]), ITALIC, 16, Color(INK, 0.7))
				who.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
				who.custom_minimum_size = Vector2(w, 0)
				v.add_child(who)
			return v
		"table":
			var v := VBoxContainer.new()
			v.add_theme_constant_override("separation", 3)
			for r in b[1]:
				var row := HBoxContainer.new()
				row.add_theme_constant_override("separation", 6)
				var a := _label(String(r[0]), Parchment.BODY_FONT, 18, INK)
				row.add_child(a)
				var dots := Control.new()
				dots.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				dots.custom_minimum_size = Vector2(20, 22)
				dots.draw.connect(func() -> void:
					var x := 4.0
					while x < dots.size.x - 4.0:
						dots.draw_circle(Vector2(x, dots.size.y * 0.72), 0.9, Color(INK, 0.45))
						x += 7.0)
				row.add_child(dots)
				var c := _label(String(r[1]), ITALIC, 18, RUBRIC.darkened(0.15))
				row.add_child(c)
				v.add_child(row)
			return v
		"plate":
			return _plate(String(b[1]), String(b[2]), w, float(b[3]))
		"sketch":
			return _sketch_block(String(b[1]), String(b[2]), w, float(b[3]))
		"bar":
			var v := VBoxContainer.new()
			var c := Control.new()
			c.custom_minimum_size = Vector2(w, 62)
			var f: float = b[1]
			c.draw.connect(func() -> void:
				DangerBar.paint(c, Rect2(24, 30, w - 48, 16), f * DangerBar.mark() * 2.0, false, 15, true, false))
			v.add_child(c)
			v.add_child(_caption(String(b[2]), w))
			return v
		"gap":
			var g := Control.new()
			g.custom_minimum_size = Vector2(0, float(b[1]))
			return g
	return null


func _caption(text: String, w: float) -> Label:
	var l := _label(text, ITALIC, 16, Color(INK, 0.78))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.custom_minimum_size = Vector2(w, 0)
	return l


## A picture from the game, pasted in as an old coloured plate: a fine double rule round it,
## its number in red and what it shows in italics beneath.
func _plate(pic: String, caption: String, w: float, h: float) -> Control:
	_plate_n += 1
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	var tex: Texture2D = load("res://assets/book/plates/%s.png" % pic)
	var frame := Control.new()
	var aspect := float(tex.get_width()) / float(tex.get_height())
	var ph := minf(h, (w - 16.0) / aspect)
	var pw := ph * aspect
	frame.custom_minimum_size = Vector2(w, ph + 16.0)
	var img := TextureRect.new()
	img.texture = tex
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_SCALE
	img.position = Vector2((w - pw) * 0.5, 8)
	img.size = Vector2(pw, ph)
	var m := ShaderMaterial.new()
	m.shader = SH_PLATE
	img.material = m
	frame.add_child(img)
	frame.draw.connect(func() -> void:
		var r := Rect2(img.position, img.size)
		frame.draw_rect(r.grow(3), Color(0, 0, 0, 0.10))   # (the plate's shadow on the page)
		frame.draw_rect(r.grow(2), Color(INK, 0.85), false, 1.2)
		frame.draw_rect(r.grow(6), Color(INK, 0.45), false, 0.8))
	v.add_child(frame)
	var cap := _rich("[color=#%s]PLATE %s.[/color]  [i]%s[/i]" % [RUBRIC.to_html(false), _roman(_plate_n), caption], w, false, 16)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cap.add_theme_color_override("default_color", Color(INK, 0.8))
	v.add_child(cap)
	return v


func _sketch_block(kind: String, caption: String, w: float, h: float) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	var c := Control.new()
	c.custom_minimum_size = Vector2(w, h)
	c.draw.connect(func() -> void: _sketch(c, kind))
	v.add_child(c)
	v.add_child(_caption(caption, w))
	return v


func _roman(n: int) -> String:
	var vals := [[10, "X"], [9, "IX"], [5, "V"], [4, "IV"], [1, "I"]]
	var s := ""
	for p in vals:
		while n >= p[0]:
			s += p[1]
			n -= p[0]
	return s


## The title page: the gilt ring, the book's name inside it.
func _title_page(w: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(w, 660)
	var ring := TextureRect.new()
	ring.texture = RING
	ring.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ring.size = Vector2(380, 380)
	ring.position = Vector2((w - 380.0) * 0.5, 96)
	ring.modulate = Color(1.0, 0.93, 0.8)
	c.add_child(ring)
	var top := _label("A GUIDE TO THE FIELD", Parchment.TITLE_FONT, 16, Color(INK, 0.75))
	top.add_theme_font_override("font", _spaced(Parchment.TITLE_FONT, 4))
	top.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top.size = Vector2(w, 24)
	top.position = Vector2(0, 30)
	c.add_child(top)
	var t := _label("The\nCommander's\nBook", Parchment.TITLE_FONT, 44, INK)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	t.add_theme_constant_override("line_spacing", -8)
	t.size = Vector2(w, 380)
	t.position = Vector2(0, 96)
	c.add_child(t)
	var sub := _label("Being an account of the two armies, how men fight\nand give way, and the orders a general may give", ITALIC, 19, Color(INK, 0.85))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.size = Vector2(w, 60)
	sub.position = Vector2(0, 506)
	c.add_child(sub)
	var fl := Control.new()
	fl.size = Vector2(w, 20)
	fl.position = Vector2(0, 584)
	fl.draw.connect(func() -> void: _flourish(fl, Vector2(w * 0.5, 10), 90.0))
	c.add_child(fl)
	var by := _label("A GUIDE FOR EVERY COMMANDER", Parchment.TITLE_FONT, 13, Color(RUBRIC, 0.85))
	by.add_theme_font_override("font", _spaced(Parchment.TITLE_FONT, 2))
	by.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	by.size = Vector2(w, 20)
	by.position = Vector2(0, 626)
	c.add_child(by)
	return c


## The contents: each chapter a line, its number in red, dotted to its page. Click to go there.
func _contents(w: float) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	var t := _label("Contents", Parchment.TITLE_FONT, 40, INK)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.custom_minimum_size = Vector2(w, 0)
	v.add_child(t)
	var fl := Control.new()
	fl.custom_minimum_size = Vector2(w, 26)
	fl.draw.connect(func() -> void: _flourish(fl, Vector2(w * 0.5, 12), 110.0))
	v.add_child(fl)
	for ch in GuideText.chapters():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.custom_minimum_size = Vector2(w, 38)
		var n := _label(String(ch[0]), Parchment.TITLE_FONT, 19, RUBRIC)
		n.custom_minimum_size = Vector2(46, 0)
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		n.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(n)
		var nm := _label(String(ch[1]), Parchment.BODY_FONT, 20, INK)
		nm.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(nm)
		var dots := Control.new()
		dots.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		dots.draw.connect(func() -> void:
			var x := 6.0
			while x < dots.size.x - 4.0:
				dots.draw_circle(Vector2(x, dots.size.y * 0.62), 0.9, Color(INK, 0.4))
				x += 7.0)
		row.add_child(dots)
		var pg := _label(str(int(ch[2]) + 1), ITALIC, 19, INK)
		pg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(pg)
		v.add_child(row)
		_links.append([row, int(ch[2])])
	return v


## The book's cover, front (closed) and inside (as it lies open on the left, with the first
## page showing on it).
func _cover_viewport(front: bool) -> SubViewport:
	var design := PAGE + Vector2(MARGIN, 2.0 * MARGIN)
	var v := _viewport(design * _s, design)
	var root := Control.new()
	root.size = design
	v.add_child(root)
	var leather := ColorRect.new()
	leather.size = design
	var m := ShaderMaterial.new()
	m.shader = SH_LEATHER
	m.set_shader_parameter("leather", LEATHER)
	m.set_shader_parameter("leather_n", LEATHER_N)
	m.set_shader_parameter("size", design)
	m.set_shader_parameter("tile", 420.0)
	# the front's spine is on its left; the inside, lying open on the left, has it on its right
	m.set_shader_parameter("spine_side", 0.0 if front else 1.0)
	m.set_shader_parameter("offset", Vector2(911.0, 402.0) if front else Vector2(173.0, 61.0))
	leather.material = m
	root.add_child(leather)
	if not front:
		_cover_back_page = TextureRect.new()
		_cover_back_page.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_cover_back_page.position = Vector2(MARGIN, MARGIN)
		_cover_back_page.size = PAGE
		root.add_child(_cover_back_page)
	var deco := Control.new()
	deco.size = design
	deco.draw.connect(func() -> void:
		var r := Rect2(Vector2.ZERO, design)
		if front:
			_corner_plate(deco, r, 1, 1.0)
			_corner_plate(deco, r, 3, 1.0)
		else:
			_corner_plate(deco, r, 0, 1.0)
			_corner_plate(deco, r, 2, 1.0))
	root.add_child(deco)
	if front:
		var ring := TextureRect.new()
		ring.texture = RING
		ring.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ring.size = Vector2(400, 400)
		ring.position = Vector2((design.x - 400.0) * 0.5 + 6.0, 170)
		root.add_child(ring)
		var t := _label("The\nCommander's\nBook", Parchment.TITLE_FONT, 46, GILT)
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		t.add_theme_constant_override("line_spacing", -8)
		t.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.65))
		t.add_theme_constant_override("shadow_offset_y", 2)
		t.add_theme_constant_override("shadow_offset_x", 1)
		t.size = Vector2(design.x, 400)
		t.position = Vector2(6, 170)
		root.add_child(t)
		var top := _label("A GUIDE TO THE FIELD", Parchment.TITLE_FONT, 18, Color(GILT, 0.9))
		top.add_theme_font_override("font", _spaced(Parchment.TITLE_FONT, 5))
		top.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
		top.add_theme_constant_override("shadow_offset_y", 1)
		top.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		top.size = Vector2(design.x, 30)
		top.position = Vector2(6, 104)
		root.add_child(top)
	return v


# ================================================================ drawing the book

func _process(delta: float) -> void:
	if _frames < 6:
		_frames += 1
		if _frames == 6:   # drawn: the pictures are kept as they are
			for v in _vps + [_cover_front, _cover_back]:
				v.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_t += delta
	var busy := _frames < 6
	match _state:
		"opening":
			if _t < 0.3:
				pass
			elif _flip.is_empty() and not _flip.has("done"):
				_cover_back_page.texture = _vps[2 * _spread].get_texture()
				_flip = {"t": 0.0, "dir": 1, "cover": true, "time": COVER_TIME}
			busy = true
		"closing":
			busy = true
			if _t > 0.32:
				_last_spread = _spread
				closed.emit()
				queue_free()
				return
	if not _flip.is_empty():
		_flip["t"] = minf(1.0, float(_flip["t"]) + delta / float(_flip.get("time", FLIP_TIME)))
		busy = true
		if float(_flip["t"]) >= 1.0:
			_end_flip()
	var want := 0.0
	if _state == "open" and _flip.is_empty() and _can_turn(_hover):
		want = 1.0
	if absf(_hover_t - want) > 0.001:
		_hover_t = move_toward(_hover_t, want, delta * 5.0)
		busy = true
	var a := 1.0
	if _state == "opening":
		a = clampf(_t / 0.3, 0.0, 1.0)
	elif _state == "closing":
		a = 1.0 - clampf(_t / 0.3, 0.0, 1.0)
	modulate.a = a
	_hint.add_theme_color_override("font_color", Color(0.94, 0.88, 0.76, 0.55 if _state == "open" else 0.0))
	if busy:
		_layer.queue_redraw()
		queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.012, 0.005, 0.66))


func _ease(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)


func _tex(i: int) -> Texture2D:
	if i < 0 or i >= _vps.size():
		return null
	return _vps[i].get_texture()


func _draw_book() -> void:
	var ci := _layer
	var m := MARGIN * _s
	var lp := Rect2(_book.position, _pw)
	var rp := Rect2(_book.position + Vector2(_pw.x, 0), _pw)
	var spine := _book.position.x + _pw.x
	var opening := _state == "opening"
	var cover_open := not opening or (not _flip.is_empty() and float(_flip["t"]) > 0.5)
	_board_l.visible = not opening
	# a shadow under the whole book
	var whole := Rect2(_board_l.position, Vector2(_board_l.size.x * 2.0, _board_l.size.y))
	if opening:
		whole = Rect2(_board_r.position, _board_r.size)
	for k in 4:
		ci.draw_rect(whole.grow(3.0 + k * 5.0), Color(0, 0, 0, 0.08))
	# what lies open: left and right
	var left_i := 2 * _spread
	var right_i := 2 * _spread + 1
	var turning: bool = not _flip.is_empty() and not _flip.get("cover", false)
	var peek := 0
	if turning:
		if int(_flip["dir"]) > 0:
			right_i = 2 * int(_flip["to"]) + 1
		else:
			left_i = 2 * int(_flip["to"])
	elif _hover_t > 0.0 and _hover != 0:
		peek = _hover
		if _hover > 0:
			right_i = 2 * _spread + 3
		else:
			left_i = 2 * _spread - 2
	# the page edges: thicker on the side that holds more of the book
	var left_n := clampi(int(round(float(_spread) / float(maxi(_n_spreads - 1, 1)) * 6.0)), 1, 6)
	var right_n := 7 - left_n
	if not opening:
		_stack(ci, lp, -1, left_n)
	_stack(ci, rp, 1, right_n)
	if not opening:
		ci.draw_texture_rect(_tex(left_i), lp, false)
	if not opening or not _flip.is_empty():   # (closed, only the cover shows)
		ci.draw_texture_rect(_tex(right_i), rp, false)
	# the fold
	if not opening or cover_open:
		_spine_shade(ci, spine, lp.position.y, lp.size.y)
	# the ribbon lies across the right page and hangs below the book
	if not opening:
		_ribbon(ci, spine + 22.0 * _s, lp.position.y - 4.0 * _s, lp.end.y + 58.0 * _s)
	# plates on the boards' outer corners
	var bl := Rect2(_board_l.position, _board_l.size)
	var br := Rect2(_board_r.position, _board_r.size)
	if not opening:
		_corner_plate(ci, bl, 0, _s)
		_corner_plate(ci, bl, 2, _s)
	_corner_plate(ci, br, 1, _s)
	_corner_plate(ci, br, 3, _s)
	# the page (or the cover) turning
	if not _flip.is_empty():
		var t := _ease(float(_flip["t"]))
		var th := t * PI
		if _flip.get("cover", false):
			_turn(ci, spine, br.position.y, br.size.x, br.size.y, th, 0.18 * sin(th),
				_cover_front.get_texture(), _cover_back.get_texture(), 1)
		else:
			var d := int(_flip["dir"])
			var front := _tex(2 * _spread + 1) if d > 0 else _tex(2 * _spread)
			var back := _tex(2 * int(_flip["to"])) if d > 0 else _tex(2 * int(_flip["to"]) + 1)
			_turn(ci, spine, lp.position.y, _pw.x, _pw.y, th, BEND * sin(th), front, back, d)
	elif peek != 0:
		var th := 0.16 * _ease(_hover_t)
		var front := _tex(2 * _spread + 1) if peek > 0 else _tex(2 * _spread)
		var back := _tex(2 * _spread + 2) if peek > 0 else _tex(2 * _spread - 1)
		_turn(ci, spine, lp.position.y, _pw.x, _pw.y, th, 2.2 * th, front, back, peek)
	elif opening:
		_turn(ci, spine, br.position.y, br.size.x, br.size.y, 0.0, 0.0,
			_cover_front.get_texture(), _cover_back.get_texture(), 1)


## Page edges beneath a page, stepping out from under it: the thickness of the book.
func _stack(ci: CanvasItem, r: Rect2, side: int, n: int) -> void:
	for k in range(n, 0, -1):
		var o := k * 1.6 * _s
		var rr := Rect2(r.position + Vector2(side * o, o * 0.55), r.size)
		ci.draw_rect(rr, Color(0.86, 0.79, 0.64).darkened(0.05 * k))
		ci.draw_rect(rr, Color(0.35, 0.25, 0.14, 0.35), false, 0.8)


func _spine_shade(ci: CanvasItem, x: float, top: float, h: float) -> void:
	var w := 26.0 * _s
	var cols := PackedColorArray([Color(0, 0, 0, 0), Color(0.08, 0.04, 0.01, 0.42), Color(0.08, 0.04, 0.01, 0.42), Color(0, 0, 0, 0)])
	ci.draw_polygon(PackedVector2Array([Vector2(x - w, top), Vector2(x, top), Vector2(x, top + h), Vector2(x - w, top + h)]),
		PackedColorArray([cols[0], cols[1], cols[1], cols[0]]))
	ci.draw_polygon(PackedVector2Array([Vector2(x, top), Vector2(x + w, top), Vector2(x + w, top + h), Vector2(x, top + h)]),
		PackedColorArray([cols[1], cols[0], cols[0], cols[1]]))
	ci.draw_line(Vector2(x, top), Vector2(x, top + h), Color(0.1, 0.06, 0.02, 0.6), 1.0)


## A crimson silk ribbon, a little twisted, with a forked end.
func _ribbon(ci: CanvasItem, x: float, top: float, bottom: float) -> void:
	var w := 11.0 * _s
	var n := 14
	var pts_l := PackedVector2Array()
	var pts_r := PackedVector2Array()
	var cols := PackedColorArray()
	for k in n + 1:
		var f := float(k) / n
		var y := lerpf(top, bottom, f)
		var sway := sin(f * 3.2 + 0.4) * 5.0 * _s * f
		var twist := 0.75 + 0.25 * cos(f * 6.0)
		pts_l.append(Vector2(x + sway - w * 0.5 * twist, y))
		pts_r.append(Vector2(x + sway + w * 0.5 * twist, y))
		cols.append(Color(0.50, 0.07, 0.07).lightened(0.12 * sin(f * 6.0 + 1.0)))
	for k in n:
		var poly := PackedVector2Array([pts_l[k], pts_r[k], pts_r[k + 1], pts_l[k + 1]])
		ci.draw_polygon(poly, PackedColorArray([cols[k], cols[k], cols[k + 1], cols[k + 1]]))
	# the fork
	var a := pts_l[n]
	var b := pts_r[n]
	ci.draw_polygon(PackedVector2Array([a, b, b + Vector2(0, 10.0 * _s), (a + b) * 0.5 + Vector2(0, 2.0 * _s), a + Vector2(0, 10.0 * _s)]),
		PackedColorArray([cols[n], cols[n], cols[n], cols[n], cols[n]]))
	ci.draw_line(pts_l[0], pts_l[n], Color(0.2, 0.0, 0.0, 0.5), 0.8)
	ci.draw_line(pts_r[0], pts_r[n], Color(0.2, 0.0, 0.0, 0.5), 0.8)


## A gilt metal plate over a corner of a board: an L along both edges, its inner corner cut in a
## curve, an engraved line along it and a rivet. corner: 0 top left, 1 top right, 2 bottom left,
## 3 bottom right. s: pixels per book unit.
func _corner_plate(ci: CanvasItem, r: Rect2, corner: int, s: float) -> void:
	var L := 78.0 * s
	var t := (MARGIN - 3.0) * s
	var sx := 1.0 if corner == 0 or corner == 2 else -1.0
	var sy := 1.0 if corner < 2 else -1.0
	var o := Vector2(r.position.x if sx > 0 else r.end.x, r.position.y if sy > 0 else r.end.y)
	var shape := PackedVector2Array()
	shape.append(o)
	shape.append(o + Vector2(sx * L, 0))
	shape.append(o + Vector2(sx * (L - t * 0.6), sy * t))
	# the inner edge curves in to the corner
	for k in 9:
		var a := float(k) / 8.0 * PI * 0.5
		shape.append(o + Vector2(sx * (t + (L * 0.42) * cos(a) * (1.0 - 0.5 * sin(a))), sy * (t + (L * 0.42) * sin(a) * (1.0 - 0.5 * cos(a)))))
	shape.append(o + Vector2(sx * t, sy * (L - t * 0.6)))
	shape.append(o + Vector2(0, sy * L))
	var cols := PackedColorArray()
	for p in shape:
		var f := clampf(((p - o) * Vector2(sx, sy)).length() / L, 0.0, 1.0)
		cols.append(Color(1.0, 0.86, 0.52).lerp(Color(0.55, 0.38, 0.14), f * 0.9))
	# its shadow on the leather, then the plate
	var sh := PackedVector2Array()
	for p in shape:
		sh.append(p + Vector2(1.5, 2.5) * s)
	ci.draw_colored_polygon(sh, Color(0, 0, 0, 0.35))
	ci.draw_polygon(shape, cols)
	var outline := shape.duplicate()
	outline.append(shape[0])
	ci.draw_polyline(outline, Color(0.32, 0.2, 0.06, 0.9), 1.0 * s, true)
	# an engraved line inside the edge, and a rivet
	var eng := PackedVector2Array()
	for k in range(2, shape.size() - 1):
		eng.append(shape[k].lerp(o, 0.18))
	ci.draw_polyline(eng, Color(0.40, 0.26, 0.08, 0.7), 0.8 * s, true)
	var rv := o + Vector2(sx, sy) * t * 0.62
	ci.draw_circle(rv, 3.0 * s, Color(0.40, 0.26, 0.08))
	ci.draw_circle(rv - Vector2(0.7, 0.7) * s, 2.0 * s, Color(1.0, 0.9, 0.62))


## A page (or the cover) turning about the spine. It bends as it goes, the edge you hold
## leading, so it curls; each strip across it is lit by how it faces you, and its far parts,
## lifted toward you, are drawn a little larger. dir 1: from the right to the left.
func _turn(ci: CanvasItem, spine: float, top: float, w: float, h: float, theta: float, bend: float,
		front: Texture2D, back: Texture2D, dir: int) -> void:
	var n := 26
	var xs := PackedFloat32Array()
	var zs := PackedFloat32Array()
	var angs := PackedFloat32Array()
	var x := 0.0
	var z := 0.0
	xs.append(0.0)
	zs.append(0.0)
	for k in n:
		var s := (k + 0.5) / n
		var a := clampf(theta + bend * s, 0.0, PI)
		angs.append(a)
		x += cos(a) / n
		z += sin(a) / n
		xs.append(x)
		zs.append(z)
	var cy := top + h * 0.5
	var pts_t := PackedVector2Array()
	var pts_b := PackedVector2Array()
	for k in n + 1:
		var p := 1.0 + 0.07 * zs[k]
		var px := spine + dir * xs[k] * w
		pts_t.append(Vector2(px, cy - h * 0.5 * p))
		pts_b.append(Vector2(px, cy + h * 0.5 * p))
	# its shadow on the page it uncovers, beyond its edge
	var lift := sin(theta)
	if lift > 0.01:
		var ex := pts_t[n].x
		var away := signf(ex - spine) if absf(ex - spine) > 1.0 else float(dir)
		var sw := (30.0 + 50.0 * lift) * _s
		var lim := _book.position.x if away < 0 else _book.end.x
		var far := ex + away * sw
		if away > 0:
			far = minf(far, lim)
		else:
			far = maxf(far, lim)
		var c0 := Color(0.05, 0.02, 0.0, 0.32 * lift)
		var c1 := Color(0.05, 0.02, 0.0, 0.0)
		ci.draw_polygon(PackedVector2Array([Vector2(ex, top), Vector2(far, top), Vector2(far, top + h), Vector2(ex, top + h)]),
			PackedColorArray([c0, c1, c1, c0]))
	for k in n:
		var a := angs[k]
		var see_front := cos(a) >= 0.0
		var tex := front if see_front else back
		if tex == null:
			continue
		var s0 := float(k) / n
		var s1 := float(k + 1) / n
		var u0: float
		var u1: float
		if (dir > 0) == see_front:
			u0 = s0
			u1 = s1
		else:
			u0 = 1.0 - s0
			u1 = 1.0 - s1
		var lit := 0.6 + 0.4 * absf(cos(a))
		if not see_front:
			lit *= 0.97
		var c := Color(lit, lit * 0.985, lit * 0.96)
		ci.draw_polygon(PackedVector2Array([pts_t[k], pts_t[k + 1], pts_b[k + 1], pts_b[k]]),
			PackedColorArray([c, c, c, c]),
			PackedVector2Array([Vector2(u0, 0), Vector2(u1, 0), Vector2(u1, 1), Vector2(u0, 1)]), tex)
	# its edges: the paper's thickness catching the light
	if theta > 0.0:
		ci.draw_polyline(pts_t, Color(0.3, 0.2, 0.1, 0.35), 1.0, true)
		ci.draw_polyline(pts_b, Color(0.3, 0.2, 0.1, 0.35), 1.0, true)
		ci.draw_line(pts_t[n], pts_b[n], Color(0.3, 0.2, 0.1, 0.5), 1.2, true)


# ================================================================ ornaments and ink drawings

func _rule(ci: CanvasItem, c: Vector2, w: float, col: Color) -> void:
	ci.draw_line(c - Vector2(w * 0.5, 0), c + Vector2(w * 0.5, 0), col, 0.8, true)


## A printer's flourish: two tapering strokes and a lozenge between them.
func _flourish(ci: CanvasItem, c: Vector2, w: float) -> void:
	for sd in [-1.0, 1.0]:
		var pts := PackedVector2Array()
		for k in 21:
			var f := float(k) / 20.0
			pts.append(c + Vector2(sd * (10.0 + f * w * 0.5), -sin(f * PI) * 2.5 * (1.0 - f)))
		ci.draw_polyline(pts, Color(INK, 0.7), 1.1, true)
		ci.draw_circle(c + Vector2(sd * (14.0 + w * 0.5), 0), 1.6, Color(INK, 0.6))
	ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -5), c + Vector2(6, 0), c + Vector2(0, 5), c + Vector2(-6, 0)]), RUBRIC)


func _page_number(ci: CanvasItem, c: Vector2, n: int) -> void:
	var f: Font = ITALIC
	var t := str(n)
	var tw := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
	ci.draw_string(f, c + Vector2(-tw * 0.5, 6), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(INK, 0.75))
	for sd in [-1.0, 1.0]:
		var p: Vector2 = c + Vector2(sd * (tw * 0.5 + 14.0), 0)
		ci.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -3), p + Vector2(3, 0), p + Vector2(0, 3), p + Vector2(-3, 0)]), Color(RUBRIC, 0.7))


## A line drawn by hand in ink: it wavers a little.
func _ink(ci: CanvasItem, pts: PackedVector2Array, col: Color, w := 1.4, seed := 1.0) -> void:
	var out := PackedVector2Array()
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var steps := maxi(2, int(a.distance_to(b) / 7.0))
		var nrm := (b - a).normalized().orthogonal()
		for k in steps:
			var f := float(k) / steps
			var j := sin(seed * 3.1 + (i + f) * 5.7) * 0.6 + sin(seed * 7.7 + (i + f) * 13.3) * 0.35
			out.append(a.lerp(b, f) + nrm * j)
	out.append(pts[pts.size() - 1])
	ci.draw_polyline(out, col, w, true)


func _ink_block(ci: CanvasItem, r: Rect2, col: Color, ranks := 3, seed := 1.0) -> void:
	ci.draw_rect(r, Color(col, 0.16))
	# hatching, as an engraver shades
	var x := r.position.x + 4.0
	while x < r.end.x:
		var x2 := minf(x + r.size.y * 0.6, r.end.x)
		ci.draw_line(Vector2(x, r.end.y), Vector2(x2, r.end.y - (x2 - x) / 0.6), Color(col, 0.22), 0.8, true)
		x += 6.0
	for k in range(1, ranks):
		var y := r.position.y + r.size.y * k / ranks
		ci.draw_line(Vector2(r.position.x + 2, y), Vector2(r.end.x - 2, y), Color(col, 0.35), 0.7, true)
	_ink(ci, PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y), r.position]), col, 1.5, seed)


func _arrow(ci: CanvasItem, pts: PackedVector2Array, col: Color, w := 1.5, dashed := false, seed := 2.0) -> void:
	if dashed:
		for i in pts.size() - 1:
			var a := pts[i]
			var b := pts[i + 1]
			var dl := a.distance_to(b)
			var f := 0.0
			while f < dl:
				ci.draw_line(a.lerp(b, f / dl), a.lerp(b, minf(f + 6.0, dl) / dl), col, w, true)
				f += 11.0
	else:
		_ink(ci, pts, col, w, seed)
	var tip := pts[pts.size() - 1]
	var d := (tip - pts[pts.size() - 2]).normalized()
	ci.draw_colored_polygon(PackedVector2Array([tip, tip - d * 11.0 + d.orthogonal() * 5.0, tip - d * 8.0, tip - d * 11.0 - d.orthogonal() * 5.0]), col)


func _curve(a: Vector2, c: Vector2, b: Vector2, n := 16) -> PackedVector2Array:
	var out := PackedVector2Array()
	for k in n + 1:
		var f := float(k) / n
		out.append(a.lerp(c, f).lerp(c.lerp(b, f), f))
	return out


func _note(ci: CanvasItem, p: Vector2, text: String, col := INK, px := 15, align := HORIZONTAL_ALIGNMENT_LEFT, w := 200.0) -> void:
	var x := p.x
	if align == HORIZONTAL_ALIGNMENT_CENTER:
		x -= w * 0.5
	elif align == HORIZONTAL_ALIGNMENT_RIGHT:
		x -= w
	ci.draw_string(ITALIC, Vector2(x, p.y), text, align, w, px, Color(col, 0.9))


func _drum(ci: CanvasItem, c: Vector2, r: float, col: Color) -> void:
	ci.draw_circle(c, r, Color(col, 0.18))
	var pts := PackedVector2Array()
	for k in 19:
		pts.append(c + Vector2.from_angle(k / 18.0 * TAU) * r)
	_ink(ci, pts, col, 1.2, c.x)


## The ink drawings, each to explain one rule. Yours in brown ink, his in red.
func _sketch(ci: Control, kind: String) -> void:
	var w := ci.size.x
	var h := ci.size.y
	var ours := INK
	var his := RUBRIC
	match kind:
		"messenger":
			# the general bottom left, the group top right, the messenger's ride between them
			var gen := Vector2(56, h - 58)
			var grp := Rect2(w - 200, 26, 170, 40)
			_ink(ci, PackedVector2Array([gen, gen + Vector2(0, -46)]), ours, 1.6)
			ci.draw_rect(Rect2(gen + Vector2(1, -46), Vector2(24, 15)), Color(ours, 0.55))
			_drum(ci, gen + Vector2(0, 6), 7.0, ours)
			_note(ci, gen + Vector2(0, 34), "the general", ours, 15, HORIZONTAL_ALIGNMENT_CENTER, 120)
			_ink_block(ci, grp, ours, 3, 4.0)
			_note(ci, grp.get_center() + Vector2(0, 5), "the group", ours, 15, HORIZONTAL_ALIGNMENT_CENTER, 160)
			var shout := grp.position + Vector2(grp.size.x * 0.5, grp.size.y + 40)
			var path := _curve(gen + Vector2(14, -4), Vector2(w * 0.42, h - 30), shout)
			_arrow(ci, path, ours, 1.3, true)
			var mid := path[path.size() / 2]
			_drum(ci, mid, 5.0, ours)
			_note(ci, mid + Vector2(0, 26), "the messenger, %s m a second" % GuideText._n(Rules.MESSENGER_SPEED), ours, 15, HORIZONTAL_ALIGNMENT_CENTER, 260)
			# his shout, and the order passing down the ranks
			for k in 3:
				var r := 8.0 + k * 6.0
				ci.draw_arc(shout + Vector2(0, -8), r, -PI * 0.8, -PI * 0.2, 10, Color(ours, 0.55 - k * 0.12), 1.0, true)
			_note(ci, shout + Vector2(16, 6), "shouts within %s m" % GuideText._n(Rules.SHOUT_DIST), ours, 15)
			_note(ci, grp.position + Vector2(-12, 26), "%s s down the ranks" % GuideText._n(Rules.ORDER_DELAY), ours, 14, HORIZONTAL_ALIGNMENT_RIGHT, 170)
		"edges":
			var r := Rect2(w * 0.5 - 110, h * 0.5 - 30, 220, 60)
			_ink_block(ci, r, ours, 4, 3.0)
			_note(ci, r.get_center() + Vector2(0, 5), "your group", ours, 15, HORIZONTAL_ALIGNMENT_CENTER, 200)
			var c := r.get_center()
			_arrow(ci, PackedVector2Array([Vector2(c.x, 8), Vector2(c.x, r.position.y - 6)]), his, 1.8)
			_note(ci, Vector2(c.x + 12, 24), "front  %s" % GuideText._n(Rules.KILL["front"]), his, 16)
			_arrow(ci, PackedVector2Array([Vector2(8, c.y), Vector2(r.position.x - 6, c.y)]), his, 1.8)
			_note(ci, Vector2(6, c.y - 10), "side  %s" % GuideText._n(Rules.KILL["side"]), his, 16)
			_arrow(ci, PackedVector2Array([Vector2(w - 8, c.y), Vector2(r.end.x + 6, c.y)]), his, 1.8)
			_note(ci, Vector2(w - 6, c.y - 10), "side  %s" % GuideText._n(Rules.KILL["side"]), his, 16, HORIZONTAL_ALIGNMENT_RIGHT, 120)
			_arrow(ci, PackedVector2Array([Vector2(c.x, h - 8), Vector2(c.x, r.end.y + 6)]), his, 2.4)
			_note(ci, Vector2(c.x + 12, h - 16), "rear  %s" % GuideText._n(Rules.KILL["rear"]), his, 16)
			_note(ci, Vector2(c.x - 14, 24), "the enemy", ours, 14, HORIZONTAL_ALIGNMENT_RIGHT, 120)
		"fallback":
			var e := Rect2(w * 0.5 - 90, 10, 180, 30)
			_ink_block(ci, e, his, 3, 5.0)
			var old := Rect2(w * 0.5 - 90, 48, 180, 30)
			ci.draw_rect(old, Color(ours, 0.35), false, 1.0)
			_note(ci, old.position + Vector2(old.size.x + 10, 20), "where they stood", ours, 14)
			var now := Rect2(w * 0.5 - 90, h - 44, 180, 30)
			_ink_block(ci, now, ours, 3, 6.0)
			_arrow(ci, PackedVector2Array([old.get_center() + Vector2(0, 18), now.get_center() + Vector2(0, -20)]), ours, 1.3, true)
			_note(ci, Vector2(w * 0.5 + 12, h * 0.5 + 10), "%d m back" % roundi(Rules.RUN_BACK), ours, 15)
			_note(ci, now.position + Vector2(now.size.x + 10, 20), "re-form, %d s" % roundi(Rules.REFORM_TIME), ours, 14)
		"u":
			# our U: the ends where they stood, the centre drawn back; he has followed in and
			# stands against the centre (6.4b)
			var y0 := 40.0
			var yb := h - 34.0
			var e := Rect2(w * 0.5 - 70, yb - 8 - 34 - 1, 140, 34)
			_ink_block(ci, e, his, 3, 7.0)
			_note(ci, e.get_center() + Vector2(0, 5), "the enemy", his, 14, HORIZONTAL_ALIGNMENT_CENTER, 140)
			_arrow(ci, PackedVector2Array([Vector2(w * 0.5, y0 + 4), Vector2(w * 0.5, e.position.y - 34)]), his, 1.4, true)
			_note(ci, Vector2(w * 0.5 + 8, y0 + 18), "the enemy comes in", his, 14)
			var lx := w * 0.5 - 170
			var rx := w * 0.5 + 170
			_ink_block(ci, Rect2(lx - 30, y0, 40, 16), ours, 2, 1.0)
			_ink_block(ci, Rect2(rx - 10, y0, 40, 16), ours, 2, 2.0)
			_ink_block(ci, Rect2(lx - 6, y0 + 22, 14, yb - y0 - 22), ours, 1, 3.0)
			_ink_block(ci, Rect2(rx - 8, y0 + 22, 14, yb - y0 - 22), ours, 1, 4.0)
			_ink_block(ci, Rect2(lx + 14, yb - 8, rx - lx - 36, 14), ours, 1, 5.0)
			_note(ci, Vector2(w * 0.5, yb + 26), "your centre, facing them", ours, 14, HORIZONTAL_ALIGNMENT_CENTER, 220)
			# the ends close in files: those beside him step in to his flank; the rest walk down
			# their lane to behind his rear rank, then along it to his middle (no swinging)
			var lane := e.position.y - 12.0
			for sg in [-1.0, 1.0]:
				var x_arm: float = (lx + 18.0) if sg < 0.0 else (rx - 18.0)
				var x_edge: float = e.position.x if sg < 0.0 else e.end.x
				_arrow(ci, PackedVector2Array([Vector2(x_arm, y0 + 26), Vector2(x_arm, lane), Vector2(w * 0.5 + sg * 22.0, lane)]), ours, 1.5)
				_arrow(ci, PackedVector2Array([Vector2(x_arm, e.get_center().y + 6), Vector2(x_edge + sg * 6.0, e.get_center().y + 6)]), ours, 1.5)
			_note(ci, Vector2(lx - 40, 22), "the ends close, in files", ours, 14)
		"gap":
			var y_e := 36.0
			var y_o := h - 60.0
			var bw := 110.0
			var xs := [w * 0.5 - 170, w * 0.5, w * 0.5 + 170]
			for k in 3:
				var dy := 34.0 if k == 1 else 0.0   # his centre pushes ahead
				_ink_block(ci, Rect2(xs[k] - bw * 0.5, y_e + dy, bw, 24), his, 2, k + 1.0)
				var back := 26.0 if k == 1 else 0.0   # ours steps back
				_ink_block(ci, Rect2(xs[k] - bw * 0.5, y_o + back, bw, 24), ours, 2, k + 9.0)
			ci.draw_rect(Rect2(xs[1] - bw * 0.5, y_o, bw, 24), Color(ours, 0.4), false, 1.0)
			_note(ci, Vector2(xs[1], y_e + 34 + 40), "the enemy presses on", his, 14, HORIZONTAL_ALIGNMENT_CENTER, 200)
			_note(ci, Vector2(xs[1], y_o + 17), "you step back", ours, 14, HORIZONTAL_ALIGNMENT_CENTER, 200)   # (inside where it stood)
			# the riders slip through the gap at his side and behind him
			var start := Vector2(xs[2] + bw * 0.5 + 34, y_o + 4)
			for k in 4:
				_drum(ci, start + Vector2(k * 13.0 - 20.0, 26), 5.5, ours)
			var gapx: float = (xs[1] + xs[2]) * 0.5
			_arrow(ci, _curve(start, Vector2(gapx + 30, y_e + 70), Vector2(gapx - 10, y_e + 50)), ours, 1.4, true)
			_arrow(ci, _curve(Vector2(gapx - 10, y_e + 48), Vector2(gapx - 20, y_e + 10), Vector2(xs[1] + 20, y_e + 24)), ours, 1.4, true)
			_note(ci, Vector2(gapx + 16, y_e + 92), "the gap", ours, 14)
			_note(ci, start + Vector2(-30, 52), "your riders", ours, 14)


# ================================================================ turning the pages

func _can_turn(side: int) -> bool:
	if side > 0:
		return _spread < _n_spreads - 1
	if side < 0:
		return _spread > 0
	return false


## Turns to a spread: one page turning, from where you are straight to there.
func _turn_to(to: int, time := FLIP_TIME) -> void:
	to = clampi(to, 0, _n_spreads - 1)
	if to == _spread:
		return
	if not _flip.is_empty():
		if _queue.size() < 3:
			_queue.append([to, time])
		return
	_flip = {"t": 0.0, "dir": 1 if to > _spread else -1, "to": to, "time": time}
	_play(SND_PAGES[randi() % SND_PAGES.size()], -5.0 if time >= FLIP_TIME else -9.0)


## Goes to a far spread (a chapter from the contents, or back to them): every page between
## turns, quickly, one after another, as when you riffle through a book to find a place.
func _riffle_to(to: int) -> void:
	to = clampi(to, 0, _n_spreads - 1)
	if to == _spread or not _flip.is_empty():
		return
	var n := absi(to - _spread)
	var step := 1 if to > _spread else -1
	var time := FLIP_TIME if n == 1 else clampf(RIFFLE_TIME / n, 0.16, 0.42)
	_queue.clear()
	for k in range(2, n + 1):
		_queue.append([_spread + step * k, time])
	_turn_to(_spread + step, time)


func _end_flip() -> void:
	if _flip.get("cover", false):
		_state = "open"
	else:
		_spread = int(_flip["to"])
		_last_spread = _spread
	_flip = {}
	_layer.queue_redraw()
	if not _queue.is_empty():
		var nxt: Array = _queue.pop_front()
		_turn_to(int(nxt[0]), float(nxt[1]))


func close_book() -> void:
	if _state == "closing":
		return
	_state = "closing"
	_t = 0.0
	_play(SND_CLOSE[randi() % SND_CLOSE.size()], -4.0)


func _play(stream: AudioStream, db: float) -> void:
	if _audio == null:
		return
	_audio.stream = stream
	_audio.volume_db = db
	_audio.play()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var p: Vector2 = event.position
		var on := _book.grow(MARGIN * _s).has_point(p)
		_hover = 0 if not on else (1 if p.x > _book.get_center().x else -1)
	if event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		accept_event()
		if _state != "open":
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_turn_to(_spread + 1)
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_turn_to(_spread - 1)
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var p := mb.position
		if not _book.grow(MARGIN * _s).has_point(p):
			close_book()   # a click beside the book puts it away
			return
		# the contents: each line goes to its chapter
		if _spread == 0 and p.x > _book.get_center().x:
			var q := (p - Vector2(_book.get_center().x, _book.position.y)) / _s
			for l in _links:
				if (l[0] as Control).get_global_rect().has_point(q):
					_riffle_to(int(l[1]) / 2)
					return
		# "Contents" at the top of the left page: back to them
		if _spread > 0 and p.x < _book.get_center().x and CONTENTS_AT.has_point((p - _book.position) / _s):
			_riffle_to(0)
			return
		_turn_to(_spread + (1 if p.x > _book.get_center().x else -1))


func _input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed:
		return
	match k.keycode:
		KEY_ESCAPE, KEY_F1:
			if not k.echo:
				close_book()
		KEY_RIGHT, KEY_D, KEY_PAGEDOWN:
			if _state == "open":
				_turn_to(_spread + 1)
		KEY_LEFT, KEY_A, KEY_PAGEUP:
			if _state == "open":
				_turn_to(_spread - 1)
		KEY_HOME:
			if _state == "open":
				_riffle_to(0)
		_:
			return
	get_viewport().set_input_as_handled()
