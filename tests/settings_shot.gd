extends SceneTree
## Pictures of the settings: the Battle page, the Settings page (top, a row under the mouse,
## scrolled to the bottom), and the panel in a battle.
## Run: --path . --script res://tests/settings_shot.gd -- <folder>

func _initialize() -> void:
	_run.call_deferred()
	create_timer(60.0).timeout.connect(quit)

func _shot(out: String, name: String) -> void:
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(out.path_join(name))

func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	change_scene_to_file("res://scenes/start.tscn")
	for i in 10:
		await process_frame
	var menu = current_scene
	menu._go("battle")
	await create_timer(2.0).timeout
	await _shot(out, "set_battle_page.png")
	menu._settings_from = "battle"
	menu._go("settings")
	await create_timer(2.0).timeout
	await _shot(out, "set_page_top.png")
	# a row under the mouse: its line of explanation shows
	var row: Control = menu.find_child("Messengers", true, false)
	row.mouse_entered.emit()
	await _shot(out, "set_page_hover.png")
	menu._set_scroll.scroll_vertical = 10000
	await create_timer(0.3).timeout
	var row2: Control = menu.find_child("BubbleFont", true, false)
	row2.mouse_entered.emit()
	await _shot(out, "set_page_bottom.png")
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 30:
		await process_frame
	var hud = null
	for n in current_scene.get_children():
		if n is CanvasLayer and "_set_panel" in n:
			hud = n
	hud._set_panel.visible = true
	for i in 10:
		await process_frame
	await _shot(out, "set_panel.png")
	quit()
