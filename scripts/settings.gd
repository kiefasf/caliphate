extends RefCounted
## Every setting the player can change, kept in one file (Game Design 15). The main menu's
## Settings page, the battle's own settings panel and the keys (N, B, M, V) all read and write
## here, so a change made in one place is found in the others and is still there next time.
##
## Read once from disk, then held in memory: reading a setting costs a dictionary look-up.

const FILE := "user://settings.cfg"

## What each setting is when nothing has been chosen yet.
const DEFAULTS := {
	"battle": {
		"names": false,            # group names on the map
		"enemy_bars": false,       # the enemy's danger bars (alone against the AI only)
		"messengers": true,        # orders carried by riders
		"news": true,              # the battle news at the bottom right (your words, 12 Dec 2026: "in settings there should be an option to hide it")
		"commander_names": false,  # plaques on the generals' banners
		"banners": true,
		"worn": true,              # map symbols in worn paint (false: the plain colours)
		"see_through": false,      # map symbols fade over the men as you zoom in (false: solid)
		"rounded": false,          # map pieces with rounded edges (false: sharp)
		"move_marks": true,         # where your groups are going: a soft outline of the place and the way there (16 Dec 2026)
		"tilted": true,            # the camera looking down at a slant
		"speech": "bubbles",       # how orders are heard: "bubbles" or "off"
		"bubble_font": "Patrick Hand",
		"bubble_paper": "White",
	},
	"sound": {"master": 80, "ui": 80, "battle": 80},
	"screen": {"full": false},
}


static func _cfg() -> ConfigFile:
	if Engine.has_meta("settings_cfg"):
		return Engine.get_meta("settings_cfg")
	var c := ConfigFile.new()
	if DisplayServer.get_name() != "headless":   # (the tests use the defaults, whatever the player chose)
		c.load(FILE)   # (missing at first: every setting is then its default)
	Engine.set_meta("settings_cfg", c)
	return c


static func get_v(section: String, key: String, fallback = null):
	var d = DEFAULTS.get(section, {}).get(key, fallback)
	return _cfg().get_value(section, key, d)


static func put(section: String, key: String, value) -> void:
	var c := _cfg()
	if c.has_section_key(section, key) and c.get_value(section, key) == value:
		return
	c.set_value(section, key, value)
	if DisplayServer.get_name() != "headless":   # (the tests change settings without keeping them)
		c.save(FILE)
