## Shield selections (Game Design 7.4; your specification of 13 Dec 2026, Part 4, built 15 Dec 2026; named so on 16 Dec
## 2026, your words: "Shield shells don't make sense when you can make any pattern in group. Change name."): men of a
## foot group turned to face out (or toward one enemy group), shields up, while the rest of the group stands as it was.
## Drawn in one stroke along its rows and files, turning anywhere ("you can select any soldier in the group, even the
## ones in the middle of the group"); it stays in the group's ties and marches with it. A group keeps a list of them,
## each ON or OFF, in its own colour.
##
## A selection is a list of legs, each one stretch of one row or one file of the group's grid (3.4f: man i stands in
## file i % files, rank i / files, rank 0 the front): {"line": "row" | "file", "at": int, "a": int, "b": int}: row `at`
## (from the front), files a..b; or file `at` (from the left), ranks a..b; both ends included. Held by the places, not
## by the men: a man who steps up into a place of it (the fallen replaced, 3.4f) is in it. Kept on the group with each
## number counted from the nearer edge (your words: "Store each saved slice using relative outer-edge offsets (e.g.,
## `Left: 2 cols`, `Rear: 3 rows`)"): 0, 1, 2 from the front / left; -1, -2, -3 from the back / right.

const Rules = preload("res://scripts/rules/rules.gd")

const MIN_MEN := 100   # your words: "< 100 man groups cannot split into core + shell"
const CONE := PI / 4.0   # a shell man shields against what comes within 45° of the way he faces (estimate)
const MAX := 12   # selections a group keeps at once: one for each colour
## Their colours, far apart (your words: "Cyan, Gold, Magenta, Lime, Orange, Violet"), and six more; each new one takes
## the lowest free (your words: "If a slice is deleted (`×`), free that color back into the pool").
const COLOURS: Array[Color] = [Color("22d3ee"), Color("f2c14e"), Color("e040fb"), Color("a3e635"), Color("fb923c"),
	Color("8b5cf6"), Color("f8fafc"), Color("2dd4bf"), Color("f472b6"), Color("60a5fa"), Color("fde047"), Color("94a3b8")]


## [files, rows, men] of u as it stands.
static func grid(u) -> Vector3i:
	var n: int = u.count()
	var f: int = Rules.files_of(n, u.shape())
	return Vector3i(f, ceili(float(n) / maxi(f, 1)), n)


## Can u have shield selections up now? "" if it can, else why not.
static func why_not(u) -> String:
	if u.type != "infantry" and u.type != "spearmen":
		return "only foot with shields can"
	if u.men < MIN_MEN:
		return "too few men remaining"   # (your words, for fewer than 100: "Too few men remaining")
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
## legs, where they turn, out between them); or, with a point to face (at: an enemy group's centre, or where it last
## stood), toward it from
## where his place is, each man his own way (your words: "continuously rotate its soldiers' facing angles to track
## that enemy group's center").
static func men(u, legs: Array, aim := Vector2.INF) -> Dictionary:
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
		if aim != Vector2.INF:
			var at: Vector2 = u.pos + Vector2(-s.x * 0.5 + (f + 0.5) * fr, -s.y * 0.5 + (r + 0.5) * rd).rotated(rot)
			out[i] = wrapf((aim - at).angle() - u.angle, -PI, PI)
		else:
			out[i] = sum.angle() if sum.length() > 0.001 else normal(legs[0], g)
	return out


## How many of u's men the selections hold (x; m: Shield men of all its ON selections), how many of those are
## turned away from its front (y: out of its Effective Rows, Part 1), and how many of its files have a man turned (z: out
## of its frontal files).
static func counts(u, m: Dictionary) -> Vector3i:
	if m.is_empty():
		return Vector3i.ZERO
	var turned := 0
	var g := grid(u)
	var files := {}
	for i in m:
		if absf(float(m[i])) > CONE + 0.001:   # (a man where two legs meet faces out at 45°: still toward the front)
			turned += 1
			files[int(i) % g.x] = true
	return Vector3i(m.size(), turned, mini(files.size(), g.x - 1))


## Some man left out of the selections (your words: "at least 1 unshielded interior core row/column must remain").
static func core_left(u, legs: Array) -> bool:
	return men(u, legs).size() < u.count()


## Legs as an order carries them ([0 row / 1 file, at, a, b], each from its nearer edge), the bad ones dropped.
static func valid(a: Array) -> Array:
	var out: Array = []
	for x in a:
		if x is Array and x.size() == 4 and int(x[0]) in [0, 1]:
			out.append([int(x[0]), int(x[1]), int(x[2]), int(x[3])])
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


## Cell number i of n counted from the nearer edge (0, 1.. from the front / left; -1, -2.. from the back / right).
static func from_edge(i: int, n: int) -> int:
	return i if i * 2 <= n - 1 else i - n


## The cell an edge-counted number k stands for in a line of n, kept inside it.
static func cell(k: int, n: int) -> int:
	return clampi(k if k >= 0 else n + k, 0, maxi(n - 1, 0))


## Legs drawn on a grid g (cells) as packed for an order and kept on the group, each number from its nearer edge.
static func to_edges(legs: Array, g: Vector3i) -> Array:
	var out: Array = []
	for l in legs:
		var row: bool = String(l["line"]) == "row"
		var across: int = g.x if row else g.y   # (along the line)
		var deep: int = g.y if row else g.x     # (which line)
		out.append([0 if row else 1, from_edge(int(l["at"]), deep), from_edge(int(l["a"]), across), from_edge(int(l["b"]), across)])
	return out


## Kept legs, as cells of u's grid as it stands now.
static func legs_now(u, packed: Array) -> Array:
	var g := grid(u)
	var out: Array = []
	for x in packed:
		var row: bool = int(x[0]) == 0
		var across: int = g.x if row else g.y
		var deep: int = g.y if row else g.x
		out.append({"line": "row" if row else "file", "at": cell(int(x[1]), deep), "a": cell(int(x[2]), across), "b": cell(int(x[3]), across)})
	return out


## The lowest colour no selection of u has.
static func free_colour(u) -> int:
	var used := {}
	for s in u.sels:
		used[int(s["colour"])] = true
	for c in COLOURS.size():
		if not used.has(c):
			return c
	return -1


## u's selection with this id, or {}.
static func sel_of(u, id: int) -> Dictionary:
	for s in u.sels:
		if int(s["id"]) == id:
			return s
	return {}


## Where the middle of these legs' men stands, in the world.
static func centre(u, legs: Array) -> Vector2:
	var m := men(u, legs)
	if m.is_empty():
		return u.pos
	var g := grid(u)
	var k: Dictionary = Rules.KINDS[u.type]
	var s: Vector2 = Rules.size_of(u.type, g.z, u.shape())
	var sum := Vector2.ZERO
	for i in m:
		sum += Vector2(-s.x * 0.5 + (int(i) % g.x + 0.5) * float(k["frontage"]), -s.y * 0.5 + (int(i) / g.x + 0.5) * float(k["rank_depth"]))
	return u.pos + (sum / m.size()).rotated(u.angle + PI / 2.0)
