extends SceneTree
## A messenger's round (Game Design 5): the general speaks and he waits, he rides (close and on
## the map), he shouts and waits for his words to fade, he rides back and is gone. Also his
## speed against the horse's, and clicking a riding column.
## Run: --path . --script res://tests/messenger_shots.gd -- <folder>
const Rules = preload("res://scripts/rules/rules.gd")

var b
var cam: Camera2D
var out: String


func _initialize() -> void:
	_run.call_deferred()
	create_timer(240.0).timeout.connect(quit)


func _shot(name: String) -> void:
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))


func _run_for(secs: float) -> void:
	var t0: float = b.time
	while b.time - t0 < secs:
		b._step()


func _run() -> void:
	out = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 30:
		await process_frame
	for n in current_scene.find_children("*", "", true, false):
		if n is Camera2D:
			cam = n
		if "units" in n:
			b = n
	b.ais.clear()
	b.paused = true
	var inf = null
	var idx := -1
	for i in b.units.size():
		var u = b.units[i]
		if u.side == 0 and u.name == "Infantry 3":
			inf = u
			idx = i
	b.command({"kind": "move", "unit": idx, "pos": inf.pos + Vector2.from_angle(inf.angle) * 200.0, "angle": inf.angle, "fast": false})
	var c: Dictionary = b.couriers[0]
	print("told: waits %.1f s while the general speaks" % c["wait"])
	cam.position = inf.gen_pos + Vector2(0, -30)
	cam._set_zoom(3.6)
	await _shot("m1_general_speaks")
	_run_for(c["wait"] * 0.6)
	print("still at the general after %.1f s: %s" % [c["wait"], str(c["pos"].distance_to(inf.gen_pos) < 0.5)])
	await _shot("m2_general_still_speaking")
	# riding out
	var t0: float = b.time
	while c["wait"] > 0.0:
		b._step()
	var p0: Vector2 = c["pos"]
	_run_for(4.0)
	var ridden: float = c["pos"].distance_to(p0)
	print("messenger rode %.1f m in 4 s: %.2f m/s (rules %.1f)" % [ridden, ridden / 4.0, Rules.MESSENGER_SPEED])
	_run_for(6.0)
	cam.position = c["pos"]
	cam._set_zoom(3.6)
	await _shot("m3_riding_close")
	for n in current_scene.find_children("*", "", true, false):
		if "_layers" in n:
			for k in n._layers:
				print(k, " visible ", n._layers[k].visible, " n ", n._layers[k].multimesh.visible_instance_count if n._layers[k] is MultiMeshInstance2D else -1)
	print("gen ", inf.gen_pos, " msg ", c["pos"], " cam ", cam.position, " zoom ", b._zoom())
	cam._set_zoom(1.6)
	await _shot("m4_riding_map")
	cam.set_tilted(false)
	await _shot("m5_riding_map_flat")
	cam.set_tilted(true)
	# at the group: he shouts and waits
	while not c["back"]:
		b._step()
	print("shouting: waits %.1f s for his words to fade" % c["wait"])
	cam.position = c["pos"] + Vector2(0, -20)
	cam._set_zoom(3.0)
	await _shot("m6_shouts")
	cam._set_zoom(1.6)
	await _shot("m6b_shouts_map")
	cam.set_tilted(false)
	await _shot("m6c_shouts_map_flat")
	cam.set_tilted(true)
	cam._set_zoom(3.0)
	_run_for(c["wait"] * 0.9)
	await _shot("m7_words_fading_still_there")
	while c["wait"] > 0.0:
		b._step()
	_run_for(3.0)
	cam.position = c["pos"]
	cam._set_zoom(1.6)
	await _shot("m8_riding_back")
	while b.couriers.has(c):
		b._step()
	cam.position = inf.gen_pos
	await _shot("m9_back_gone")
	print("back with his general, and gone from the map: %s" % str(b.couriers.is_empty()))
	quit()
