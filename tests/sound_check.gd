extends SceneTree
## The battle's sounds, heard (13 Dec 2026): an AI battle with the camera on the first fight; every
## second it prints which kinds of sound started and how loud the din and the hooves are. Run it
## windowed with Godot's movie maker to keep what was heard:
##   --path . --resolution 1280x720 --write-movie <file.avi> --fixed-fps 30 --script res://tests/sound_check.gd -- <seconds>

var b
var cam


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var secs: float = float(args[0]) if args.size() > 0 else 60.0
	seed(11)
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 30:
		await process_frame
	for n in current_scene.get_children():
		if "units" in n:
			b = n
		if n is Camera2D:
			cam = n
	if b.audio == null:
		print("NO SOUND: the battle made no sound node")
		quit(1)
		return
	b.messengers = false
	b.ais.clear()
	b.add_ai(0)
	b.add_ai(1)
	b.speed = 4.0
	cam._set_zoom(1.0)
	cam.position = _mid_all()
	for i in 150:   # five seconds before the horn: the sharpening and the banners
		await process_frame
	b.paused = false
	for i in 90:   # the horn and the first steps
		await process_frame
	# on quickly to the moment the fronts are about to meet (one frame each 4 battle seconds)
	while _fight() == null and b.time < 3000.0:
		b.advance(4.0)
		cam.position = _front()
		await process_frame
	print("the fronts meet at battle %.0fs" % b.time)
	var t := 0.0
	var last := {}
	var next_print := 1.0
	while t < secs:
		await process_frame
		t += 1.0 / 30.0
		# the camera on the biggest fight, else on the middle of everything, closing in once they fight
		var f = _fight()
		var want: Vector2 = f if f != null else _mid_all()
		cam.position = cam.position.lerp(want, 0.05)
		cam._set_zoom(lerpf(cam.zoom.x, 4.0 if f != null else 1.2, 0.02))
		if t >= next_print:
			next_print += 1.0
			var a = b.audio
			var now := {}
			for k in a.played:
				var d: int = int(a.played[k]) - int(last.get(k, 0))
				if d > 0:
					now[k] = d
			last = a.played.duplicate()
			var beds := []
			for k in a._beds:
				if float(a._beds[k]["vol"]) > 0.01:
					beds.append("%s %.2f" % [k, a._beds[k]["vol"]])
			print("%3ds  battle %5.0fs  zoom %.1f  %s  beds: %s" % [roundi(t), b.time, cam.zoom.x, JSON.stringify(now), ", ".join(beds)])
	print("TOTAL ", JSON.stringify(b.audio.played))
	quit()


func _fight():
	var best = null
	var most := 0.0
	for u in b.units:
		var n := 0.0
		for x in u.touches:
			n += float(x["foe_men"])
		if n > most:
			most = n
			best = u.pos
	return best


## Where the two armies' nearest groups are closest.
func _front() -> Vector2:
	var best := Vector2.ZERO
	var d := INF
	for u in b.units:
		for e in b.units:
			if u.side == 0 and e.side == 1 and u.pos.distance_to(e.pos) < d:
				d = u.pos.distance_to(e.pos)
				best = (u.pos + e.pos) * 0.5
	return best


func _mid_all() -> Vector2:
	var m := Vector2.ZERO
	for u in b.units:
		m += u.pos
	return m / maxf(b.units.size(), 1)
