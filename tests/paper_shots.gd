extends SceneTree
## The same speech bubble on each paper: white and the parchments (Game Design 5.1).
## Run: --path . --script res://tests/paper_shots.gd -- <folder>

func _initialize() -> void:
	_run.call_deferred()
	create_timer(120.0).timeout.connect(quit)


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 30:
		await process_frame
	var cam: Camera2D = null
	var b = null
	var hud = null
	for n in current_scene.get_children():
		if n is Camera2D:
			cam = n
		if "units" in n:
			b = n
		if "speech_mode" in n:
			hud = n
	b.ais.clear()
	b.paused = true
	var inf = null
	for u in b.units:
		if u.side == 0 and u.name == "Infantry 3":
			inf = u
	cam.position = inf.gen_pos + Vector2(0, -60)
	cam._set_zoom(2.2)
	hud.set_bubble_font(0)
	for i in hud.BUBBLE_PAPERS.size():
		hud.set_bubble_paper(i)
		b.speech.clear()
		b.speech.append({"text": "Ride to Infantry 3. Tell them: Forward, at the quick step!", "unit": inf, "courier": null, "at": b.time, "life": 60.0})
		for k in 6:
			await process_frame
		root.get_texture().get_image().save_png(out.path_join("paper_%d.png" % i))
	quit()
