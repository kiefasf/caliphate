extends SceneTree
## Esc in a saved world: the pause menu opens, and "Save and go to the menu" writes where the robot is.
func _initialize() -> void:
	var w = root.get_node("World")
	await create_timer(1.0).timeout
	var slot: String = w.new_save("Pause test")
	w.play_alone(slot)
	await create_timer(14.0).timeout
	var ex = current_scene
	ex.goal = Vector2(ex.robot.position.x, ex.robot.position.z + 15)
	await create_timer(5.0).timeout
	var at: Vector3 = ex.robot.position
	var key := InputEventKey.new()
	key.keycode = KEY_ESCAPE
	key.pressed = true
	root.push_input(key)
	await create_timer(0.5).timeout
	print("pause shown: ", ex.pause.visible)
	var img := root.get_texture().get_image()
	img.save_png(OS.get_cmdline_user_args()[0])
	w.leave_to_menu()
	await create_timer(1.5).timeout
	print("now in: ", current_scene.scene_file_path)
	w.play_alone(slot)
	await create_timer(14.0).timeout
	print("robot back at ", current_scene.robot.position, " (left at ", at, ")")
	w.stop()
	DirAccess.remove_absolute("user://painted_saves/%s.cfg" % slot)   # (the test's world is not left in your list)
	quit()
