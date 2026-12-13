extends SceneTree
## The riders' places nudged apart by the body module are the same, to the last bit, as by GDScript
## (rules.gd _keep_clear), for every size of group and every shape tried. (Game Design 3.6: a
## speed-up must leave the battle the same.)
## Run headless: --path . --script res://tests/keep_clear_rules.gd

const Rules = preload("res://scripts/rules/rules.gd")


func _initialize() -> void:
	var tried := 0
	var differ := 0
	var tn := 0.0
	var tg := 0.0
	for n in [1, 2, 3, 5, 9, 10, 17, 40, 99, 100, 101, 250, 333, 500, 640, 777, 900, 999, 1000]:
		for ranks in [1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 20, 50, 100]:
			if ranks > n:
				continue
			Rules.native_clear = true
			var t0 := Time.get_ticks_usec()
			var a := Rules._slots_of("mobile", n, ranks)
			tn += Time.get_ticks_usec() - t0
			Rules.native_clear = false
			t0 = Time.get_ticks_usec()
			var g := Rules._slots_of("mobile", n, ranks)
			tg += Time.get_ticks_usec() - t0
			tried += 1
			if a.to_byte_array() != g.to_byte_array():
				differ += 1
				print("DIFFER  %d men, %d ranks" % [n, ranks])
	Rules.native_clear = true
	print("%d shapes tried, %d differ; native %.1f ms in all, GDScript %.1f ms" % [tried, differ, tn / 1000.0, tg / 1000.0])
	print("ALL PASS" if differ == 0 else "FAIL")
	quit()
