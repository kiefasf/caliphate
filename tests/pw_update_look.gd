extends SceneTree
## The menu while an update downloads: pictures as the bar fills; it quits before the setup would start.
func _initialize() -> void:
	change_scene_to_file("res://scenes/paint_menu.tscn")
	await create_timer(1.0).timeout
	var m = current_scene
	m.updater._size = 153512960
	m._found("0.1", "https://github.com/kiefasf/warstrategy-painted-world/releases/download/v0.1/Painted-World-setup.exe", true)
	m._update()
	var out: String = OS.get_cmdline_user_args()[0]
	for i in 12:
		await create_timer(0.4).timeout
		print(i, " ", m.update_text.text, "  bar ", m.update_bar.value)
		root.get_texture().get_image().save_png(out % i)
		if m.update_bar.value >= 100.0:
			break
	if m.updater._pid > 0:
		OS.kill(m.updater._pid)
	quit()
