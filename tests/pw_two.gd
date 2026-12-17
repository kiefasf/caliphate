extends SceneTree
## Two copies of the Painted World on one computer: one hosts a saved world, the other joins, rolls its robot,
## leaves and joins again; the host's save must keep the friend's robot where it was left.
## godot --path . --script res://tests/pw_two.gd -- host|join

func _initialize() -> void:
	var role: String = OS.get_cmdline_user_args()[0]
	var w = root.get_node("World")
	await create_timer(1.0).timeout
	if role == "host":
		w.my_name = "Host"
		var slot: String = w.new_save("Test world")
		print("host: ", w.host(slot), " slot ", slot)
		await create_timer(70.0).timeout
		var ex = current_scene
		print("host sees friends: ", ex.others.size(), "  saved: ", w.saved.keys())
		w.leave_to_menu()
		await create_timer(1.0).timeout
		for s in w.list_saves():
			print("save: ", s)
		DirAccess.remove_absolute("user://painted_saves/%s.cfg" % slot)   # (the test's world is not left in your list)
		quit()
	else:
		w.my_name = "Friend"
		await create_timer(25.0).timeout
		print("join: ", w.join("127.0.0.1"))
		await create_timer(15.0).timeout
		var ex = current_scene
		print("friend in world seed ", w.world_seed, ", robot at ", ex.robot.position, ", sees ", ex.others.size())
		ex.goal = Vector2(ex.robot.position.x + 20, ex.robot.position.z)
		await create_timer(6.0).timeout
		var at: Vector3 = ex.robot.position
		print("friend rolled to ", at)
		w.leave_to_menu()
		await create_timer(2.0).timeout
		print("join again: ", w.join("127.0.0.1"))
		await create_timer(12.0).timeout
		print("friend back at ", current_scene.robot.position, " (left at ", at, ")")
		quit()
