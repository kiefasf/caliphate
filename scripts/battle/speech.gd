extends RefCounted
## What is said when an order is given (Game Design 5.1): the general tells his messenger, the
## messenger rides up and shouts it to the group as coming from him; near enough, the general
## shouts it himself. Only your own side's words are shown.
## Words: plain, short, as men shout them in a fight. Only the orders are said (your words:
## "Let just the orders be said."). Both sides say the same words: both armies are the same.

const Rules = preload("res://scripts/rules/rules.gd")
const SHAPE_WORDS := {"line": "line", "column": "column", "wedge": "wedge", "bowl": "bowl", "square": "hollow square", "circle": "circle", "lbend": "line and bend back the left", "echelon": "line in echelon, right forward"}


static func chief(side: int) -> String:
	return "the general"   # (both sides alike)


## The order in a few words, as shouted to the men.
static func words(u, o: Dictionary, battle) -> String:
	match String(o.get("kind", "")):
		"move":
			var to: Vector2 = o.get("pos", u.pos) - u.pos
			var fw: Vector2 = u.facing()
			var ahead := to.dot(fw)
			var aside := to.dot(fw.orthogonal() * -1.0)   # (to its right: y points down the screen, so orthogonal() is its left. Found 17 Dec 2026, your words: "this is clearly the left? Why right?")
			var where := "forward"
			if absf(aside) > absf(ahead):
				where = "move to the right" if aside > 0.0 else "move to the left"
			elif ahead < 0.0:
				where = "fall back, keep your faces to the enemy"
			var pace := ""
			if o.get("fast", false):
				pace = ", at the trot" if u.is_cav() else ", at the quick step"
			return where[0].to_upper() + where.substr(1) + pace + "!"
		"attack":
			return "Charge them!"
		"halt":
			return "Halt! Stand where you are!"
		"cancel":
			return "Leave the last order. As you were!"
		"shield":
			return "Shields up! Make the wall!" if o.get("on", false) else "Lower the shields!"
		"both":
			return "Rear ranks, about! Face both ways!" if o.get("on", false) else "Rear ranks, face the front again!"
		"shell":
			match String(o.get("mode", "focus" if int(o.get("target", -1)) >= 0 else "out")):
				"focus":
					return "You men, face them! Shields up!"
				"closest":
					return "You men, face the nearest of them! Shields up!"
			return "You men, face outward! Shields up!"
		"shell_mode":
			match String(o.get("mode", "out")):
				"focus":
					return "You men, face that lot and no other!"
				"closest":
					return "You men, face whoever comes nearest!"
			return "You men, face outward!"
		"shell_on":
			return "You men, turn again! Shields up!" if o.get("on", false) else "You men, face the front again!"
		"shell_del":
			return "You men, face the front! Stand with the rest!"
		"shell_all":
			return "All turned men, turn again! Shields up!" if o.get("on", false) else "All turned men, face the front again!"
		"stance":
			match String(o.get("stance", "")):
				"push":
					return "Push them back!" if float(o.get("force", 1.0)) >= 0.75 else "Push, steady! Don't break the line!"
				"hold":
					return "Hold your ground! Shields together!"
				_:
					return "Stand and fight where you are!"
		"arrange":
			return "Form %d deep!" % int(o.get("ranks", u.ranks))
		"shape":
			return "Form a %s!" % String(SHAPE_WORDS.get(String(o.get("formation", "line")), "line"))
		"feign":
			return "Wheel about and ride back as if beaten! Then turn on them!"
		"backstep":
			return "Centre, step back slowly, facing them! Ends, hold!"
		"wings":
			return "Centre, hold! Ends, forward, file by file!"
		"feign_end":
			return "Pull up! Wheel and face them!" if u.is_cav() else "Ends, step back into line!"
		"fire_box":
			return "Loose on that ground! Cover it!"
		"stop_fire":
			return "Hold your arrows!"
		"route":
			return "Into column! Follow the way I show you!"
		"split":
			if o.has("parts"):
				return "Split into %d groups, where you stand!" % (o["parts"] as Array).size()
			return "%d of you ride apart as a new troop!" % int(o.get("men", 0))
		"join":
			var other = battle.unit_by_id(int(o.get("with", -1)))
			return "Ride back and join %s!" % (other.name if other != null else "the others")
		"join_foot":
			return "Close up with the men beside you: one line, one banner!"
	return "New orders!"


## The general telling his messenger (or, near enough, shouting it himself).
static func general_says(u, o: Dictionary, battle, shouts: bool) -> String:
	if shouts:
		return "%s! %s" % [u.name, words(u, o, battle)]
	return "Ride to %s. Tell them: %s" % [u.name, words(u, o, battle)]


## The messenger, shouting it to the group.
static func messenger_says(u, o: Dictionary, battle) -> String:
	var c := chief(u.side)
	return "From %s: %s" % [c, words(u, o, battle)]
