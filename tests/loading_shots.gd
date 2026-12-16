extends SceneTree
## The loading bar before a battle (17 Dec 2026): pictures of it as it fills, and how long each view takes; then the
## battle as it opens, with both armies drawn.
## Run: --path . --resolution 1600x900 --script res://tests/loading_shots.gd -- <folder>


func _initialize() -> void:
	_run.call_deferred()
	create_timer(120.0).timeout.connect(quit)


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	Engine.set_meta("loading_test", true)
	var t0 := Time.get_ticks_msec()
	change_scene_to_file("res://scenes/battle.tscn")
	var k := 0
	var last := ""
	var gone := false
	while Time.get_ticks_msec() - t0 < 60000:
		await process_frame
		var ld = null
		if current_scene != null:
			for n in current_scene.get_children():
				if n.get_script() != null and str(n.get_script().resource_path).ends_with("loading.gd"):
					ld = n
		if ld == null:
			if current_scene != null and Time.get_ticks_msec() - t0 > 1500:
				gone = true
				break
			continue
		if ld._words != last:
			last = ld._words
			print("%.2f s  %s" % [(Time.get_ticks_msec() - t0) / 1000.0, last])
			k += 1
			for i in 3:
				await process_frame
			root.get_texture().get_image().save_png(out.path_join("load_%d.png" % k))
	print("%.2f s  loading done: %s" % [(Time.get_ticks_msec() - t0) / 1000.0, gone])
	for i in 10:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join("opened.png"))
	quit()
