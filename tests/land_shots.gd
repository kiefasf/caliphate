extends SceneTree
## For judging the land by eye: the battle area at the furthest zoom allowed, then the
## edge of the wood nearest the armies, at three distances.
## Run: --path . --script res://tests/land_shots.gd -- <folder>


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 10:
		await process_frame
	var cam: Camera2D = null
	var field = null
	for n in current_scene.get_children():
		if n is Camera2D:
			cam = n
		if "forests" in n:
			field = n
	var mid := Vector2(4000, 2500)
	var best: Array = []
	for f in field.forests:
		if best.is_empty() or mid.distance_to(f[0]) - float(f[1]) < mid.distance_to(best[0]) - float(best[1]):
			best = f
	var edge: Vector2 = best[0] + (mid - best[0]).normalized() * float(best[1]) * 0.75
	var own := Vector2.ZERO
	var between := Vector2.ZERO
	var units: Array = current_scene.get_children().filter(func(n): return "units" in n)[0].units
	var n_own := 0
	for u in units:
		n_own += int(u.side == 0)
	for u in units:
		between += u.pos / float(units.size())
		if u.side == 0:
			own += u.pos / float(n_own)
	var shots := [["area", Vector2(cam.position), cam.zoom.x], ["camp", own + Vector2(0, 420), 1.6], ["camp_near", own + Vector2(0, 420), 7.0], ["plain", between, 1.5], ["plain_near", between, 7.0], ["wood_mid", edge, 1.2]]
	if field.river.size() > 1:
		var ford: Vector2 = field.fords[0] if not field.fords.is_empty() else field.river[field.river.size() / 2]
		shots.append(["river_far", ford, 0.9])
		shots.append(["river_near", ford, 2.0])
	else:
		print("no river on this field")
	for s in shots:
		cam.position = s[1]
		cam.set_tilted(s.size() < 4)
		cam._set_zoom(s[2])
		for i in 40:
			await process_frame
		root.get_texture().get_image().save_png(out.path_join("%s.png" % s[0]))
	print("wood at ", best, " edge ", edge)
	quit()
