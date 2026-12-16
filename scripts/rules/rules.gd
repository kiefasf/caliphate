extends RefCounted
## The one place for the numbers that govern how men stand and move.
## Every screen (deployment and battle) reads them from here, so the maths is the same for
## every action. 1 unit = 1 metre, times are in seconds, speeds in metres per second.
##
## Where the figures come from (marked "estimate" where no good source was found):
##
## Spacing
## - infantry in close order: about 1 m of front a man (a shield's width, ~3 ft), ranks
##   about 1.5 m apart. Maurice's Strategikon: files of 4 to 16 men.
## - archers stand looser, about 1.5 m a man, to draw their bows (estimate).
## - cavalry: 3 ft of front and 8 ft of depth a horse, the figure usually given from the
##   Strategikon (riders packed knee to knee), so 0.9 m x 2.4 m.
## - camels: a camel is about 3 m long; 1.5 m x 3.2 m (estimate).
##
## Paces
## - infantry: Vegetius gives 20 Roman miles in 5 summer hours at the "military step" and
##   24 at the "full step" (a summer hour is about 75 minutes), so about 1.3 m/s and 1.6 m/s.
##   A charge is a jog over the last few dozen metres, kept slow to keep the line together:
##   about 5.75 mph = 2.6 m/s (reconstruction from re-enactment, an assumption).
## - horses: walk 1.4-1.8 m/s, trot 2.5-6.5 (a military trot about 3.6), gallop 9-15 m/s,
##   usually 11-13 (equine gait studies). Armoured horses carrying armoured men gallop slower.
## - camels: a riding camel's steady trot is 14-16 km/h (about 4.2 m/s); 32-40 km/h at a gallop
##   (Britannica), so about 10 m/s.
##

const Settings = preload("res://scripts/settings.gd")

const KINDS := {
	"infantry": {"label": "Infantry", "total": 4000, "frontage": 1.0, "rank_depth": 1.5, "ranks": 8,
		"walk": 1.3, "quick": 1.6, "charge": 2.6, "charge_from": 40.0, "cav": false},
	"spearmen": {"label": "Spearmen", "total": 0, "frontage": 1.0, "rank_depth": 1.5, "ranks": 8,
		"walk": 1.3, "quick": 1.6, "charge": 2.4, "charge_from": 30.0, "cav": false},
	"archers": {"label": "Archers", "total": 1500, "frontage": 1.5, "rank_depth": 1.5, "ranks": 4,
		"walk": 1.3, "quick": 1.6, "charge": 2.8, "charge_from": 30.0, "cav": false},
	"cavalry": {"label": "Cavalry", "total": 1500, "frontage": 0.9, "rank_depth": 2.4, "ranks": 4,
		"walk": 1.7, "quick": 3.6, "charge": 11.5, "charge_from": 250.0, "cav": true},
	"light_cav": {"label": "Light Cavalry", "total": 0, "frontage": 0.9, "rank_depth": 2.4, "ranks": 4,
		"walk": 1.7, "quick": 3.8, "charge": 12.5, "charge_from": 250.0, "cav": true},
	## The mobile unit (Game Design, section 2): light horsemen kept apart from the line to
	## find gaps and flank, like Khalid's mobile guard. Same horses and paces as light cavalry.
	"mobile": {"label": "Mobile Unit", "total": 0, "frontage": 0.9, "rank_depth": 2.4, "ranks": 4,
		"walk": 1.7, "quick": 3.8, "charge": 12.5, "charge_from": 250.0, "cav": true},
	"heavy_cav": {"label": "Heavy Cavalry", "total": 0, "frontage": 0.9, "rank_depth": 2.4, "ranks": 4,
		"walk": 1.6, "quick": 3.4, "charge": 10.0, "charge_from": 200.0, "cav": true},
	"camel": {"label": "Camel Riders", "total": 0, "frontage": 1.5, "rank_depth": 3.2, "ranks": 3,
		"walk": 1.5, "quick": 4.2, "charge": 10.0, "charge_from": 200.0, "cav": true},
}
## The troop types offered on the deployment screen.
const ORDER := ["infantry", "archers", "cavalry"]

## The paces a formation can move at.
const PACES := ["walk", "quick", "charge"]

## Seconds from an order reaching a formation until the men start to move:
## it is called out and passed along the ranks, and the men react.
const ORDER_DELAY := 6.0



## ---------------------------------------------------------------- ground
## How the ground slows men and horses (1 = level open grass, the ground Vegetius' drill
## paces were measured on: the Roman campus).
## - Slopes: Tobler's hiking function (fitted to Imhof's field data): speed falls by
##   exp(-3.5 x |grade + 0.05|). Relative to level ground that is exp(-3.5 x (|g + 0.05| - 0.05)):
##   a 10% climb costs about 30% of the speed, a 20% climb about half. Tobler predicts a speed-up on
##   gentle descents; a formation keeps its ordered pace there instead (it marches in step).
## - Rough ground (broken, stony, scrubby, the cut banks of a wadi): Tobler's off-path
##   factor, 3/5.
## - Woods: orienteering maps grade forest by running speed: open 80-100%, "slow running"
##   60-80%, "difficult" 20-60%. A formation in woods has to keep its files through the trees:
##   0.6 on foot (the bottom of "slow running"). Horses get through trees worst: 0.4 (estimate
##   within the "difficult" band).
## - Water: wading a ford (knee to thigh deep, stony bottom) 0.5 on foot, 0.6 for horses;
##   swimming or floundering through deep water 0.15. (Estimates: no good source found.)
const SLOPE_K := 3.5
const SLOPE_OFFSET := 0.05
const ROUGH := 0.6
const WOODS_FOOT := 0.6
const WOODS_HORSE := 0.4
const FORD_FOOT := 0.5
const FORD_HORSE := 0.6
const DEEP_WATER := 0.15


## Speed factor for a slope: grade = rise / run along the way of travel (+ uphill).
static func slope_mult(grade: float) -> float:
	return minf(exp(-SLOPE_K * (absf(grade + SLOPE_OFFSET) - SLOPE_OFFSET)), 1.0)


## Speed factor for the ground: water is "", "ford" or "deep".
static func ground_mult(cav: bool, grade: float, woods: bool, water: String, rough: bool) -> float:
	var m := slope_mult(grade)
	if rough:
		m *= ROUGH
	if woods:
		m *= WOODS_HORSE if cav else WOODS_FOOT
	if water == "ford":
		m *= FORD_HORSE if cav else FORD_FOOT
	elif water == "deep":
		m *= DEEP_WATER
	return m


## ---------------------------------------------------------------- messengers
## A rider carrying an order rides at a steady canter, which a horse keeps up over several
## kilometres: 16-27 km/h (4.4-7.5 m/s). A flat-out gallop (11-13 m/s) would blow the horse
## within a couple of kilometres. 6 m/s, slowed by the ground like any horse.
const MESSENGER_SPEED := 6.0

## ---------------------------------------------------------------- generals (Game Design, section 5)
## Every group has its own general, riding behind it (from the group's rear) at a distance
## you can set per general. A messenger rides from him until within SHOUT_DIST of the group,
## shouts the order, and rides back; then the order passes down the ranks (ORDER_DELAY).
## Order delay at the default distance: the general tells the messenger (about 7.6 s, words said
## and faded), the ride (100 - 30) / 6 = 11.7 s, the shout (about 3.5 s), the ranks 6 s: about 29 s.
const GENERAL_BACK := 100.0      # estimate: the Strategikon puts commanders close to their men (II 16)
const SHOUT_DIST := 30.0         # estimate
const MESSENGERS := 3            # per general (estimate)
## A general keeps his place behind his group, riding at up to a gallop to keep up with it
## (estimate: 12 m/s, the flat-out gallop the messengers don't use), slowed by the ground.
const GENERAL_SPEED := 12.0


## ---------------------------------------------------------------- sight
## - Line of sight: hills block it (the eye is 1.7 m above the ground on foot, 2.5 m on a
##   horse; a formation stands about 2 m tall, horsemen 2.5 m), and so do woods: a wood more
##   than WOODS_SEE deep blocks the view, and men inside a wood are only seen from within
##   WOODS_SEE (estimate: Mediterranean oak wood with undergrowth).
## - The horizon: on level ground an eye at height a sees an object of height b out to
##   3.57 x (sqrt(a) + sqrt(b)) km, about 9.7 km for a man looking at men. Hills see further.
## - Making out what they are: a US Army table of what the naked eye can identify gives
##   "individuals and horsemen" at 1,500 m. Beyond that a formation is seen as a body of
##   troops, but not what kind or how many.
const EYE_FOOT := 1.7
const EYE_HORSE := 2.5
const WOODS_SEE := 100.0
const IDENTIFY := 1500.0


## How far apart two things of these heights (metres above the ground, ground heights
## included) can be before the curve of the earth hides one from the other.
static func horizon(a: float, b: float) -> float:
	return 3570.0 * (sqrt(maxf(a, 0.0)) + sqrt(maxf(b, 0.0)))


## The battle runs in fixed steps of game time. Faster speeds run more steps per real
## second, never longer ones, so a battle at x30 comes out exactly as it would at x1.
const STEP := 0.1


## A group's shape, as the functions below take it: ranks > 0 is that many ranks deep, the
## files following from the men; ranks < 0 is -ranks files wide, the ranks following. A group
## that loses men keeps its width and gets shallower (Game Design 4.2): its shape is then its
## width (Unit.shape()).
## Men side by side in the front rank.
static func files_of(men: int, ranks: int) -> int:
	if ranks < 0:
		return clampi(-ranks, 1, maxi(men, 1))   # (with one rank left it gets narrower)
	return ceili(float(men) / maxi(ranks, 1))


## Ranks deep, the last perhaps not full.
static func ranks_of(men: int, ranks: int) -> int:
	if ranks > 0:
		return ranks
	return ceili(float(maxi(men, 1)) / files_of(men, ranks))


## ---------------------------------------------------------------- mobile horse: irregular bands
## The mobile unit stands not in one straight line but in several bands of irregular size, close
## together, some a little further back, each rider a little off his place (decided 6 Dec 2026;
## your words: "these cavalry will basically stand in a kind of natural scattered close to each
## other kind of thing" ... "Yes, irregular groups"). Strategikon XI 2: the Avars and Turks draw up
## "in several units of irregular size, all joined closely together"; IV 5: an irregular formation
## suits cavalry, hides easily and needs little room. The sizes, gaps and steps back below are
## estimates. The ranks stay whole across the bands, so the front rank is still the front.
const BAND_FILES := Vector2i(18, 46)   # riders across one band, from and to (estimate: 70-180 riders 4 deep)
const BAND_GAP := Vector2(1.5, 3.5)    # metres between two bands (estimate)
const BAND_BACK := 2.0                  # the most a band stands back from the front (estimate)
const BAND_LOOSE := Vector2(0.3, 0.5)  # each rider off his place, across and along, at most (estimate)

static func _band_hash(k: int, salt: float) -> float:
	return fposmod(sin(k * 12.9898 + salt * 78.233) * 43758.5453, 1.0)


## Irregular bands for a kind standing in line? Only the mobile unit.
static func banded(kind: String) -> bool:
	return kind == "mobile"


## The bands across `files` files: for each, [first file, files in it, metres of gap before it,
## metres it stands back]. The same for the same files: as men fall the last band only narrows.
static func bands_of(files: int) -> Array:
	var out := []
	var f := 0
	var k := 0
	var gaps := 0.0
	while f < files:
		var w := BAND_FILES.x + int(_band_hash(k, 1.0) * float(BAND_FILES.y - BAND_FILES.x + 1))
		if files - (f + w) < BAND_FILES.x / 2:
			w = files - f   # too few left for a band of their own: they stand with this one
		var gap := 0.0 if k == 0 else lerpf(BAND_GAP.x, BAND_GAP.y, _band_hash(k, 2.0))
		gaps += gap
		out.append([f, w, gaps, _band_hash(k, 3.0) * BAND_BACK])
		f += w
		k += 1
	return out


## Width (frontage) and depth of a formation in metres.
static func size_of(kind: String, men: int, ranks: int) -> Vector2:
	var k: Dictionary = KINDS[kind]
	var files := files_of(men, ranks)
	var s := Vector2(files * float(k["frontage"]), ranks_of(men, ranks) * float(k["rank_depth"]))
	if banded(kind):
		var bands := bands_of(files)
		s += Vector2(bands.back()[2], BAND_BACK) if not bands.is_empty() else Vector2.ZERO
	return s


## Where man number i stands, relative to the formation's centre, before turning it.
## Men fill the front rank left to right, then the next rank, and so on.
static func slot_local(kind: String, men: int, ranks: int, i: int) -> Vector2:
	var k: Dictionary = KINDS[kind]
	var files := files_of(men, ranks)
	var s := size_of(kind, men, ranks)
	var f := i % files
	var r := i / files
	var p := Vector2(-s.x / 2.0 + (f + 0.5) * float(k["frontage"]), -s.y / 2.0 + (r + 0.5) * float(k["rank_depth"]))
	if banded(kind):
		return slots_of(kind, men, ranks)[i]   # (riders kept clear of each other: worked out together)
	return p


## Every man's place at once (as slot_local gives them, worked out in one go).
static var _slots := {}
static func slots_of(kind: String, men: int, ranks: int) -> PackedVector2Array:
	var key := "%s|%d|%d" % [kind, men, ranks]
	var got = _slots.get(key)
	if got != null:
		return got
	if _slots.size() > 400:
		_slots.clear()
	var out := _slots_of(kind, men, ranks)
	_slots[key] = out
	return out


static func _slots_of(kind: String, men: int, ranks: int) -> PackedVector2Array:
	var k: Dictionary = KINDS[kind]
	var files := files_of(men, ranks)
	var s := size_of(kind, men, ranks)
	var fr := float(k["frontage"])
	var rd := float(k["rank_depth"])
	var add := PackedVector2Array()   # per file: its band's gap and step back
	add.resize(files)
	var banded_now := banded(kind)
	if banded_now:
		for band in bands_of(files):
			for f in range(band[0], band[0] + band[1]):
				add[f] = Vector2(band[2], band[3])
	var out := PackedVector2Array()
	out.resize(men)
	for i in men:
		var f := i % files
		var p := Vector2(-s.x / 2.0 + (f + 0.5) * fr, -s.y / 2.0 + (i / files + 0.5) * rd) + add[f]
		if banded_now:
			p += Vector2((_band_hash(i, 4.0) - 0.5) * 2.0 * BAND_LOOSE.x, (_band_hash(i, 5.0) - 0.5) * 2.0 * BAND_LOOSE.y)
		out[i] = p
	if banded_now:
		if native_clear and ClassDB.class_exists("Crowd"):
			if _calc == null:
				_calc = ClassDB.instantiate("Crowd")
			out = (_calc.keep_clear(out.to_byte_array().to_float32_array(), files) as PackedFloat32Array).to_byte_array().to_vector2_array()
		else:
			_keep_clear(out, files)
	return out


## The nudging worked out by the body module (the same steps, to the last bit: tests/keep_clear_same.gd
## checks it; 13 Dec 2026, 3.6: 14 ms each time 1,000 riders took a new shape, the frame stalled).
static var native_clear := true
static var _calc = null


## Riders off their places (BAND_LOOSE) must not stand inside each other: no touching for no
## reason (Game Design 3.4d). Each rider and his neighbours (beside him and in the ranks before
## and behind) are nudged apart, half each, until their horses are BAND_CLEAR apart. Horses face
## the front (along y), so each is a line 2 * RIDER_HALF long with RIDER_RAD round it.
const RIDER_RAD := 0.3     # as bodies.gd RIDER_BODY
const RIDER_HALF := 0.7
const BAND_CLEAR := 0.06   # the least gap between two horses standing (6 cm)

static func _keep_clear(p: PackedVector2Array, files: int) -> void:
	var n := p.size()
	var need := 2.0 * RIDER_RAD + BAND_CLEAR
	for pass_n in 8:
		var moved := false
		for i in n:
			var f := i % files
			for j in [i + 1, i + files - 1, i + files, i + files + 1]:
				if j >= n or (j == i + 1 and f == files - 1) or (j == i + files - 1 and f == 0) or (j == i + files + 1 and f == files - 1):
					continue
				var d: Vector2 = p[j] - p[i]
				# the nearest points of the two lines (both along y)
				var gy := maxf(absf(d.y) - 2.0 * RIDER_HALF, 0.0)
				var v := Vector2(d.x, signf(d.y) * gy)
				var l := v.length()
				if l >= need:
					continue
				var dir := v / l if l > 1e-4 else Vector2(1.0 if (i % 2 == 0) else -1.0, 0.0)
				var push := dir * (need - l) * 0.5
				p[i] -= push
				p[j] += push
				moved = true
		if not moved:
			break


## The formation's outline on the ground (front edge first: points 0 and 1).
static func poly_of(kind: String, men: int, ranks: int, center: Vector2, angle: float) -> PackedVector2Array:
	var h := size_of(kind, men, ranks) / 2.0
	return PackedVector2Array([
		center + Vector2(-h.x, -h.y).rotated(angle),
		center + Vector2(h.x, -h.y).rotated(angle),
		center + Vector2(h.x, h.y).rotated(angle),
		center + Vector2(-h.x, h.y).rotated(angle),
	])


static func walk_speed(kind: String) -> float:
	return KINDS[kind]["walk"]


## Speed in m/s at one of PACES.
static func pace_speed(kind: String, pace: String) -> float:
	return KINDS[kind][pace]


## ---------------------------------------------------------------- combat (Game Design, section 8)
## No stamina, no health, no morale. Only men touching an enemy fight (Strategikon XII B 16;
## Lanchester's linear law): on a front or rear edge the men of that rank along the overlap,
## on a side the end man of each rank. Men facing away from the enemy don't fight back.
## Each enemy man in contact puts this many of our men out of the fight a minute, by the
## edge of ours he touches (decided, P2). Chasing rates are estimates.
## "turned": the rear when the back half has turned to face it (4.4). Taken by surprise and
## tripping over one another they die only a little slower than with their backs to him
## (decided: "only decrease a little"; a fifth less is an estimate). It buys time, no more.
## Side and rear (12-13 Dec 2026). Your words: "men who are attacked from behind must die in a few seconds",
## "Being struck from the side also must be close to that"; then your table, "Complete Left vs. Right
## Table": seconds for one enemy man in contact to kill one of ours, the middle of each range taken:
##                 right side (no shield)   left side (shield side)   behind
##   horseman      1.5-2.5 -> 2             2.5-3.5 -> 3              1-2 -> 1.5
##   foot soldier  3.5-5 -> 4.25            5-7 -> 6                  3-4 -> 3.5
## The shield is on the left arm: a blow on the right lands on unshielded men; on the left the packed
## men can't turn their shields sideways. "turned" (facing both ways) stays a fifth slower than behind.
## The "side" and "rear" below are the foot soldier's (the side the mean of left and right), for sums
## that don't know who strikes or from which side; _kill picks the true one.
const KILL := {"front": 0.01, "side": (60.0 / 4.25 + 60.0 / 6.0) * 0.5, "rear": 60.0 / 3.5, "turned": 60.0 / 3.5 * 0.8}
const KILL_SIDE_RIGHT := {"rider": 60.0 / 2.0, "foot": 60.0 / 4.25}
const KILL_SIDE_LEFT := {"rider": 60.0 / 3.0, "foot": 60.0 / 6.0}
const KILL_REAR := {"rider": 60.0 / 1.5, "foot": 60.0 / 3.5}
## The danger bar's forecast (13 Dec 2026, your figures, "Danger Bar Projection Rate (Per Enemy Man /
## Min)"): the rates above are the first seconds of contact; over the bar's 15 minutes the bar
## counts these instead (each about a sixtieth of the blow's rate: as if the blows went on at full
## pace for some 15 seconds). Only the bar and the AI's forecasts use them; the blows themselves fall
## at the rates above. Your reason: "Your previous kill rates ... describe peak burst lethality during
## the first few seconds of contact - before defenders turn, before dead bodies clog the spacing,
## and before a horse loses momentum." Front unchanged.
const BAR_RATE := {"front": 0.01, "side": (0.16 + 0.22) * 0.5, "rear": 0.28, "turned": 0.28 * 0.8}
const BAR_SIDE_RIGHT := {"rider": 0.50, "foot": 0.22}
const BAR_SIDE_LEFT := {"rider": 0.35, "foot": 0.16}
const BAR_REAR := {"rider": 0.65, "foot": 0.28}   # (also men running, struck in the back)
const KILL_CHASE_RIDER := 60.0 / 1.5   # men running away, struck in the back by a horseman: as behind
## Archers struck head-on fall at the right side's rate, the blow and the forecast alike: no shield,
## no spear, no close ranks (13 Dec 2026, your words: "Archers struck head-on should fall at the new
## side rate ... Use the Unshielded Side (Right Side) rates from your table for archers hit head-on,
## since archers carry no left-arm shield"): KILL_SIDE_RIGHT and BAR_SIDE_RIGHT, by who strikes.
const COVER_QUIET := 10.0      # a group under arrows lowers its shields this long after the last one (9.1, estimate)
const KILL_CHASE_FOOT := 60.0 / 3.5   # men running away, struck in the back by a foot soldier: as behind
## Of the men put out, the share who die (the rest are wounded). Estimates.
const DEAD_FRONT := 1.0 / 3.0  # a frontal fight, and arrows
const DEAD_OTHER := 2.0 / 3.0   # side, rear, running
## (Fighting in bursts with rests between, struck 13 Dec 2026: "Can you remove the rest groups take
## between fighting?" Two groups face to face fight on without a break.)
## A fight is over when nobody has touched or shot at the group for this long (estimate: the old
## rest's length); its next fight's danger bar counts afresh.
const FIGHT_OVER := 300.0
## Walking backwards, still facing the enemy (6.3). Gait studies of young adults on a pressure
## mat: forward 1.38 m/s, backward 0.83 m/s at their own comfortable pace, so backwards is
## 0.6 of forwards (Baylor, 20 young adults; older adults 0.73 of 1.36, 0.54). At full
## stretch people switch from walking to running backwards at 1.63 m/s against about 2.0 m/s
## forwards (Hreljac et al. 2005). Men in ranks keeping their line, facing the enemy, are held
## to the comfortable share: 0.6 of their forward pace. So infantry 0.78 m/s at the walk
## (was 0.65, half the walk) and 0.96 at the quick step, the most they can do backwards.
const BACK_SHARE := 0.6
const BACKWARDS := 0.78   # infantry walking backwards: 0.6 of the 1.3 walk
## The stances (the next update, Part 2, 13 Dec 2026): front blows given (out) and taken (in). PUSH by its
## Force f (0 to 1): out 1 + 0.25 f, in 1 + 0.15 f.
const HOLD_OUT := 0.5
const HOLD_IN := 0.5
const PUSH_OUT := 0.25
const PUSH_IN := 0.15
## The danger bar (8.5, decided 6 Dec 2026). For each group, in its present fight:
##   bar = (men put out so far in this fight + men it will lose over the next fighting burst at
##          the strikes on it now) / men it had when this fight began
## A fight begins when the group is touched or shot at after re-forming, or after a pause's length
## with nobody touching or shooting it. Each group is defeated on its own bar alone.
const BAR_HORIZON := 900.0     # the danger bar looks 15 minutes ahead (8.5)
const BAR_BACK := 0.2          # it falls back a bowshot and re-forms (estimate: half of BAR_FLEE)
const BAR_FLEE := 0.4          # it flees the field (Helmbold: losing sides mostly broke before 40%)
## Running men jog back at 2.6 m/s (estimate). A beaten group runs back a bowshot (Strategikon
## III.12: "a bowshot or two"), on while the enemy is still on its heels, but at most two
## bowshots and never past the front of its own camp (XII.B.13: "not go beyond the wagons").
## There it stops, re-forms and takes orders again: nobody runs out of the battle.
const RUN_SPEED := 2.6
## Past the field's edge, out of sight: the view never shows more than 1,500 m beyond it (camera_rig.view_margin).
## A group fleeing the field is taken off once its last man is this far out (15 Dec 2026, 3.4a C).
const OUT_OF_SIGHT := 1500.0
const BOWSHOT := 300.0         # m (the length is an estimate; the camp stands one behind the army)
const RUN_BACK := BOWSHOT
const RUN_BACK_MAX := 2.0 * BOWSHOT
const ON_HEELS := 50.0         # m: an enemy this near is on their heels (estimate)
const REFORM_TIME := 30.0      # s standing to re-form (estimate)

## ---------------------------------------------------------------- arrows (Game Design, section 9, 9.2)
## 6 shots a minute (estimate), each putting a man out 1 time in 200 within 133 m (Devereaux: 1 in
## 100 to 1 in 200), half that out to 300 m (Strategikon ranges; halving an estimate), nothing beyond.
## The arrows (13 Dec 2026, your figures): 15 minutes of shooting a man (90 arrows), one minute used
## for each minute they shoot; 0.40 of a minute back for each minute they don't, unless fighting or
## fleeing; once empty, no shooting till a minute's worth is back.
const AMMO_FULL := 15.0         # minutes of shooting (90 arrows at 6 a minute)
const AMMO_REFILL := 0.40       # minutes of arrows back for each minute they rest
const AMMO_LOCK := 1.0          # empty: no fire orders till this much is back (6 arrows a man)
const AMMO_LOW := 0.25          # the arrows bar turns to warning at this share
const SHOTS_PER_MIN := 6.0
const ARROW_NEAR := 133.0
const ARROW_FAR := 300.0
const ARROW_HIT := 0.005        # within 133 m, shot straight at the men (rows 1-3)
const ARROW_HIT_FAR := 0.0025   # lobbed: beyond 133 m, and from row 4 back at any range
const DIRECT_ROWS := 3          # the rows that see the target and shoot straight
## Shields, by where the arrows come from (13 Dec 2026): from the front or the left (the shield
## side) lobbed arrows are a tenth as likely to hit, straight ones a quarter; from the right or
## behind, or on men fighting or fleeing, the shields count for nothing. Archers carry none.
const SHIELD_FAR := 0.10
const SHIELD_NEAR := 0.25
const SHIELD_ARROWS := 0.1      # a group in shield wall: a tenth, at any range, from the front or left (4.3)
const HORSE_ARROWS := 2.0       # a horse is a bigger mark: riders hit twice as often
## The fire box (13 Dec 2026): ground the archers rain arrows on. At most 12 m² an archer and the
## group's width and 15 m across, at least 10 m by 10 m, all of it within 300 m of their front row.
## Full strength up to 6 m² an archer; bigger, the arrows thin out, down to half.
const BOX_AREA := 12.0
const BOX_DENSE := 6.0
const BOX_WIDER := 15.0
const BOX_MIN := 10.0


## Deeper targets catch more of the arrows that miss the front (13 Dec 2026): 1 at 4 rows, 1.4 at 8.
static func depth_arrows(rows: int) -> float:
	return minf(2.0, 0.6 + 0.1 * rows)


## Arrows left as minutes and seconds of shooting (MM:SS).
static func mm_ss(minutes: float) -> String:
	var s := roundi(maxf(minutes, 0.0) * 60.0)
	return "%02d:%02d" % [s / 60, s % 60]


## Setting: show each group's name over its symbol (off: the symbols are enough).
static func show_names() -> bool:
	return bool(Settings.get_v("battle", "names"))


static func set_show_names(on: bool) -> void:
	Settings.put("battle", "names", on)


## Setting: see the enemy's danger bars (8.5). Off by default: you can't see how near his men are
## to breaking. Against the AI only; in a battle against a friend they are always hidden.
static func show_enemy_bars() -> bool:
	return bool(Settings.get_v("battle", "enemy_bars"))


static func set_show_enemy_bars(on: bool) -> void:
	Settings.put("battle", "enemy_bars", on)


## Setting: messengers carry orders at the start of a battle against the AI (on by default; M
## switches it in the battle).
static func messengers_start() -> bool:
	return bool(Settings.get_v("battle", "messengers"))


static func set_messengers_start(on: bool) -> void:
	Settings.put("battle", "messengers", on)


static func metres_text(m: float) -> String:
	if m >= 1000.0:
		return "%.2f km" % (m / 1000.0)
	return "%d m" % roundi(m)


static func time_text(seconds: float) -> String:
	var s := ceili(seconds)
	if s >= 3600:
		return "%d:%02d:%02d" % [s / 3600, (s / 60) % 60, s % 60]
	return "%d:%02d" % [s / 60, s % 60]


## The two U manoeuvres (Game Design 6.4). Feigned U retreat: the men turn about, each in his
## place, and run back with their backs to the enemy as if beaten (up to the jog, 2.6 m/s, the
## charge pace); once the U stands they turn about again to face him. Backstep U: the same U,
## walked backwards facing the enemy (up to 0.6 of the quick step). Either way the centre goes
## back to the place clicked while the ends hold their ground (FEIGN_ENDS), so the line bends into a U; the
## line itself never turns or spins.
## The feigned run thins the line (6.4b): every other man steps out to the side as they go, so
## the ranks halve and the front doubles, as the Strategikon's drill halves the depth (XII B.16),
## and as Hannibal's centre at Cannae was a thin line (Polybius III.113-115). It looks like a
## rout, and the wider the line the longer the ends of the U.
## If the enemy follows into the U, the ends close round him at the walk (6.4b): the men of each
## end turn inward and file along his side, as the Africans at Cannae faced inward on the Roman
## flanks (Polybius III.115), and those past his rear rank fold in behind him. Ends too short to
## get past his rear only take his flanks: the U has failed to close.
const FEIGN_SPEED := 2.6
const RIDER_FEIGN_SPEED := RUN_SPEED * 4.0   # riders feigning flight gallop as riders fleeing do (3.4a D)
## How far ahead of the centre the ends stand when the U is made, as a share of the centre's
## way back: 1, the ends hold their ground and only the centre gives way, as at Cannae (Polybius
## III.115, Livy XXII.47: the Africans on the wings stood while the centre fell back).
const FEIGN_ENDS := 1.0
## Foot press after an enemy who has stepped out of their reach for this long after the touch
## ends (3.4b; estimate): long enough for one stepping back to open the ground before them.
const PRESS_AFTER := 10.0
const TURN_TIME := 2.0   # seconds for the men to turn about, each in his place (estimate)


## The ranks a group runs a feigned retreat in (6.4b): half as deep, but never shallower than
## the Strategikon allows: foot "no shallower than four" (XII B.17), horse never under five
## (II.6). A group already that thin stays as it is.
static func thin_ranks(kind: String, ranks: int) -> int:
	var least: int = 5 if KINDS[kind]["cav"] else 4
	return maxi(ceili(ranks / 2.0), least) if ranks > least else ranks


## How far round an enemy the ends of a U can get (6.4b), from the geometry: each end is
## (W - w - 1)/2 m long beyond the hollow (W our front, w his, 0.5 m clear each side); to close
## it must run the length of his side (his depth d, from our front rank to 0.5 m past his rear)
## and then half his front behind him. Returns the share of the way behind him the ends reach:
## 1 or more closes the U; 0 to 1 gets partly behind; below 0, only part of his flanks.
## So a U closes when W >= 2d + 2w (about): twice his front and twice his depth.
static func u_reach(kind: String, our_w: float, our_d: float, his_w: float, his_d: float) -> float:
	var fr := float(KINDS[kind]["frontage"])
	var rd := float(KINDS[kind]["rank_depth"])
	var arm: float = (our_w - his_w - 1.0) * 0.5 - fr * 0.5
	var l1: float = his_d + 0.5 + 0.3 + rd * 0.5   # from our front rank to past his rear (0.3 m: the fronts' gap)
	var l2: float = maxf(his_w * 0.5 + 0.5 - fr, fr)
	if arm < l1:
		return (arm - l1) / l1
	return (arm - l1) / l2

## How far ahead of the centre a file at y (across the front, from its middle) stands in the
## U: 0 inside the hollow (lo..hi, where an enemy has come in), rising smoothly to the full
## bend at the ends.
static func arm_ahead(y: float, half_w: float, bend: float, hollow: Vector2) -> float:
	if bend <= 0.0:
		return 0.0
	var lo: float = clampf(hollow.x, -half_w, half_w)
	var hi: float = clampf(hollow.y, -half_w, half_w)
	var t := 0.0
	if y > hi:
		t = (y - hi) / maxf(half_w - hi, 0.1)
	elif y < lo:
		t = (lo - y) / maxf(lo + half_w, 0.1)
	return bend * smoothstep(0.0, 1.0, clampf(t, 0.0, 1.0))


## Where a man of a U stands (6.4b). lx: across the front from the middle; ly: back from the
## middle of the group (+ is back), in his place before the U; front_ly: the front rank's ly;
## deep: the depth of the ranks. Returns (lx, ly, how far he has turned, in radians).
## wrap: 0 the plain U, 1 the ends closed round the enemy in the hollow; wrap_on: the hollow
## (lo, hi) and how far ahead of the middle the enemy's rear rank stands (+0.5 m).
## The ends close as the Africans did at Cannae: they face inward onto his flanks (Polybius
## III.115) and close straight in. The files nearest the hollow close on his side, one to each
## pace of it. The rest, out beyond his rear rank, sweep in behind him: the outermost take the
## places nearest his corner and those further in go on towards the middle, so no man crosses
## another's way. If an end is longer than the way round, the men left over stand behind the
## first as another layer of ranks.
## Where a man of a U stands (lx across, ly from front to back, z his facing against the
## group's), with its ends closing round an enemy in it: wrap 0 to 1 of the way (6.4b).
## The ends close as drilled foot do, never as a crowd (Asclepiodotus X: face, march in file, face
## again; Ilipa, Cynoscephalae): each man turns the way he is to go and walks in his file, the
## men of one rank one behind the other in the same lane, keeping their order; at his place he
## turns to face the enemy, and the ranks stand again. All walk at the same pace, so the nearest
## places fill first and the rest come up one after another. A man going along his flank first
## steps across to his rank's lane beside it, then walks along it; one going behind him first
## walks on past his rear to his rank's lane there, then in across his back. wrap is the share
## of the longest of these walks done (u_close_len), so each is at walk pace.
## held: an end held by another enemy group fighting it (1 left, 2 right) doesn't close; the
## other closes alone, along his flank and across his whole back (6.4b).
static func u_place(lx: float, ly: float, half_w: float, front_ly: float, deep: float, fr: float, bend: float, hollow: Vector2, wrap: float, wrap_on: Vector3, close_len := 0.0, held := 0) -> Vector3:
	var p := Vector3(lx, ly - arm_ahead(lx, half_w, bend, hollow), 0.0)
	if wrap <= 0.0:
		return p
	var path: Array = u_close_path(lx, ly, half_w, front_ly, deep, fr, bend, hollow, wrap_on, held)
	if path.is_empty():
		return p
	var a: Vector2 = path[0]
	var c: Vector2 = path[1]
	var q: Vector3 = path[2]
	var walked: float = wrap * (close_len if close_len > 0.0 else u_close_len(half_w, front_ly, deep, fr, bend, hollow, wrap_on, 1.5, held))
	var l1: float = a.distance_to(c)
	var l2: float = c.distance_to(Vector2(q.x, q.y))
	if walked >= l1 + l2 - 0.01:
		return q   # at his place, turned to face the enemy
	if walked < l1:
		var v: Vector2 = (c - a) / maxf(l1, 0.001)
		var at: Vector2 = a + v * walked
		return Vector3(at.x, at.y, atan2(v.y, v.x) + PI * 0.5)   # facing the way he walks
	var v2: Vector2 = (Vector2(q.x, q.y) - c) / maxf(l2, 0.001)
	var at2: Vector2 = c + v2 * (walked - l1)
	return Vector3(at2.x, at2.y, atan2(v2.y, v2.x) + PI * 0.5)


## A closing man's walk (u_place): where he starts, the corner where he turns into his rank's
## lane, and his place and facing there. Empty for men of the centre, who don't move.
static func u_close_path(lx: float, ly: float, half_w: float, front_ly: float, deep: float, fr: float, bend: float, hollow: Vector2, wrap_on: Vector3, held := 0) -> Array:
	var lo: float = wrap_on.x
	var hi: float = wrap_on.y
	var sgn := 0.0
	var s := 0.0
	var arm := 0.0
	if lx > hi:
		sgn = 1.0
		s = lx - hi - fr * 0.5
		arm = half_w - hi - fr * 0.5
	elif lx < lo:
		sgn = -1.0
		s = lo - lx - fr * 0.5
		arm = lo + half_w - fr * 0.5
	else:
		return []
	if (sgn > 0.0 and held & 2) or (sgn < 0.0 and held & 1):
		return []   # this end is held by another of his groups: it stays and fights
	s = maxf(s, 0.0)
	var p := Vector2(lx, ly - arm_ahead(lx, half_w, bend, hollow))
	var edge: float = hi if sgn > 0.0 else lo
	var back: float = ly - front_ly   # his rank: each rank keeps its own lane, stacked outward
	var a0: float = -front_ly
	var l1: float = maxf(wrap_on.z - a0, 0.0)
	# (a U never closes behind him: your words, 12 Dec 2026, "A U doesn't close around the back. Only if
	# a cavalry group comes and attacks and cover the behind of the enemy group, only then it works." The
	# arms line his flanks up to his back corners, one file to each pace of it; the men left over keep
	# their places in the arm. Found 12 Dec 2026: stacked as more ranks further out, with little of his
	# flank inside the U they made dozens of ranks, one man walking 783 m)
	if s >= l1 or l1 < fr:
		return []
	# along his side, facing in: across to the lane, then along it
	var q := Vector3(edge + sgn * back, -(a0 + s), -sgn * PI * 0.5)
	return [p, Vector2(q.x, p.y), q]


## The longest walk of any man of a U closing round an enemy (u_close_path): the closing takes
## it at the walk.
static func u_close_len(half_w: float, front_ly: float, deep: float, fr: float, bend: float, hollow: Vector2, wrap_on: Vector3, rank_depth := 1.5, held := 0) -> float:
	var best := 0.0
	var x := -half_w + fr * 0.5
	while x < half_w:
		if x > wrap_on.y or x < wrap_on.x:
			for ly in [front_ly, front_ly + maxf(deep - rank_depth, 0.0)]:
				var path: Array = u_close_path(x, ly, half_w, front_ly, deep, fr, bend, hollow, wrap_on, held)
				if not path.is_empty():
					var c: Vector2 = path[1]
					var q: Vector3 = path[2]
					best = maxf(best, (path[0] as Vector2).distance_to(c) + c.distance_to(Vector2(q.x, q.y)))
		x += fr
	return best

## How much of the way back a file of a U goes, 0 to 1, by its place across the front: the
## centre all the way, the ends none (they hold their ground). Only men going back turn about.
static func u_goes_back(lx: float, half_w: float, hollow: Vector2) -> float:
	return 1.0 - arm_ahead(lx, half_w, 1.0, hollow) * FEIGN_ENDS

## The ground a group stands on, bent into its U (a plain rectangle when straight).
static func u_poly(kind: String, men: int, ranks: int, center: Vector2, angle: float, bend: float, hollow: Vector2, wrap := 0.0, wrap_on := Vector3.ZERO, held := 0) -> PackedVector2Array:
	if bend <= 0.0:
		return poly_of(kind, men, ranks, center, angle + PI / 2.0)
	var s := size_of(kind, men, ranks)
	var fr := float(KINDS[kind]["frontage"])
	var rd := float(KINDS[kind]["rank_depth"])
	var f := Vector2.from_angle(angle)
	var side := Vector2.from_angle(angle + PI / 2.0)
	var front := PackedVector2Array()
	var rear := PackedVector2Array()
	var front_ly: float = -s.y * 0.5 + rd * 0.5
	var cl: float = u_close_len(s.x * 0.5, front_ly, s.y, fr, bend, hollow, wrap_on, rd, held) if wrap > 0.0 else 0.0
	for i in 61:
		var y: float = lerpf(-s.x * 0.5, s.x * 0.5, i / 60.0)
		var a := u_place(y, -s.y * 0.5, s.x * 0.5, front_ly, s.y, fr, bend, hollow, wrap, wrap_on, cl, held)
		var b := u_place(y, s.y * 0.5, s.x * 0.5, front_ly, s.y, fr, bend, hollow, wrap, wrap_on, cl, held)
		front.append(center + side * a.x - f * a.y)
		rear.append(center + side * b.x - f * b.y)
	for i in range(rear.size() - 1, -1, -1):
		front.append(rear[i])
	return front

## Sideways, still facing the front (17 Dec 2026, your words: "Look up realistic pace of walking backwards, and walking
## sideways and check if it applies properly relative to the forward walking speed"). Side-stepping studies: a comfortable
## sideways walk is 0.58 to 0.61 m/s (Handford & Srinivasan), against about 1.3 to 1.4 forwards: 0.45 of the forward pace.
## (It was 0.2, a fifth: 0.26 m/s at the walk, half what people really do.)
const SIDE_SHARE := 0.45


## The share of its forward pace a group of foot keeps going a way `c` = the cosine between its facing and its way:
## 1 straight on, BACK_SHARE straight back, SIDE_SHARE square to the side, and between them along an ellipse.
static func dir_share(c: float) -> float:
	var a: float = 1.0 if c >= 0.0 else BACK_SHARE
	var s2: float = maxf(1.0 - c * c, 0.0)
	return 1.0 / sqrt(c * c / (a * a) + s2 / (SIDE_SHARE * SIDE_SHARE))


## A group's speed walking backwards, facing the enemy, at a pace (no faster than its quick
## step: nobody charges backwards).
static func back_speed(kind: String, pace: String) -> float:
	var p := pace if pace in ["walk", "quick"] else "quick"
	return pace_speed(kind, p) * BACK_SHARE


## The speed slider of each manoeuvre (6.4): the slowest and the fastest it may be set to, and
## where it starts. Never faster than the men can really go that way: the feigned retreat is
## run with their backs to the enemy, up to the jog (2.6 m/s, the charge pace); the backstep U
## is walked backwards facing him, up to 0.6 of the quick step (0.96 m/s on foot).
static func manoeuvre_speeds(kind: String, manoeuvre: String) -> Vector3:
	if manoeuvre == "backstep":
		return Vector3(0.2, back_speed(kind, "quick"), back_speed(kind, "walk"))
	if manoeuvre == "wings":
		# the ends march forward, facing the enemy: up to the quick step
		return Vector3(0.3, pace_speed(kind, "quick"), walk_speed(kind))
	# a feigned retreat, riders only (6.4): up to the gallop of men fleeing (3.4a D)
	return Vector3(1.0, RIDER_FEIGN_SPEED, RIDER_FEIGN_SPEED)


## The front a U needs to close behind an enemy w wide and d deep (6.4b): u_reach() = 1.
static func u_width_to_close(kind: String, his_w: float, his_d: float) -> float:
	var fr := float(KINDS[kind]["frontage"])
	var rd := float(KINDS[kind]["rank_depth"])
	var l1: float = his_d + 0.5 + 0.3 + rd * 0.5
	var l2: float = maxf(his_w * 0.5 + 0.5 - fr, fr)
	return 2.0 * (l1 + l2 + fr * 0.5) + his_w + 1.0
