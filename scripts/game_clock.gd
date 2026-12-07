extends Node
## The in-game clock. One full day lasts REAL_SECONDS_PER_DAY at 1x speed.

const REAL_SECONDS_PER_DAY := 1200.0  # 20 real minutes per in-game day

## Name, start hour, end hour. Times are simplified and fixed for now.
const PRAYERS := [
	["Fajr", 5.0, 5.6],
	["Dhuhr", 12.5, 13.1],
	["Asr", 15.6, 16.1],
	["Maghrib", 18.4, 18.9],
	["Isha", 19.9, 20.4],
]

var day := 1
var minutes := 6.0 * 60.0  # start at 06:00
var speed := 1.0
var paused := false


func _process(delta: float) -> void:
	minutes += delta * scaled_speed() * (1440.0 / REAL_SECONDS_PER_DAY)
	if minutes >= 1440.0:
		minutes -= 1440.0
		day += 1


## Multiplier for anything that moves with game time (0 when paused).
func scaled_speed() -> float:
	return 0.0 if paused else speed


func hour() -> float:
	return minutes / 60.0


func time_text() -> String:
	return "%02d:%02d" % [int(minutes / 60.0), int(minutes) % 60]


## Returns the prayer happening at hour h, or "" if none.
func prayer_at(h: float) -> String:
	for p in PRAYERS:
		if h >= p[1] and h < p[2]:
			return p[0]
	return ""


func period_text() -> String:
	var h := hour()
	var prayer := prayer_at(h)
	if prayer != "":
		return prayer + " prayer"
	if h < 5.0 or h >= 21.0:
		return "Night"
	if h < 12.0:
		return "Morning"
	if h < 15.5:
		return "Midday"
	if h < 18.4:
		return "Afternoon"
	return "Evening"


## Tint for the whole world: blue at night, warm at dawn and dusk.
func light_color() -> Color:
	var h := hour()
	var night := Color(0.36, 0.40, 0.60)
	var dawn := Color(1.0, 0.80, 0.62)
	var noon := Color(1, 1, 1)
	if h < 4.5 or h >= 20.5:
		return night
	if h < 6.0:
		return night.lerp(dawn, (h - 4.5) / 1.5)
	if h < 7.5:
		return dawn.lerp(noon, (h - 6.0) / 1.5)
	if h < 17.5:
		return noon
	if h < 19.0:
		return noon.lerp(dawn, (h - 17.5) / 1.5)
	return dawn.lerp(night, (h - 19.0) / 1.5)
