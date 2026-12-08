extends SceneTree
## The guide's contents work as links: a chapter clicked in the contents riffles there, and
## "Contents" at the top of any left page riffles back. Clicks are made as the mouse makes them.
## Run: --path . --resolution 1600x900 --script res://tests/guide_riffle.gd -- <folder>

const Guidebook = preload("res://scripts/ui/guidebook.gd")
const GuideText = preload("res://scripts/ui/guide_text.gd")

var bad := 0


func _initialize() -> void:
	_run.call_deferred()
	create_timer(90.0).timeout.connect(func():
		print("FAIL: gave up")
		quit(1))


func _shot(out: String, name: String) -> void:
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))


func _wait(s: float) -> void:
	await create_timer(s).timeout


func _click(g, p: Vector2) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = p
	g._gui_input(e)


func check(what: String, ok: bool) -> void:
	print("%s: %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		bad += 1


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	change_scene_to_file("res://scenes/start.tscn")
	for i in 20:
		await process_frame
	Guidebook._last_spread = 0
	var g = Guidebook.new()
	current_scene.add_child(g)
	await _wait(2.2)
	check("the book opens on the contents", g._spread == 0 and g._state == "open")
	# a chapter far on: "The U" (its page from the contents)
	var target := -1
	for l in g._links:
		var ch: Array = GuideText.chapters().filter(func(c): return int(c[2]) == int(l[1]))[0]
		if String(ch[1]) == "The U":
			target = int(l[1])
			var r: Rect2 = (l[0] as Control).get_global_rect()
			_click(g, Vector2(g._book.get_center().x, g._book.position.y) + r.get_center() * g._s)
	check("clicked The U in the contents", target > 0)
	await _wait(0.5)
	await _shot(out, "r1_riffling")
	check("riffling: several pages still to turn", g._queue.size() >= 2)
	await _wait(2.5)
	check("arrived at The U (page %d)" % (target + 1), g._spread == target / 2)
	await _shot(out, "r2_at_the_u")
	# back: the word at the top of the left page
	var word: Rect2 = Guidebook.CONTENTS_AT
	_click(g, g._book.position + word.get_center() * g._s)
	await _wait(2.8)
	check("Contents at the top of the page went back to the contents", g._spread == 0)
	await _shot(out, "r3_back")
	# one spread on, one click still a single turn
	_click(g, g._book.position + Vector2(g._book.size.x * 0.75, g._book.size.y * 0.9))
	await _wait(1.0)
	check("a click on the page still turns one page", g._spread == 1)
	print("VERDICT: %s" % ("PASS" if bad == 0 else "FAIL"))
	quit(0 if bad == 0 else 1)
