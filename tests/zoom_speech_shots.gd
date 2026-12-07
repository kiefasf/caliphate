extends SceneTree
## Bubbles shrinking as you zoom out, and subtitles once their words are too small (Game Design 5.1).
## Run: --path . --script res://tests/zoom_speech_shots.gd -- <folder>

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
	var arch = null
	var mob = null
	for u in b.units:
		if u.side == 0 and u.type == "archers":
			arch = u
		if u.side == 0 and u.type == "mobile":
			mob = u
	hud.speech_mode = "bubbles"
	cam.position = inf.pos + Vector2(0, 40)
	for z in [2.4, 1.6, 1.2, 0.8]:
		cam._set_zoom(z)
		b.speech.clear()
		b.speech.append({"text": "Ride to Infantry 3. Tell them: Forward, at the quick step!", "unit": inf, "courier": null, "at": b.time, "life": 60.0})
		b.speech.append({"text": "Ride to the horse. Tell them: Charge them!", "unit": mob, "courier": null, "at": b.time, "life": 60.0})
		b.speech.append({"text": "Archers 1! Shields up! Make the wall!", "unit": arch, "courier": null, "at": b.time, "life": 60.0})
		for k in 8:
			await process_frame
		root.get_texture().get_image().save_png(out.path_join("zoom_%s.png" % str(z)))
	quit()
