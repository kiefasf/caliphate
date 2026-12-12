## Splitting foot (infantry and archers) into parts chosen by hand (Game Design 6.6b).
##
## Your words (13 Dec 2026): "under the split tab ... there must be something saying? "into how many
## groups?" and then you type 2 for example. Then basically changes how your cursor works for that
## specific thing. You can drag on the group you had right clicked on. Doing it for any other group
## won't work, and it automtically snaps into place row by row or column by column, based on
## clicking and dragging the user is doing." ... "When you click finalize selection after selecting
## the last group, the groups actually separate while still being in their same positions."
## And: "that must only happen when a specific number is typed in the box. Otherwise, you can select
## as many as you like. The default is that no number is entered." ... "each separate group now has
## its own grid system and are not connected to the other groups anymore. They will just stay in
## that position until the user decides what to do."
##
## The group is a grid of files and ranks (3.4f): man i stands in file i % files, rank i / files,
## rank 0 the front, the last rank perhaps not full, filled from the left. A part is a block of
## that grid, [file from, file to, rank from, rank to) (ends not included). Each part taken is
## whole rows or whole columns of the block it is taken from, so every part, and every piece left
## over, is itself a grid: its men keep their places, and the part's own files and ranks are
## exactly theirs.

const Rules = preload("res://scripts/rules/rules.gd")

const MIN_MEN := 50   # each part at least this many men (as the riders' split, 6.6)


## [files, ranks, men] of the group as it stands.
static func grid(u) -> Vector3i:
	var n: int = u.count()
	var f: int = Rules.files_of(n, u.shape())
	return Vector3i(f, ceili(float(n) / maxi(f, 1)), n)


## Men in block b of a grid `files` wide with n men.
static func men_in(b: Array, files: int, n: int) -> int:
	var full: int = n / files          # ranks with every file filled
	var k: int = n - full * files      # men in the last rank, if it is not full (files 0..k-1)
	var w: int = maxi(b[1] - b[0], 0)
	var rows: int = maxi(mini(b[3], full) - b[2], 0)
	var m: int = w * rows
	if k > 0 and b[2] <= full and b[3] > full:
		m += clampi(mini(b[1], k) - b[0], 0, w)
	return m


## Each man of the group in block b, in the part's own order (rank by rank, left to right).
static func men_of_block(b: Array, files: int, n: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for r in range(b[2], b[3]):
		for f in range(b[0], b[1]):
			var i: int = r * files + f
			if i < n:
				out.append(i)
	return out


## The band of block q the drag picks out, from row/column a (where it began) to b, whole across q
## the other way, and always from an outer edge of q: the edge nearer where the drag began (your
## checklist, 13 Dec 2026: "Always start selections from an outer edge of the remaining unchosen men
## (front, back, left, or right) so a middle slice never splits the remaining block into two
## disconnected islands"). columns: files; else ranks.
static func band(q: Array, columns: bool, a: int, b: int) -> Array:
	var lo: int = q[0] if columns else q[2]
	var hi: int = (q[1] if columns else q[3]) - 1
	a = clampi(a, lo, hi)
	b = clampi(b, lo, hi)
	var r := [lo, maxi(a, b) + 1] if a - lo <= hi - a else [mini(a, b), hi + 1]
	if columns:
		return [r[0], r[1], q[2], q[3]]
	return [q[0], q[1], r[0], r[1]]


## What is left of block q once band c is taken: up to two blocks, each with men in it.
static func cut(q: Array, c: Array, files: int, n: int) -> Array:
	var out: Array = []
	var bits: Array
	if c[0] == q[0] and c[1] == q[1]:
		bits = [[q[0], q[1], q[2], c[2]], [q[0], q[1], c[3], q[3]]]   # rows taken: before and behind
	else:
		bits = [[q[0], c[0], q[2], q[3]], [c[1], q[1], q[2], q[3]]]   # columns taken: left and right
	for b in bits:
		if b[1] > b[0] and b[3] > b[2] and men_in(b, files, n) > 0:
			out.append(trim(b, files, n))
	return out


## Block b without ranks that have nobody in it (the last rank, past its last man).
static func trim(b: Array, files: int, n: int) -> Array:
	var t: Array = b.duplicate()
	while t[3] > t[2] and men_in([t[0], t[1], t[3] - 1, t[3]], files, n) == 0:
		t[3] -= 1
	return t


## Block b of a grid fw x rh, in a grid f x r (the group has lost men since: the same share of it).
static func remap(b: Array, fw: int, rh: int, f: int, r: int) -> Array:
	if fw == f and rh == r:
		return b.duplicate()
	var sx := float(f) / maxi(fw, 1)
	var sy := float(r) / maxi(rh, 1)
	return [roundi(b[0] * sx), roundi(b[1] * sx), roundi(b[2] * sy), roundi(b[3] * sy)]


## The group as it stood when the split was opened: the still picture you drag on (your words,
## 13 Dec 2026: "render a frozen visual snapshot of the group's grid for the player to drag on
## cleanly, while the real simulation keeps running live underneath" ... "the drag records
## row/column indices ... rather than world coordinates").
static func snap(u) -> Dictionary:
	return {"pos": u.pos, "angle": u.angle, "type": u.type, "shape": u.shape(), "g": grid(u)}


## Where block b of the picture lies on the ground: its four corners (front left, front right,
## back right, back left), the group's frame turned onto the field.
static func corners(u: Dictionary, b: Array) -> PackedVector2Array:
	var g: Vector3i = u["g"]
	var k: Dictionary = Rules.KINDS[u["type"]]
	var fr := float(k["frontage"])
	var rd := float(k["rank_depth"])
	var s: Vector2 = Rules.size_of(u["type"], g.z, u["shape"])
	var x0: float = -s.x * 0.5 + b[0] * fr
	var x1: float = -s.x * 0.5 + b[1] * fr
	var y0: float = -s.y * 0.5 + b[2] * rd
	var y1: float = -s.y * 0.5 + b[3] * rd
	var rot: float = u["angle"] + PI / 2.0
	var out := PackedVector2Array()
	for p in [Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]:
		out.append(u["pos"] + p.rotated(rot))
	return out


## The cell (file, rank) of the picture under the point p, unclamped.
static func cell_at(u: Dictionary, p: Vector2) -> Vector2i:
	var g: Vector3i = u["g"]
	var k: Dictionary = Rules.KINDS[u["type"]]
	var s: Vector2 = Rules.size_of(u["type"], g.z, u["shape"])
	var l: Vector2 = (p - u["pos"]).rotated(-(u["angle"] + PI / 2.0)) + s * 0.5
	return Vector2i(floori(l.x / float(k["frontage"])), floori(l.y / float(k["rank_depth"])))


## Can this group be split by hand now? "" if it can, else why not.
static func why_not(u) -> String:
	if u.is_cav():
		return "riders split by numbers"
	if u.count() < MIN_MEN * 2:
		return "too few men to split"
	# (your words, 13 Dec 2026: "Splitting could be done when the infantry is marching or when standing
	# still. Not when falling back or fleeing.")
	if u.state == "routing":
		return "fleeing" if u.fleeing else "falling back"
	if u.withdrawing:
		return "pulling back out of the fight"
	if u.loose:
		return "out of their ranks"
	if u.bend > 0.0 or u.feign:
		return "standing in a U"
	if u.both:
		return "facing both ways"
	if u.reform_from > 0 and u.reform_t < 1.0:
		return "re-forming"
	return ""


## The choice as it stands (the order being made, or the one arriving): is taking band c from
## the blocks left valid? "" if so, else why not. `want`: groups asked for (0: as many as you like).
static func check(c: Array, left: Array, q: int, taken: int, want: int, files: int, n: int) -> String:
	var m := men_in(c, files, n)
	if m < MIN_MEN:
		return "%d men: each part needs at least %d" % [m, MIN_MEN]
	var rest := cut(left[q], c, files, n)
	for b in rest:
		var bm := men_in(b, files, n)
		if bm < MIN_MEN:
			return "it would leave %d men on their own" % bm
	var groups: int = taken + 1 + left.size() - 1 + rest.size()
	if want > 0 and groups > want:
		return "that makes %d groups, not %d" % [groups, want]
	if want > 0 and rest.is_empty() and left.size() == 1 and taken + 1 < want:
		return "no men left for the other %d" % (want - taken - 1)
	return ""
