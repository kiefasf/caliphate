extends SceneTree
const Ride = preload("res://scripts/battle/ride.gd")
func _initialize() -> void:
	var tr := PackedVector2Array([Vector2(0, 0), Vector2(30, 5), Vector2(60, 40), Vector2(61, 40), Vector2(100, 90)])
	var worst := 0.0
	for n in [1, 7, 10, 95, 400]:
		var a := Ride.column_men_gd("cavalry", n, tr, 12.3, 4.5)
		var b := Ride.column_men("cavalry", n, tr, 12.3, 4.5)
		for i in n:
			worst = maxf(worst, (Vector2(a[i].x, a[i].y) - Vector2(b[i].x, b[i].y)).length() + absf(a[i].z - b[i].z))
	print("column max diff: ", worst)
	var t := Time.get_ticks_usec()
	for k in 100:
		Ride.column_men_gd("cavalry", 600, tr, 12.3, 4.5)
	var t2 := Time.get_ticks_usec()
	for k in 100:
		Ride.column_men("cavalry", 600, tr, 12.3, 4.5)
	print("gd %.3f ms, c %.3f ms per 600 riders" % [(t2 - t) / 100000.0, (Time.get_ticks_usec() - t2) / 100000.0])
	quit()
