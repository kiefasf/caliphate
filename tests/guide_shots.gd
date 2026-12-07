extends SceneTree
## Pictures of the guidebook (Game Design 13.1): closed, its cover opening, every spread, and a
## page caught mid-turn. Run: --path . --script res://tests/guide_shots.gd -- <folder> [spreads]

const Guidebook = preload("res://scripts/ui/guidebook.gd")

func _initialize() -> void:
	_run.call_deferred()
	create_timer(120.0).timeout.connect(quit)

func _shot(out: String, name: String) -> void:
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))

func _wait(s: float) -> void:
	await create_timer(s).timeout

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	change_scene_to_file("res://scenes/start.tscn")
	for i in 20:
		await process_frame
	Guidebook._last_spread = 0
	var g = Guidebook.new()
	current_scene.add_child(g)
	await _wait(0.28)
	await _shot(out, "b0_closed")
	await _wait(0.55)
	await _shot(out, "b1_cover_turning")
	await _wait(1.2)
	await _shot(out, "b2_spread0")
	g._turn_to(1)
	await _wait(0.36)
	await _shot(out, "b3_page_turning")
	await _wait(0.8)
	for s in range(1, g._n_spreads):
		if s > 1:
			g._turn_to(s)
			await _wait(1.0)
		await _shot(out, "s%02d" % s)
	quit()
