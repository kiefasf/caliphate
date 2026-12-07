extends RefCounted
## The kinds of group in a battle: their name, usual size and bow range. How they stand and
## move comes from the shared rules (scripts/rules/rules.gd) under the same name. How they
## fight is the same for every kind (Game Design, section 8): there are no fighting qualities,
## only how many men touch the enemy and on which edge.
##
## men   = usual size of the group
## range = bow range in metres (0 = no bows)

const Rules = preload("res://scripts/rules/rules.gd")

const TYPES := {
	"infantry": {"label": "Infantry", "men": 1200, "range": 0.0},
	"spearmen": {"label": "Spearmen", "men": 1200, "range": 0.0},
	"archers": {"label": "Archers", "men": 800, "range": Rules.ARROW_FAR},
	"light_cav": {"label": "Light Cavalry", "men": 500, "range": 0.0},
	"mobile": {"label": "Mobile Unit", "men": 1000, "range": 0.0},
	"heavy_cav": {"label": "Heavy Cavalry", "men": 400, "range": 0.0},
	"camel": {"label": "Camel Riders", "men": 400, "range": 0.0},
}
