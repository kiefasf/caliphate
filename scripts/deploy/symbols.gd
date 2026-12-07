extends RefCounted
## Map symbols for troop types, drawn inside a box like on old campaign maps.
## Infantry: crossed lines. Cavalry: one slash. Archers: a bow with an arrow.


static func draw(ci: CanvasItem, kind: String, r: Rect2, col: Color, w: float) -> void:
	var bl := Vector2(r.position.x, r.end.y)
	var tr := Vector2(r.end.x, r.position.y)
	match kind:
		"infantry":
			ci.draw_line(r.position, r.end, col, w)
			ci.draw_line(bl, tr, col, w)
		"cavalry":
			ci.draw_line(bl, tr, col, w)
		"archers":
			var c := r.get_center()
			var rad := minf(r.size.x, r.size.y) * 0.42
			var string_y := c.y + rad * 0.35
			# the bow: an arc bulging upward, the string across its ends
			ci.draw_arc(Vector2(c.x, string_y), rad, PI, TAU, 16, col, w)
			ci.draw_line(Vector2(c.x - rad, string_y), Vector2(c.x + rad, string_y), col, w * 0.6)
			# the arrow, pointing up toward the enemy
			var tip := Vector2(c.x, string_y - rad * 1.25)
			ci.draw_line(Vector2(c.x, string_y + rad * 0.5), tip, col, w)
			ci.draw_line(tip, tip + Vector2(-rad * 0.3, rad * 0.3), col, w)
			ci.draw_line(tip, tip + Vector2(rad * 0.3, rad * 0.3), col, w)
