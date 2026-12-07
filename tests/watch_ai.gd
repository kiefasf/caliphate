extends SceneTree
## Opens the battle with the AI commanding both sides, running at x30, to watch.
## Run: --path . --script res://tests/watch_ai.gd

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	change_scene_to_file("res://scenes/battle.tscn")
	for i in 10:
		await process_frame
	for n in current_scene.get_children():
		if "units" in n:
			n.add_ai(0)
			n.speed = 30.0
			n.paused = false
