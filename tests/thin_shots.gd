extends SceneTree
## Map boxes thinner with losses: your groups at 100%, 85%, 60%, 35% and 12% of their men.
## Run: --path . --script res://tests/thin_shots.gd -- <folder>

func _initialize() -> void:
	_run.call_deferred()
	create_timer(120.0).timeout.connect(quit)


func _shot(out: String, name: String) -> void:
	for i in 8:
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
	for n in current_scene.get_children():
		if n is Camera2D:
			cam = n
		if "units" in n:
			b = n
	b.ais.clear()
	b.paused = true
	var share := [1.0, 0.85, 0.6, 0.35, 0.12, 1.0, 0.85, 0.6, 0.35, 0.12]
	var k := 0
	var mid := Vector2.ZERO
	var cnt := 0
	for u in b.units:
		if u.side == 0:
			u.men = u.max_men * share[k % share.size()]
			print("%s  %d / %d men" % [u.name, int(u.men), int(u.max_men)])
			k += 1
			mid += u.pos
			cnt += 1
	cam.position = mid / cnt
	cam._set_zoom(1.0)
	await _shot(out, "thin_near")
	cam._set_zoom(0.5)
	await _shot(out, "thin_far")
	cam._set_zoom(2.4)
	await _shot(out, "thin_close")
	cam.set_tilted(false)
	await _shot(out, "thin_close_flat")
	quit()
