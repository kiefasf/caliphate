extends SceneTree
## The clouds at several zooms and places, on one sheet (4 across), and each picture alone.
## Run: --path . --script res://tests/cloud_shots.gd -- <folder>

func _initialize() -> void:
	_run.call_deferred()
	create_timer(150.0).timeout.connect(quit)   # never left hanging if a step fails

func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 30:
		await process_frame
	var cam: Camera2D = null
	for n in current_scene.get_children():
		if n is Camera2D:
			cam = n
	var start := Vector2(cam.position)
	var shots: Array = []
	for z in [cam.min_zoom, 1.0, 1.8, 3.0]:
		for k in 4:
			shots.append([start + Vector2(k * 1300.0 - 1900.0, -600.0 + k * 250.0), z])
	var sheet: Image = null
	var i := 0
	for s in shots:
		cam.position = s[0]
		cam._set_zoom(s[1])
		for f in 12:
			await process_frame
		var img := root.get_texture().get_image()
		img.save_png(out.path_join("c%02d_z%.1f.png" % [i, s[1]]))
		img.resize(img.get_width() / 4, img.get_height() / 4)
		if sheet == null:
			sheet = Image.create(img.get_width() * 4, img.get_height() * 4, false, img.get_format())
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i((i % 4) * img.get_width(), (i / 4) * img.get_height()))
		i += 1
	sheet.save_png(out.path_join("sheet.png"))
	quit()
