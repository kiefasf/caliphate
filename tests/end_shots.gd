extends SceneTree
## Pictures of the end screen (8.7): a battle ended by every enemy group running off (a victory), and one
## lost the same way (a defeat). Run in a window: --path . --resolution 1600x900 --script res://tests/end_shots.gd -- OUT_DIR

var b


func _initialize() -> void:
	_run.call_deferred()
	create_timer(120.0).timeout.connect(quit)


func _end(side: int, out: String, name: String) -> void:
	b.start(4242)
	b.paused = false
	for i in 20:
		await process_frame
	for u in b.units:
		if u.side == side:
			u.men *= 0.62
			u.dead = u.max_men * 0.38 * 0.3
			u.wounded = u.max_men * 0.38 * 0.7
			u.state = "routing"
			u.fleeing = true
	for i in 30:
		await process_frame
	await create_timer(0.6).timeout
	get_root().get_texture().get_image().save_png(out + "/%s_mid.png" % name)
	await create_timer(3.0).timeout
	get_root().get_texture().get_image().save_png(out + "/%s.png" % name)
	print("%s: winner %d, ended %s" % [name, b.winner, b.ended()])


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 30:
		await process_frame
	for n in current_scene.get_children():
		if "units" in n:
			b = n
	await _end(1 - b.me, out, "victory")
	await _end(b.me, out, "defeat")
	quit()
