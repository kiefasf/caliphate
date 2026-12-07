extends SceneTree
## Places groups, gives orders (reform, move, turn), checks rules, saves screenshots.
const Rules = preload("res://scripts/rules/rules.gd")

func _initialize() -> void:
	change_scene_to_file("res://scenes/deploy.tscn")
	_run.call_deferred()

func _run() -> void:
	for i in 5:
		await process_frame
	var scene = current_scene
	var deploy
	var cam: Camera2D
	var sidebar
	for c in scene.get_children():
		if "groups" in c: deploy = c
		if c is Camera2D: cam = c
		if c is CanvasLayer: sidebar = c
	var out: String = OS.get_cmdline_user_args()[0]
	deploy.speed = 0.0

	for t in [["infantry", 1200, 8, Vector2(3600, 3700)], ["infantry", 1200, 8, Vector2(3800, 3700)],
			["archers", 600, 4, Vector2(3600, 3760)], ["cavalry", 400, 4, Vector2(3350, 3720)]]:
		deploy.begin(t[0]); deploy.set_count(t[1]); deploy.set_ranks(t[2])
		deploy.test_mouse = t[3]
		await process_frame
		if deploy.problem == "": deploy._place()
	deploy.cancel()
	print("placed: %d groups" % deploy.groups.size())

	var inf = deploy.groups[0]
	deploy.select(inf)
	deploy.order_ranks(4)   # twice as wide: would overlap its neighbour 200 m to the right
	print("reform 8 -> 4 next to a neighbour: refused = %s ('%s')" % [inf.ranks == 8, deploy.message])
	deploy.order_ranks(12)
	print("reform 8 -> 12: ordered = %s, formed in %s" % [inf.ranks == 12, Rules.time_text(inf.time_left())])

	var cav = deploy.groups[3]
	deploy.select(cav)
	deploy.order_move(Vector2(3800, 3700))
	print("march cavalry onto infantry: refused = %s ('%s')" % [not cav.moving, deploy.message])
	deploy.order_move(Vector2(3350, 3500))
	print("march cavalry 220 m forward: ordered = %s, arrives in %s" % [cav.moving, Rules.time_text(cav.time_left())])

	deploy.save_formation("archers", 600, 4)
	deploy.save_formation("infantry", 1200, 12)

	# let 20 seconds pass, then look closely at the reforming infantry
	deploy.speed = 1.0
	var t0: float = deploy.time
	while deploy.time - t0 < 20.0:
		deploy._process(0.25)
	deploy.speed = 0.0
	deploy.select(inf)
	deploy.test_mouse = Vector2(-1000, -1000)
	cam.zoom = Vector2(3.0, 3.0)
	cam.position = inf.center + Vector2(0, 0)
	for i in 3: await process_frame
	await _save(out + "/orders_reforming.png")

	cam.zoom = Vector2(25.0, 25.0)
	cam.position = inf.pos[0] + Vector2(8, 6)
	for i in 3: await process_frame
	await _save(out + "/orders_close.png")

	deploy.select(null)
	sidebar._show_page("Formations")
	cam.zoom = Vector2(0.6, 0.6)
	cam.position = Vector2(3600, 3700)
	for i in 3: await process_frame
	await _save(out + "/orders_formations.png")
	quit()

func _save(path: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	print("saved ", path)
