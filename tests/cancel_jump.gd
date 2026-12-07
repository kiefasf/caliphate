extends SceneTree
## Cancel mid re-forming (6.7): no man jumps; each turns back from where he stands.
## Run: --path . --script res://tests/cancel_jump.gd

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 30:
		await process_frame
	var b = null
	var mv = null
	for n in root.find_children("*", "", true, false):
		if "units" in n and b == null:
			b = n
		if n.has_method("_men_of") and mv == null:
			mv = n
	b.messengers = false
	b.ais.clear()
	var u = b.units[2]
	b.command({"kind": "arrange", "unit": u.id, "ranks": 4})
	b.advance(b.Rules.ORDER_DELAY + 20.0)
	var d0 := PackedFloat32Array()
	d0.resize(u.count() * 12)
	mv._fill(u, d0, 0, 3)
	u.pending.clear()
	b._apply_order(u, {"kind": "cancel", "unit": u.id, "seq": 99999})
	var d1 := PackedFloat32Array()
	d1.resize(u.count() * 12)
	mv._fill(u, d1, 0, 3)
	var worst := 0.0
	for j in range(0, d0.size(), 12):
		worst = maxf(worst, Vector2(d0[j + 3] - d1[j + 3], d0[j + 7] - d1[j + 7]).length())
	print("%s  cancel mid re-forming: the furthest any man moved at the cancel is %.2f m" % ["PASS" if worst < 0.5 else "FAIL", worst])
	quit()
