extends SceneTree
## A picture for the thumbnail: both armies as they are drawn up at the start, the red one moved
## straight forward until its line stands GAP metres from the green line, every group in its place.
## The map view (pieces), the tilted camera, no HUD, no bars or names over the groups, no clouds.
## Run: --path . --resolution WxH --script res://tests/armies_face_shot.gd -- <file.png> [zoom] [gap] [more land above, m] [more land below, m] [both armies moved up, m]

var b = null
var cam: Camera2D = null


func _initialize() -> void:
	_run.call_deferred()
	create_timer(60.0).timeout.connect(quit)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0]
	var z: float = float(args[1]) if args.size() > 1 else 3.0
	var gap: float = float(args[2]) if args.size() > 2 else 40.0
	var tall: float = float(args[3]) if args.size() > 3 else 0.0   # (more land above, in m: for a taller picture)
	var tall_below: float = float(args[4]) if args.size() > 4 else tall   # (more land below, in m)
	var north: float = float(args[5]) if args.size() > 5 else 0.0   # (both armies moved this many m up the map: to clear what lies below)
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 30:
		await process_frame
	for n in current_scene.get_children():
		if n is Camera2D:
			cam = n
		if "units" in n:
			b = n
	b.ais = []
	b.paused = true
	b.labels_hidden = true
	# the red army straight forward (all of it, its generals too) until its line's front is gap m from ours
	var ours := 0.0
	var theirs := 0.0
	for u in b.units:
		if u.type == "infantry":
			if u.side == b.me:
				ours = u.pos.y - u.depth() * 0.5
			else:
				theirs = u.pos.y + u.depth() * 0.5
	var shift := Vector2(0.0, ours - gap - theirs)
	for u in b.units:
		if u.side != b.me:
			u.pos += shift
			u.gen_pos += shift
			u.spotted = true
			u.identified = true
	for u in b.units:
		u.pos.y -= north
		u.gen_pos.y -= north
	b.bodies.place_all()   # (its men with it: the riders are drawn where their men stand)
	# no HUD, minimap or messages; no clouds
	for n in current_scene.find_children("*", "", true, false):
		if n is CanvasLayer:
			n.visible = false
		if n.get_script() == preload("res://scripts/battle/sky.gd"):
			n.visible = false
	# the camera tilted, on the middle of both armies
	var area := Rect2(b.units[0].pos, Vector2.ZERO)
	for u in b.units:
		area = area.expand(u.pos)
		area = area.expand(u.gen_pos)
	cam.tilt = cam.TILTED
	cam.max_zoom = 50.0
	cam.zoom = Vector2(z, z * cam.tilt)
	root.warp_mouse(Vector2(-10, -10))
	# the whole of both armies, in tiles the size of the window, joined into one picture
	var win := Vector2(root.get_visible_rect().size)
	var world := area.grow_individual(110.0, 120.0 + tall, 110.0, 40.0 + tall_below)
	var full := Vector2i(int(world.size.x * z), int(world.size.y * z * cam.tilt))
	var pic := Image.create(full.x, full.y, false, Image.FORMAT_RGBA8)
	var ty := 0
	while ty < full.y:
		var tx := 0
		while tx < full.x:
			var c := world.position + Vector2((tx + win.x * 0.5) / z, (ty + win.y * 0.5) / (z * cam.tilt))
			for i in 20:
				cam.zoom = Vector2(z, z * cam.tilt)
				cam.position = c
				_pointer_off_groups(win)   # (no ring round whatever group the pointer happens to be over)
				b.queue_redraw()
				await process_frame
			var shot := root.get_texture().get_image()
			shot.convert(Image.FORMAT_RGBA8)
			pic.blit_rect(shot, Rect2i(0, 0, mini(int(win.x), full.x - tx), mini(int(win.y), full.y - ty)), Vector2i(tx, ty))
			tx += int(win.x)
		ty += int(win.y)
	pic.save_png(out)
	print("saved %s at zoom %.2f, gap %.0f m, area %s" % [out, z, gap, area])
	quit()


## Puts the pointer on the first spot of the window with no group under it.
func _pointer_off_groups(win: Vector2) -> void:
	for y in range(10, int(win.y), 40):
		for x in range(10, int(win.x), 40):
			var p := Vector2(x, y)
			var w: Vector2 = b.get_canvas_transform().affine_inverse() * p
			if b._unit_at(w, -1) == null:
				root.warp_mouse(p)
				var ev := InputEventMouseMotion.new()
				ev.position = p
				ev.global_position = p
				Input.parse_input_event(ev)
				return
