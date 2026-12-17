extends SceneTree
## Pictures of the painted grassland (style test): from high up, from the middle, and from a man's eye on the
## ground, and how long a frame takes at each.
## Run: --path . --resolution 1500x844 --script res://tests/paint_shots.gd -- <folder> [seed]

const Grassland = preload("res://scripts/paint/grassland.gd")


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0]
	var s: int = int(args[1]) if args.size() > 1 else 1
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var land := Grassland.new()
	root.add_child(land)
	await land.paint(s)
	var counts := land.scatter(4000.0, Vector2(600, 330))
	# stand beside the grove nearest the open middle, the grove to the north of us
	var groves: Array = counts["groves"]
	counts.erase("groves")
	var giants: Array = counts["giants"]
	counts.erase("giants")
	var grove: Vector2 = groves[0]
	for g in groves:
		if g.length() < grove.length():
			grove = g
	var spot := grove + Vector2(0, 95)
	var tufts := land.grass_at(grove)
	var cam := Camera3D.new()
	cam.far = 30000.0
	cam.fov = 50.0
	root.add_child(cam)
	cam.current = true
	var h0 := land.height_at(spot)
	var views := {
		"1_high": [Vector3(0, 1500, 1500), Vector3(0, 0, -150)],
		"2_middle": [Vector3(0, 130, 230), Vector3(0, 0, -120)],
		"3_low": [Vector3(spot.x + 40, h0 + 24.0, spot.y + 120), Vector3(grove.x, h0 + 4.0, grove.y)],
		"4_ground_grove": [Vector3(spot.x, h0 + 1.7, spot.y), Vector3(grove.x, h0 + 6.0, grove.y)],
		"6_grove_sunlit": [Vector3(grove.x - 70, h0 + 2.5, grove.y - 75), Vector3(grove.x, h0 + 6.0, grove.y)],
		"5_ground_away": [Vector3(spot.x, h0 + 1.7, spot.y), Vector3(spot.x + 600, h0 + 1.0, spot.y + 500)],
	}
	# a stepped stretch of land, and the nearest great height, to look at
	var terr := Vector2.ZERO
	var best := 1e9
	var peak := Vector2(0, -8000)
	var peak_d := 1e9
	for gx in range(-40, 41):
		for gz in range(-40, 41):
			var q := Vector2(gx, gz) * 200.0
			if land.stepped_at(q) > 0.95 and q.length() < best and q.length() > 400.0:
				best = q.length()
				terr = q
			if land.great_at(q) > 100.0 and q.length() < peak_d:
				peak_d = q.length()
				peak = q
	var ht := land.height_at(terr)
	var toward := peak.normalized()
	var from := peak - toward * 2200.0
	var hf := land.height_at(from)
	views["7_terraces"] = [Vector3(terr.x - 120, ht + 45.0, terr.y + 160), Vector3(terr.x + 60, ht, terr.y - 120)]
	views["8_heights"] = [Vector3(from.x, hf + 25.0, from.y), Vector3(peak.x, land.height_at(peak) * 0.6, peak.y)]
	views["11_mountains"] = [Vector3(1500, land.height_at(Vector2(1500, 2500)) + 140.0, 2500), Vector3(9000, 500.0, 12000)]
	if not giants.is_empty():
		var gi: Vector2 = giants[0]
		for g in giants:
			if g.length() < gi.length():
				gi = g
		var hg := land.height_at(gi)
		views["9_giant"] = [Vector3(gi.x + 9, hg + 1.4, gi.y + 12), Vector3(gi.x, hg + 3.5, gi.y)]
	views["10_grove_close"] = [Vector3(grove.x + 8, h0 + 1.8, grove.y + 45), Vector3(grove.x, h0 + 7.0, grove.y)]
	# a wood seen from the open ground, 600 m off
	var wood := Vector2.ZERO
	var wd := 1e9
	for gx in range(-30, 31):
		for gz in range(-30, 31):
			var q := Vector2(gx, gz) * 60.0
			if land.wood_at(q, Vector2(600, 330)) > 0.8 and q.length() < wd:
				wd = q.length()
				wood = q
	var wfrom := wood - wood.normalized() * 600.0
	views["12_wood_far"] = [Vector3(wfrom.x, land.height_at(wfrom) + 1.7, wfrom.y), Vector3(wood.x, land.height_at(wood) + 8.0, wood.y)]
	# standing at the edge of the deepest hollow near the middle (outside the battle ground), looking across it:
	# where the ground mist lies
	var hol := Vector2(1200, 0)
	var hd := -1e9
	for gx in range(-25, 26):
		for gz in range(-25, 26):
			var q := Vector2(gx, gz) * 80.0
			if absf(q.x) < 900.0 and absf(q.y) < 630.0:
				continue
			var lie := (land.height_at(q + Vector2(120, 0)) + land.height_at(q - Vector2(120, 0)) + land.height_at(q + Vector2(0, 120)) + land.height_at(q - Vector2(0, 120))) * 0.25
			if lie - land.height_at(q) > hd:
				hd = lie - land.height_at(q)
				hol = q
	var hfrom := hol + Vector2(-90, -90)
	if OS.get_environment("ONLY_VIEW") != "":
		views.clear()
	views["13_mist_hollow"] = [Vector3(hfrom.x, land.height_at(hfrom) + 1.7, hfrom.y), Vector3(hol.x + 60, land.height_at(hol) + 1.0, hol.y + 60)]
	print("hollow ", hol, " depth ", hd)
	print("terraces at ", terr, ", great height at ", peak)
	var report := "seed %d, %d grass tufts, things: %s\n" % [s, tufts, counts]
	for name in views:
		var v: Array = views[name]
		cam.position = v[0]
		cam.look_at(v[1])
		for i in 30:
			await process_frame
		var t0 := Time.get_ticks_usec()
		for i in 120:
			await process_frame
		var ms := float(Time.get_ticks_usec() - t0) / 120.0 / 1000.0
		root.get_texture().get_image().save_png(out.path_join("seed%d_%s.png" % [s, name]))
		report += "%s: %.2f ms a frame (%.0f fps)\n" % [name, ms, 1000.0 / ms]
	print(report)
	quit()
