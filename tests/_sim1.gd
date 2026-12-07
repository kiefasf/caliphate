extends SceneTree
const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	var field = BattlefieldScript.new()
	root.add_child(field)
	var battle = BattleScript.new()
	battle.field = field
	root.add_child(battle)
	await process_frame
	battle.start(7919)
	battle.add_ai(0)
	battle.paused = true
	var t0 := Time.get_ticks_msec()
	var next := 0.0
	while battle.winner == -1 and battle.time < 4 * 3600.0:
		battle._step()
		if battle.time >= next:
			next += 600.0
			var st := {}
			for u in battle.units:
				st[u.state] = st.get(u.state, 0) + 1
			print("t=%s real=%ds men %d/%d %s" % [battle.time_text(), (Time.get_ticks_msec()-t0)/1000, battle.men_total(0), battle.men_total(1), st])
	print("winner %d at %s" % [battle.winner, battle.time_text()])
	for e in battle.events.slice(-25):
		print("   ", e)
	quit()
