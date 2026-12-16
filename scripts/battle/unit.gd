extends RefCounted
## One formation on the battlefield (a block of infantry or a group of riders).
## Its size on the ground comes from the shared rules: files x ranks, so as men fall the
## files close up and the line gets narrower.

const Rules = preload("res://scripts/rules/rules.gd")
const RideScript = preload("res://scripts/battle/ride.gd")
const Shapes = preload("res://scripts/battle/shapes.gd")
const COL_FILES := 10   # (as ride.gd)
const HEAD_ROWS := 6

var id := 0
var side := 0            # 0 = player, 1 = enemy
var type := ""           # the rules' kind: infantry, spearmen, archers, light_cav, heavy_cav, camel, guard
var name := ""
var stats: Dictionary = {}   # name, usual size, bow range (unit_types.gd)
var ranks := 8            # ranks deep (the last perhaps not full)
var wide := 0             # files wide it keeps as it loses men (4.2); 0: the files follow from the ranks

var men := 0.0
var max_men := 0.0
var ammo := 0.0           # minutes of shooting left in each archer's quiver (9.2): 15 full
var ammo_lock := false    # emptied: no fire orders till Rules.AMMO_LOCK minutes are back (9.2)
var shooting := false     # its archers loosed arrows this step (at a group or into its fire box)
var dead := 0.0           # men killed (the rest of those put out are wounded)
var wounded := 0.0

var pos := Vector2.ZERO
var angle := 0.0          # facing direction in radians (0 = east)
var move_target := Vector2.ZERO
var has_move := false
var fast := false         # ordered to go at the quick pace (infantry full step, horses trot)
var attack_target = null  # another unit, or null
var withdrawing := false  # pulling out of a fight on orders
var pending: Array = []   # orders received, waiting out the delay: [seconds left, order]

var state := "idle"       # idle, moving, fighting, routing, gone
var pace := "still"       # still, walk, quick, charge, fight
var engaged: Array = []   # enemy units in contact this step
var touches: Array = []   # this step: {foe, edge (of ours touched), foe_edge, foe_men (his men in contact), my_men}
var trapped := false      # touched on a side or the rear by an enemy still fighting
var push := 0.0           # this step: metres a second it moves along its facing from pushing (+ forward)
var stance := ""          # HOLD or PUSH while an enemy touches it, else "" (neutral) (7.3, 15 Dec 2026)
var force := 1.0          # PUSH's Force slider, 0 to 1
var cleared := {}          # PUSH (7.3, 15 Dec 2026): enemy group id -> his men put out at the front toward the next rank cleared
var push_owed := 0.0       # PUSH: metres still to step forward into ranks it has cleared
var pushed_owed := 0.0     # metres still to be shoved back by an enemy that cleared a rank of ours
var sb := PackedFloat32Array()        # the stair-step seam on one grid (7.3 Part 3; front and side, 16 Dec 2026): metres each file stands back
var ss := PackedFloat32Array()        # ... and each row stands aside, toward its right above 0 (your words: "`shift_back[col]`", "`shift_side[row]`")
var sb_owed := PackedFloat32Array()   # metres each file is still to be shoved
var ss_owed := PackedFloat32Array()   # metres each row is still to be shoved
var seam_hold := {}                   # file + row * files -> Vector2: metres a man is held short of his shift, his cell taken (the corner guard)
var fpush := PackedFloat32Array()        # a shape (0.6 step 4): how far each place's file is shoved back, along the way its men face (m)
var fpush_owed := PackedFloat32Array()   # (still to walk back to it)
var pushed_way := Vector2.ZERO        # the way it is shoved when the whole group is (a unit vector on the field)
var sels: Array = []       # its shield selections (7.4): each {"id", "legs" (counted from the nearer edges, shell.gd), "target"
                           # (an enemy group's id, or -1: outward), "on", "colour" (an index into Shell.COLOURS)}
var sel_next := 0         # the id the next selection gets
var face_lock := -1       # the first enemy group to attack it, whom it turned to face and keeps facing (16 Dec 2026), or -1
var lock_fresh := true    # out of every fight since: the next enemy to attack it is the first again
var lock_quiet := 0.0     # seconds the locked enemy has had no man touching it
var face_q := 0            # its men turned on their spots against its front (the lock): quarter turns, 1 right, -1 left, 2 about
var formation := "line"     # the shape it stands in (0.6, shapes.gd): line, column, wedge, bowl, square, circle, lbend, echelon
var shape_n := 0           # a listed shape (wedge, square, circle): the men it was built for
var shape_ranks := 8        # (the U, L-Bend and Echelon: the ranks of the Line they were bent from)
var shape_left := PackedInt32Array()   # a listed shape: the places of it still kept, as men fall (shapes.gd listed_from)
var shape_ver := 0        # (bumped whenever shape_left changes)
var form_start := PackedVector2Array()   # walking into a new shape by an order (0.6 step 3): where each place started, in the group's frame (its man where he stood); empty otherwise
var form_was := {}        # (the shape it stood in before that order: back to it if they fall back on the way)
var free := {}            # frozen where they stood on the way (formation "free"): the places under them, Shapes.free_full
var _shape_at := -1
var _shape_now := {}
var manoeuvre := ""        # the scripted manoeuvre under way (0.6 framework; none built yet), ended only by battle.end_manoeuvre
var script_stance := false # HOLD or PUSH set by that manoeuvre, not by you: put back to none when it ends
var shield := false       # in shield wall: arrows hit a tenth as often; it can't move or push (4.3)
var cover := false        # foot under arrows, shields raised on their own (9.1, 9.2); they go on with their orders
var arrow_quiet := 0.0    # seconds since the last arrow reached it, while its shields are up
var both := false         # facing both ways: the back half of the ranks turned to the rear (4.4)
var feign := false        # going back into a U (6.4): a feigned retreat or a backstep U
var feign_kind := "feign" # "feign": turned about and running; "backstep": walking backwards facing the enemy
var feign_speed := 2.6    # m/s the centre goes back at (the manoeuvre's speed slider)
var feign_there := false  # the centre has reached its place (a feigned retreat then turns about again)
var turn := 0.0           # how far the men have turned about, 0 (facing the enemy) to 1 (backs to him)
var feign_from := Vector2.ZERO   # where the centre started its run
var feign_to := Vector2.ZERO     # where the centre runs to (the place clicked)
var bend_from := 0.0      # the bend when the run began
var bend_add := 0.0       # how much more the ends will stand ahead of the centre at the end of the run
var bend := 0.0           # metres the ends stand ahead of the centre (0: a straight line)
var straighten := false   # the U cancelled: the ends step back level with the centre
var hollow := Vector2.ZERO   # this step: across the front (lo, hi), where an enemy has come into the U
var closed_on: Array = [] # "enemy id:side" or "enemy id:rear" the ends have closed on (for the news)
var last_order := ""      # the last order that changes where or how the group stands (6.7): move, attack, feign, backstep, arrange
var before := {}          # the formation it had before that order: {"ranks", "shield", "both"}
var chasing := false      # going after an enemy it was fighting who turned and ran (10); Halt stops it
var wrap := 0.0           # the ends closing round an enemy in the U (6.4b): 0 not at all, 1 closed
var held := 0             # ends of the U held by another enemy group fighting them, so not closing: 1 left, 2 right
var loose := false        # foot out of their ranks, pressed into open ground in a fight (3.4b): till an order
var regroup := false      # walking back into their ranks after being loose (3.4b)
var fought_at := -1.0e9   # battle time it last touched an enemy (3.4b: men press after one who has just stepped away)
var fallen := 0   # whole men put out since the bodies last took them away: the struck men fall (8.1)
var halted := false   # told to Halt in the fight: they stand in their ranks till this fight is over (3.4b)
var lead := 0         # which player on its side commands it, when two or more share a side (0 = the first)
var wrap_on := Vector3.ZERO   # what they close round: the hollow (lo, hi) and how far ahead his rear stands
var reform_from := 0      # re-forming into a new width and depth: the ranks it had (0: not re-forming)
var reform_t := 1.0       # how far the men have got to their new places, 0 to 1
var reform_len := 0.0     # seconds the walk to the new places takes
var run_clear := 0.0      # running and stopped: seconds spent re-forming
var run_from := Vector2.ZERO   # where it broke and began to run
var run_stop := false     # has run back far enough: standing, re-forming
var run_best := 0.0       # how far on its way it has got at best (8.6): no headway for RUN_STALL and it stops
var run_stall := 0.0      # seconds without headway
var run_walled := false   # falling back, stopped by a wall: the edge of the field or one of their own groups (8.6)
var can_rally := true
var fight_n0 := 0.0       # men it had when its present fight began (0: not in a fight)
var clear_for := 0.0      # seconds with nobody touching or shooting it
var bar := 0.0            # the danger bar (8.5): share of fight_n0 put out so far and coming
var arrow_exp := 0.0      # this step: men the arrows on it will put out over the bar's horizon
var vuln := [0.0, 0.0, 0.0]   # last step: how much worse the blows on its front, side, rear fall for the pressure on its men (0..1; 3.4d)
var crushed := 0.0       # its men crushed to death, not yet put out (3.4d: each man his own count)
var pressure := 0.0      # last step: the most pressure on any of its men (N)
var crushing := 0        # last step: its men over their crush mark
var fleeing := false      # past the end of the bar: running from the field, never to re-form
var run_dir := Vector2.ZERO   # falling back through an open side: that way, until clear of the enemy
var run_to := Vector2.INF  # running: the place they gather at, out of every enemy's reach (8.6, 11 Dec 2026); INF: none
var run_check := 0.0     # running: time since that place was last checked
var run_out := Vector2.INF # running: where the way out past the enemy came out, when they broke (8.6)
var fire_box := {}         # ground its archers rain arrows on (9.2): {"pos", "angle", "w", "d"}; empty: none
var speed_now := 0.0
var fight_time := 0.0
var slide := 0             # blocked by another formation: side-stepping this way (+1 right, -1 left, 0 not)
var last_try := -1        # (for tests) which move the solid check let through last step
var free_time := 0.0      # seconds moving without being blocked
var w := 0.0              # width and depth, worked out once a step
var d := 0.0
var spotted := true       # enemy units: can the player see it?
var identified := true    # enemy units: is it near enough for the player to make out what it is?
var seen := [true, true]  # can side 0 / side 1 see this formation
var known := [true, true] # can side 0 / side 1 make out what it is
var selected := false
var order_seq := -1       # newest order applied (older messengers arriving late are ignored)

# its general (Game Design, section 5)
var gen_pos := Vector2.ZERO
var gen_back := Rules.GENERAL_BACK   # how far behind the group's rear he rides (you can set it)
var msg_free := Rules.MESSENGERS     # messengers with him, ready to ride
var msg_queue: Array = []            # orders waiting for a messenger to come back

# riding a route, splitting and joining (Game Design 6.5, 6.6; scripts/battle/ride.gd)
var col := false          # riding a route as a column: its block is the column's head
var col_stopped := false  # a column stopped where it stood (Cancel or Halt): it stays as it is till moved or arranged
var route: Array = []     # the points of the route still ahead of the head
var trail := PackedVector2Array()   # where the head has ridden, oldest first: the column follows it
var shift_from := PackedVector3Array()   # every man's place when the group last changed shape
var shift_mode := ""      # how the men are matched to their new places (ride.gd match_men)
var shift_axis := Vector2.ZERO
var shift_centre := Vector2.ZERO
var shift_start := -1.0e9 # battle time the change began
var shift_serial := 0     # counts the changes (the men's pieces work each one out once)
var form_at := {}         # forming line at a route's end: per edge ("front", "side", "rear"), when each
                          # of its riders reaches his place there (sorted battle times); empty when formed
var form_end := 0.0       # when the last of them is in place
var deep_col := false     # a route ended in a column gone straight in (6.5): once it touches the enemy it spreads along his line
var trail_ride := false   # its column ended at the enemy: the riders still back along its way ride on along it to the front, then to their places (6.5)
var spread_t := 0.0       # time since its line last grew a file each side
var spread_end := -1.0e9  # till then its riders ride to their new places at a canter (6.5, 13 Dec 2026)
var reform_d := {}        # foot re-forming: per edge, how far each man there has to walk (sorted)
var join_with = null      # riding up to join this part of the same unit
var heading := 0.0        # riders on the move: the way they ride (each faces it: 4.5)
var col_len := 0.0       # riders on a route: how far back along the trail the column reaches (Ride.column_length)
var tint := 0.0          # a part split off is drawn a shade paler, to tell the parts apart


## Where its general wants to be: straight behind the middle of its rear rank.
func gen_station() -> Vector2:
	if col and trail.size() >= 2:
		# riding a route: he trails behind the tail of the column, on the ground it rode over
		var s: PackedVector2Array = RideScript.samples(trail, RideScript.column_length(self) + gen_back, 1.0, 1)
		return s[0]
	return pos - facing() * (depth() * 0.5 + gen_back)


func setup(p_id: int, p_side: int, p_type: String, p_name: String, all_types: Dictionary, size_mult: float) -> void:
	id = p_id
	side = p_side
	type = p_type
	name = p_name
	stats = all_types[p_type]
	ranks = Rules.KINDS[p_type]["ranks"]
	max_men = round(float(stats["men"]) * size_mult)
	men = max_men
	ammo = Rules.AMMO_FULL if float(stats["range"]) > 0.0 else 0.0


func is_cav() -> bool:
	return Rules.KINDS[type]["cav"]


func is_active() -> bool:
	return state != "gone" and state != "routing"


## Re-forming after falling back (8.6): standing still, its men walking to their places.
func reforming() -> bool:
	return state == "routing" and run_stop and not fleeing


## Takes orders: an active group, or one re-forming (an order cuts the re-forming short: 8.6, decided
## 13 Dec 2026, "Player Issues a New Move Order Mid-Re-Form ... cancel the re-form timer").
func takes_orders() -> bool:
	return is_active() or reforming()


func facing() -> Vector2:
	return Vector2.from_angle(angle)


## Its shape for the rules (rules.gd files_of): its width once it has lost men, else its depth.
func shape() -> int:
	return -wide if wide > 0 else ranks


## Men still standing in the ranks (whole men).
func count() -> int:
	return maxi(int(ceil(men)), 1)


## Frontage: files times the room each man takes.
func width() -> float:
	if col:
		return mini(COL_FILES, count()) * float(Rules.KINDS[type]["frontage"])
	return size_now().x


## Depth: ranks times the distance between ranks. A column's block is only its head.
func depth() -> float:
	if col:
		return mini(HEAD_ROWS, ceili(float(count()) / mini(COL_FILES, count()))) * float(Rules.KINDS[type]["rank_depth"])
	return size_now().y


## The box its shape stands in (0.6): the Line's, or its shape's.
func size_now() -> Vector2:
	if not Shapes.listed(formation):
		return Rules.size_of(type, count(), shape())
	return shape_now()["size"]



## A listed shape (Wedge, Square, Circle) as it stands now: Shapes.listed_from for the places still kept. If men came or
## went another way than falling in the ranks, the first so many of what was kept.
func shape_now() -> Dictionary:
	var n := count()
	if shape_left.size() != n and fallen <= 0:   # (men struck but not yet out of the ranks: their places go when they do)
		if shape_left.size() > n:
			shape_left = shape_left.slice(0, n)
		else:
			if formation == "free" and free.has("pos") and free["pos"].size() < n:
				n = free["pos"].size()   # (no places for more men than stood there)
			shape_left = PackedInt32Array(range(n))
			shape_n = maxi(shape_n, n)
		shape_ver += 1
	if _shape_at != shape_ver:
		_shape_now = Shapes.cut(free, shape_left, type, false) if formation == "free" else Shapes.listed_from(formation, type, shape_n, shape_left, shape_ranks)
		_shape_at = shape_ver
	return _shape_now

## Its outline on the ground (the front edge first), as the rules' poly_of.
func poly() -> PackedVector2Array:
	var h := Vector2(width(), depth()) / 2.0
	var a := angle + PI / 2.0
	return PackedVector2Array([pos + Vector2(-h.x, -h.y).rotated(a), pos + Vector2(h.x, -h.y).rotated(a),
		pos + Vector2(h.x, h.y).rotated(a), pos + Vector2(-h.x, h.y).rotated(a)])


func radius() -> float:
	return maxf(width(), depth()) * 0.5


func label() -> String:
	return stats["label"]
