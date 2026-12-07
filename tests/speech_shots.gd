extends SceneTree
## The words of an order (Game Design 5.1) in pictures: the general telling his messenger, the
## messenger shouting it to the group, the general shouting himself, and the same as subtitles.
## Run: --path . --script res://tests/speech_shots.gd -- <folder>

func _initialize() -> void:
	_run.call_deferred()
	create_timer(120.0).timeout.connect(quit)


func _shot(out: String, name: String) -> void:
	for i in 6:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))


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
	b.messengers = true
	var inf = null
	var arch = null
	var mob = null
	for u in b.units:
		if u.side == 0 and u.name == "Infantry 3":
			inf = u
		if u.side == 0 and u.type == "archers":
			arch = u
		if u.side == 0 and u.type == "mobile":
			mob = u
	hud.speech_mode = "bubbles"
	cam.position = inf.pos - inf.facing() * 60.0
	cam._set_zoom(2.2)
	b.command({"kind": "move", "unit": inf.id, "pos": inf.pos + inf.facing() * 80.0, "angle": inf.angle, "fast": true})
	b.command({"kind": "attack", "unit": mob.id, "target": b.units[b.units.size() - 1].id, "fast": true})
	await _shot(out, "s1_general_tells_messenger")
	# the messenger reaches the group and shouts it
	for i in 200:
		b.advance(0.1)
		var arrived := false
		for s in b.speech:
			if s["courier"] != null and s["unit"] == inf:
				arrived = true
		if arrived:
			break
	await _shot(out, "s2_messenger_shouts")
	b.messengers = false
	b.command({"kind": "shield", "unit": arch.id, "on": true})
	await _shot(out, "s3_general_shouts_himself")
	hud.speech_mode = "bubbles"
	cam._set_zoom(0.6)   # too far out for bubbles: the subtitles show instead
	await _shot(out, "s4_subtitles")
	quit()
