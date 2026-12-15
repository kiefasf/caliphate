## The shield shell (Game Design 7.4; your specification of 13 Dec 2026, Part 4, built 15 Dec 2026): men of a foot group
## turned to face out (or toward one enemy group), shields up, while the rest of the group stands as it was. Drawn in
## one stroke along its rows and files, turning anywhere (your words, 15 Dec 2026: "you can select any soldier in the
## group, even the ones in the middle of the group"; "you can turn corners even within the middle of the group or
## anywhere in the group, Not just the outside corners"); it stays in the group's ties and marches with it.
##
## A shell is a list of legs, each one stretch of one row or one file of the group's grid (3.4f: man i stands in file
## i % files, rank i / files, rank 0 the front): {"line": "row" | "file", "at": int, "a": int, "b": int}: row `at`
## (from the front), files a..b; or file `at` (from the left), ranks a..b; both ends included. Held by the places, not
## by the men: a man who steps up into a place of the shell (the fallen replaced, 3.4f) is in the shell.

const Rules = preload("res://scripts/rules/rules.gd")

const MIN_MEN := 100   # your words: "< 100 man groups cannot split into core + shell"
const CONE := PI / 4.0   # a shell man shields against what comes within 45° of the way he faces (estimate)


## [files, rows, men] of u as it stands.
static func grid(u) -> Vector3i:
	var n: int = u.count()
	var f: int = Rules.files_of(n, u.shape())
	return Vector3i(f, ceili(float(n) / maxi(f, 1)), n)


## Can u draw a shell now? "" if it can, else why not.
static func why_not(u) -> String:
	if u.type != "infantry" and u.type != "spearmen":
		return "only foot with shields make a shell"
	if u.men < MIN_MEN:
		return "fewer than %d men: too few for a shell and a core" % MIN_MEN
	if u.state == "routing":
		return "they are running"
	if u.col:
		return "they are in a column"
	var g := grid(u)
	if g.x < 3 or g.y < 3:
		return "too thin: it needs at least three ranks and three files"
	return ""


## The way a leg's men face, turned out, against the group's own facing (0: its front; the right is +90°): a row in the
## front half faces the front, one in the back half the back; a file in the left half faces left, one in the right
## half right (the middle one: front, or left, the shield arm). The outer rows and files face straight out.
static func normal(l: Dictionary, g: Vector3i) -> float:
	var at: int = int(l["at"])
	if String(l["line"]) == "row":
		return PI if at * 2 > g.y - 1 else 0.0
	return PI / 2.0 if at * 2 > g.x - 1 else -PI / 2.0


## Is the man at (file f, rank r) in leg l?
static func in_leg(l: Dictionary, f: int, r: int) -> bool:
	var a: int = mini(int(l["a"]), int(l["b"]))
	var b: int = maxi(int(l["a"]), int(l["b"]))
	if String(l["line"]) == "row":
		return r == int(l["at"]) and f >= a and f <= b
	return f == int(l["at"]) and r >= a and r <= b


## Each man of u in the shell: index -> the way he faces, against the group's facing. Out from his line (a man on two
## legs, where they turn, out between them); or, with an enemy group to face (target, not null), toward its centre from
## where his place is, each man his own way (your words: "continuously rotate its soldiers' facing angles to track
## that enemy group's center").
static func men(u, legs: Array, target = null) -> Dictionary:
	var out := {}
	if legs.is_empty():
		return out
	var g := grid(u)
	var k: Dictionary = Rules.KINDS[u.type]
	var fr := float(k["frontage"])
	var rd := float(k["rank_depth"])
	var s: Vector2 = Rules.size_of(u.type, g.z, u.shape())
	var rot: float = u.angle + PI / 2.0
	for i in g.z:
		var f: int = i % g.x
		var r: int = i / g.x
		var sum := Vector2.ZERO
		var hit := false
		for l in legs:
			if in_leg(l, f, r):
				hit = true
				sum += Vector2.from_angle(normal(l, g))
		if not hit:
			continue
		if target != null:
			var at: Vector2 = u.pos + Vector2(-s.x * 0.5 + (f + 0.5) * fr, -s.y * 0.5 + (r + 0.5) * rd).rotated(rot)
			out[i] = wrapf((target.pos - at).angle() - u.angle, -PI, PI)
		else:
			out[i] = sum.angle() if sum.length() > 0.001 else normal(legs[0], g)
	return out


## How many of u's men the shell holds (x), how many of those are turned away from its front (y: out of its Effective
## Rows, Part 1), and how many of its files have a man turned (z: out of its frontal files).
static func counts(u, target = null) -> Vector3i:
	if u.shell.is_empty():
		return Vector3i.ZERO
	var m := men(u, u.shell, target)
	var turned := 0
	var g := grid(u)
	var files := {}
	for i in m:
		if absf(float(m[i])) > CONE + 0.001:   # (a man where two legs meet faces out at 45°: still toward the front)
			turned += 1
			files[int(i) % g.x] = true
	return Vector3i(m.size(), turned, mini(files.size(), g.x - 1))


## Some man left out of the shell (your words: "at least 1 unshielded interior core row/column must remain").
static func core_left(u, legs: Array) -> bool:
	return men(u, legs).size() < u.count()


## The legs as plain arrays for an order: [0 row / 1 file, at, a, b].
static func pack(legs: Array) -> Array:
	var out: Array = []
	for l in legs:
		out.append([0 if String(l["line"]) == "row" else 1, int(l["at"]), int(l["a"]), int(l["b"])])
	return out


static func unpack(a: Array) -> Array:
	var out: Array = []
	for x in a:
		if x is Array and x.size() == 4 and int(x[0]) in [0, 1]:
			out.append({"line": "row" if int(x[0]) == 0 else "file", "at": int(x[1]), "a": int(x[2]), "b": int(x[3])})
	return out


## The block [file from, file to, rank from, rank to) of the picture a leg covers, to draw it.
static func block(l: Dictionary) -> Array:
	var a: int = mini(int(l["a"]), int(l["b"]))
	var b: int = maxi(int(l["a"]), int(l["b"])) + 1
	var at: int = int(l["at"])
	if String(l["line"]) == "row":
		return [a, b, at, at + 1]
	return [at, at + 1, a, b]


## A leg along `line` through cell c, one man long.
static func leg_at(line: String, c: Vector2i) -> Dictionary:
	if line == "row":
		return {"line": "row", "at": c.y, "a": c.x, "b": c.x}
	return {"line": "file", "at": c.x, "a": c.y, "b": c.y}


## The far end of a leg dragged to cell c, kept inside the grid.
static func end_at(l: Dictionary, c: Vector2i, g: Vector3i) -> int:
	if String(l["line"]) == "row":
		return clampi(c.x, 0, g.x - 1)
	return clampi(c.y, 0, g.y - 1)


## The cell where a leg ends (its b end).
static func end_cell(l: Dictionary) -> Vector2i:
	if String(l["line"]) == "row":
		return Vector2i(int(l["b"]), int(l["at"]))
	return Vector2i(int(l["at"]), int(l["b"]))
