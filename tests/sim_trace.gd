extends SceneTree
## Headless trace: one AI-vs-AI battle, printing army state every 5 minutes.
const BattlefieldScript = preload("res://scripts/battle/battlefield.gd")
const BattleScript = preload("res://scripts/battle/battle.gd")

func _initialize() -> void:
	var field = BattlefieldScript.new()
	root.add_child(field)
	var battle = BattleScript.new()
	battle.field = field
	root.add_child(battle)
	battle.start(7919)
	battle.add_ai(0)
	var next := 0.0
	while battle.winner == -1 and battle.time < 12 * 3600.0:
		battle._step()
		if battle.time >= next:
			next += 1800.0
			var line := "%s " % battle.time_text()
			for s in 2:
				var eng := 0
				var rout := 0
				var gone := 0
				var mor := 0.0
				for u in battle.units:
					if u.side != s: continue
					if u.state == "gone": gone += 1
					elif u.state == "routing": rout += 1
					elif not u.engaged.is_empty(): eng += 1
					mor += u.dead
				line += "| side%d men %d eng %d rout %d gone %d dead %d " % [s, battle.men_total(s), eng, rout, gone, int(mor)]
			print(line)
	quit()
