extends Node2D
const Rules = preload("res://scripts/rules/rules.gd")
## Builds the battle screen: terrain, battle, camera, interface.

const Battlefield = preload("res://scripts/battle/battlefield.gd")
const Battle = preload("res://scripts/battle/battle.gd")
const CameraRig = preload("res://scripts/camera_rig.gd")
const BattleHud = preload("res://scripts/battle/battle_hud.gd")
const MenView = preload("res://scripts/battle/men_view.gd")
const Minimap = preload("res://scripts/battle/minimap.gd")

const OPEN_ZOOM := 24.0  # the battle opens close in on your own line (Game Design 4.8.2)
const BOWSHOT := 300.0   # metres: the camp this far behind the army (Strategikon XII.18; as Rules.BOWSHOT)


func _ready() -> void:
	var field := Battlefield.new()
	add_child(field)

	var battle := Battle.new()
	battle.field = field
	add_child(battle)
	# two players (Game Design 14a): both build the same field from the host's number
	var net = get_node_or_null("/root/Net")
	var two: bool = net != null and net.active
	var s: int = net.seed_value if two else randi()
	seed(s)   # the dressing (stones, camps) laid out the same on both computers
	battle.start(s)
	if not two:
		battle.messengers = Rules.messengers_start()   # (the Battle page's setting)
	if two:
		net.attach(battle)
		battle._update_visibility(true)

	if not battle.remote:
		battle.bodies.step(0.0)   # every man in his place now: the battle opens paused, and the men are seen at once
	var men := MenView.new()   # every man as a solid piece, close up (4.8)
	men.battle = battle
	battle.add_child(men)

	# each army's camp, one bowshot behind it
	var camps: Array = []
	var own := Vector2.ZERO
	for side in 2:
		var mid := Vector2.ZERO
		var lo := INF
		var hi := -INF
		var facing := Vector2.ZERO
		var n := 0
		for u in battle.units:
			if u.side == side:
				mid += u.pos
				facing += u.facing()
				n += 1
		mid /= maxf(n, 1)
		var back := -facing.normalized()
		for u in battle.units:
			if u.side == side:
				var x: float = (u.pos - mid).dot(back.orthogonal())
				lo = minf(lo, x)
				hi = maxf(hi, x)
		# The camp's front edge stands one bowshot behind the army's rearmost group, the ground
		# between kept clear (Strategikon XII.18: the wagons "one bowshot" behind the infantry;
		# XII.13: wider when the cavalry must move there). A bowshot is taken as about 300 m.
		var rear := 0.0
		for u in battle.units:
			if u.side == side:
				rear = maxf(rear, (u.pos - mid).dot(back) + u.depth() / 2.0)
		camps.append(field._ground.add_camp(mid + back * (rear + BOWSHOT), back, hi - lo + 200.0, battle.men_start(side), randi()))
		if side == battle.me:
			own = mid

	var cam := CameraRig.new()
	cam.map_size = Battlefield.SIZE
	cam.view_margin = CameraRig.CLOSE_MARGIN
	cam.max_zoom = 50.0   # 1 m = 50 px: each man a piece you can see (4.8.1)
	cam.right_drag_pans = false  # right mouse gives orders in battle
	# As far out as the camera goes: both armies in view (the minimap shows the rest).
	var both := Rect2(battle.units[0].pos, Vector2.ZERO)
	for u in battle.units:
		both = both.expand(u.pos)
	both = both.grow_individual(150.0, 260.0, 150.0, 300.0)
	var screen := get_viewport().get_visible_rect().size
	cam.min_zoom = minf(screen.x / both.size.x, screen.y / (both.size.y * CameraRig.TILTED))
	# It opens tilted, close in on the middle of your own line, looking towards the enemy.
	var front := Vector2.ZERO
	for u in battle.units:
		if u.side == battle.me and u.type == "infantry":
			front += u.pos
	front /= maxf(battle.units.filter(func(u): return u.side == battle.me and u.type == "infantry").size(), 1)
	cam.start_zoom = OPEN_ZOOM
	# on the middle of the group nearest the middle of your line (not the gap between two)
	var mid_group: Vector2 = front
	var best := INF
	for u in battle.units:
		if u.side == battle.me and u.type == "infantry" and absf(u.pos.x - front.x) < best:
			best = absf(u.pos.x - front.x)
			mid_group = u.pos
	cam.position = mid_group + Vector2(0, -9.0 if battle.me == 0 else 9.0)   # the line a little below the middle, the enemy ahead
	cam.turned = battle.me == 1   # the friend looks south, from behind their own army (14a)
	add_child(cam)

	# the light over the field (shaders/grade.gdshader): above the land and men, under the interface
	var light := CanvasLayer.new()
	light.layer = 1
	var sheet := ColorRect.new()
	sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var grade := ShaderMaterial.new()
	grade.shader = preload("res://shaders/grade.gdshader")
	sheet.material = grade
	light.add_child(preload("res://scripts/battle/sky.gd").new())   # clouds and birds, under the light
	light.add_child(sheet)
	add_child(light)
	cam.view_changed.connect(func(): grade.set_shader_parameter("haze", 0.05 if cam.tilt < 0.999 else 0.0))

	var hud := BattleHud.new()
	hud.battle = battle
	hud.layer = 2
	add_child(hud)

	var mini := Minimap.new()
	mini.battle = battle
	mini.cam = cam
	mini.camps = camps
	mini.layer = 2
	add_child(mini)
	hud.minimap = mini
	hud.cam = cam

	# the order pop-up (Game Design 6): over the battle, under nothing
	var popup := preload("res://scripts/battle/order_popup.gd").new()
	popup.battle = battle
	hud.add_child(popup)
	battle.popup = popup
	popup.chosen.connect(battle.begin_order)
	var split_bar := preload("res://scripts/battle/split_bar.gd").new()   # (choosing the parts of a foot split, 6.6b)
	split_bar.battle = battle
	hud.add_child(split_bar)
	battle.split_bar = split_bar
	var shell_bar := preload("res://scripts/battle/shell_bar.gd").new()   # (drawing a shield shell, 7.4)
	shell_bar.battle = battle
	hud.add_child(shell_bar)
	battle.shell_bar = shell_bar
	var join_bar := preload("res://scripts/battle/join_bar.gd").new()   # (choosing the groups to join, 6.6c)
	join_bar.battle = battle
	hud.add_child(join_bar)
	battle.join_bar = join_bar

	# the loading bar (17 Dec 2026): the battle drawn once everywhere you will first look before you see it
	if get_tree().get_script() == null or Engine.has_meta("loading_test"):   # (not under the test scripts, unless one asks)
		var loading := preload("res://scripts/battle/loading.gd").new()
		loading.battle = battle
		loading.cam = cam
		loading.ground = field._ground
		loading.men = men
		add_child(loading)
