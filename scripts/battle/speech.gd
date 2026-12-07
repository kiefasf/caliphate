extends RefCounted
## What is said when an order is given (Game Design 5.1): the general tells his messenger, the
## messenger rides up and shouts it to the group as coming from him; near enough, the general
## shouts it himself. Only your own side's words are shown.
## Words: plain, short, as men shout them in a fight. The Arab side calls its commander "the
## commander" (your words: "Remove "amir". It must be general/commander"). Only the
## orders are said (your words: "remove Allahu akbar. The player can say it himself if he wants
## to. Let just the orders be said.").
## The Byzantine side says "the general".

const Rules = preload("res://scripts/rules/rules.gd")


static func chief(side: int) -> String:
	return "the commander" if side == 0 else "the general"


## The order in a few words, as shouted to the men.
static func words(u, o: Dictionary, battle) -> String:
	match String(o.get("kind", "")):
		"move":
			var to: Vector2 = o.get("pos", u.pos) - u.pos
			var fw: Vector2 = u.facing()
			var ahead := to.dot(fw)
			var aside := to.dot(fw.orthogonal())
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
		"engage":
			match String(o.get("setting", "")):
				"push":
					return "Push them back!"
				"hold":
					return "Hold your ground!"
				_:
					return "Give ground slowly! Keep your ranks!"
		"arrange":
			return "Form %d deep!" % int(o.get("ranks", u.ranks))
		"feign":
			return "Wheel about and ride back as if beaten! Then turn on them!"
		"backstep":
			return "Centre, step back slowly, facing them! Ends, hold!"
		"wings":
			return "Centre, hold! Ends, forward, file by file!"
		"feign_end":
			return "Pull up! Wheel and face them!" if u.is_cav() else "Ends, step back into line!"
		"fire":
			var t = battle.unit_by_id(int(o.get("target", -1)))
			return "Shoot at %s!" % ("those men" if t == null else "the %s" % String(t.stats.get("label", "enemy")).to_lower())
		"stop_fire":
			return "Hold your arrows!"
		"route":
			return "Into column! Follow the way I show you!"
		"split":
			return "%d of you ride apart as a new troop!" % int(o.get("men", 0))
		"join":
			var other = battle.unit_by_id(int(o.get("with", -1)))
			return "Ride back and join %s!" % (other.name if other != null else "the others")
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
