extends SceneTree
## Headless test: AI fights AI and prints a report.
const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")
const EnemyAI = preload("res://scripts/battle/enemy_ai.gd")
const Rules = preload("res://scripts/rules/rules.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	for s in [1, 2, 3]:
		var field = BattlefieldScript.new()
		root.add_child(field)
		var battle = BattleScript.new()
		battle.field = field
		root.add_child(battle)
		await process_frame
		battle.start(s * 7919)
		battle.add_ai(0)
		battle.paused = true   # stepped by hand below
		while battle.winner == -1 and battle.time < 12 * 3600.0:
			battle._step()
		print("seed %d: winner %d at %s | side0 %d/%d side1 %d/%d" % [s, battle.winner, battle.time_text(),
			battle.men_total(0), battle.men_start(0), battle.men_total(1), battle.men_start(1)])
		for e in battle.events:
			print("   ", e)
		battle.free()
		field.free()
	quit()
