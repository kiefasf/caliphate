extends RefCounted
## The shapes a group of foot can stand in (version 0.6, step 2; Game Design 6a, "How the foot shapes stand"). Places in the
## group's own frame: x across its front (+ right), y back (+ behind), the face against the group's front (+ turned right).
##
## The Line and the Column are the Line's rows, as they always were. The rest are listed: built for the men the group had
## when ordered (the U, L-Bend and Echelon from its Line of so many ranks, bent), the front rank first, each rank behind
## after it; as men fall the place at the end of each fallen man's file empties (listed_from); each place knows the place behind him in his file, the place beside
## him in his rank, his rank, and whether anyone stands ahead of him (the crowd's fill, 4.2).

const Rules = preload("res://scripts/rules/rules.gd")

const NAMES := {"line": "Line", "column": "Column", "wedge": "Wedge", "bowl": "U-Shape", "square": "Hollow Square",
	"circle": "Circle", "lbend": "Refused Flank", "echelon": "Echelon", "free": "the shape they stood in"}
const LISTED := ["wedge", "square", "circle", "bowl", "lbend", "echelon", "free"]
const WEDGE_TIP := 3      # men in a wedge's front rank
const SQUARE_RANKS := 4   # a hollow square's depth
const ECHELON_BLOCKS := 4

static var _cache := {}


static func listed(formation: String) -> bool:
	return formation in LISTED


## A Column's files for so many men: a block twice as deep as it is wide.
static func column_files(kind: String, men: int) -> int:
	var k: Dictionary = Rules.KINDS[kind]
	return clampi(roundi(sqrt(float(men) * float(k["rank_depth"]) / (2.0 * float(k["frontage"])))), 1, maxi(men, 1))


## The files bent back in a Refused Flank: its left third.
static func wing_files(files: int) -> int:
	return files / 3


static func echelon_blocks(files: int) -> int:
	return mini(ECHELON_BLOCKS, maxi(files / 4, 1))


## How far a U's ends stand ahead of its middle: a third of its half-width.
static func bowl_bend(width: float) -> float:
	return width / 6.0


## A shape in rows, a man of the Line (lx, ly, face; s the Line's size, files its files) as he stands in it.
static func rowed_place(formation: String, kind: String, lx: float, ly: float, face: float, i: int, files: int, s: Vector2) -> Vector3:
	var k: Dictionary = Rules.KINDS[kind]
	var fr := float(k["frontage"])
	var rd := float(k["rank_depth"])
	match formation:
		"bowl":
			var bend := bowl_bend(s.x)
			return Vector3(lx, ly - Rules.arm_ahead(lx, s.x * 0.5, bend, Vector2.ZERO) + bend * 0.5, face)
		"lbend":
			var w := wing_files(files)
			var f := i % files
			if f < w:
				# bent back square behind the line's left end, facing out to the left; its ranks run in from its face
				var r: int = i / files
				var j := w - 1 - f
				var x_c := -s.x * 0.5 + w * fr
				return Vector3(x_c + (r + 0.5) * rd, s.y * 0.5 + (j + 0.5) * fr - w * fr * 0.5, -PI * 0.5)
			return Vector3(lx, ly - w * fr * 0.5, face)
		"echelon":
			var nb := echelon_blocks(files)
			var b := (i % files) * nb / files
			return Vector3(lx, ly + (nb - 1 - b) * s.y * 0.5 - (nb - 1) * s.y * 0.25, face)
	return Vector3(lx, ly, face)


## A listed shape as it stands now: the places of it still kept (`left`, numbers in the shape as built for `built` men, in
## order; the places emptied as men fell are gone, 4.2), centred on the box they stand in. {"pos", "face", "bh", "bs",
## "rk", "fm", "size"}, each list one to a man, the links as numbers in `left`.
static func listed_from(formation: String, kind: String, built: int, left: PackedInt32Array, ranks := 8) -> Dictionary:
	return cut(_full(formation, kind, built, ranks), left, kind)


## A shape's places (`full`, as _build gives them) less those emptied: the places in `left`, each list one to a man, the
## links as numbers in `left`; centred on the box they stand in unless `centre` is false (a group frozen where its men
## stood: its places stay under them).
static func cut(full: Dictionary, left: PackedInt32Array, kind: String, centre := true) -> Dictionary:
	var n := left.size()
	var at := {}
	for i in n:
		at[left[i]] = i
	var pos := PackedVector2Array()
	var face := PackedFloat32Array()
	var bh := PackedInt32Array()
	var bs := PackedInt32Array()
	var rk := PackedInt32Array()
	var fm := PackedByteArray()
	pos.resize(n)
	face.resize(n)
	bh.resize(n)
	bs.resize(n)
	rk.resize(n)
	fm.resize(n)
	var lo := Vector2(INF, INF)
	var hi := -lo
	for i in n:
		var b: int = left[i]
		pos[i] = full["pos"][b]
		lo = Vector2(minf(lo.x, pos[i].x), minf(lo.y, pos[i].y))
		hi = Vector2(maxf(hi.x, pos[i].x), maxf(hi.y, pos[i].y))
		face[i] = full["face"][b]
		rk[i] = full["rk"][b]
		fm[i] = full["fm"][b]
		bh[i] = at.get(full["bh"][b], -1)
		# beside him: the next kept place along his rank
		var s: int = full["bs"][b]
		var k := 0
		while s >= 0 and s != b and not at.has(s) and k < 4096:
			s = full["bs"][s]
			k += 1
		bs[i] = at.get(s, -1) if s != b else -1
	if n == 0:
		lo = Vector2.ZERO
		hi = Vector2.ZERO
	var mid := (lo + hi) * 0.5 if centre else Vector2.ZERO
	for i in n:
		pos[i] -= mid
	var kd: Dictionary = Rules.KINDS[kind]
	return {"pos": pos, "face": face, "bh": bh, "bs": bs, "rk": rk, "fm": fm,
		"size": hi - lo + Vector2(float(kd["frontage"]), float(kd["rank_depth"]))}


static func _full(formation: String, kind: String, built: int, ranks := 8) -> Dictionary:
	var key := "%s|%s|%d|%d" % [formation, kind, built, ranks]
	if not _cache.has(key):
		if _cache.size() > 32:
			_cache.clear()
		_cache[key] = _build(formation, kind, built, ranks)
	return _cache[key]



static func _build(formation: String, kind: String, men: int, ranks := 8) -> Dictionary:
	var k: Dictionary = Rules.KINDS[kind]
	var fr := float(k["frontage"])
	var rd := float(k["rank_depth"])
	var pos := PackedVector2Array()
	var face := PackedFloat32Array()
	var bh := PackedInt32Array()
	var bs := PackedInt32Array()
	var rk := PackedInt32Array()
	var fm := PackedByteArray()
	match formation:
		"bowl", "lbend", "echelon":
			# the Line of so many ranks, bent (rowed_place): the man behind him is the next in his file, the man beside
			# him the next in his rank, the front rank its front men
			var files := ceili(float(men) / maxi(ranks, 1))
			var s := Vector2(files * fr, ceili(float(men) / files) * rd)
			for i in men:
				var f := i % files
				var r: int = i / files
				var q := rowed_place(formation, kind, -s.x * 0.5 + (f + 0.5) * fr, -s.y * 0.5 + (r + 0.5) * rd, 0.0, i, files, s)
				pos.append(Vector2(q.x, q.y))
				face.append(q.z)
				bh.append(i + files)
				bs.append(i - 1 if f > 0 else -1)
				rk.append(r)
				fm.append(1 if r == 0 else 0)
		"wedge":
			# a solid triangle, point forward: WEDGE_TIP men in front, each rank one wider on each side; the man behind
			# a man stands straight behind him, one rank back
			var row := 0
			while pos.size() < men:
				var w := WEDGE_TIP + 2 * row
				var first := pos.size()
				for j in w:
					pos.append(Vector2((j - (w - 1) * 0.5) * fr, row * rd))
					face.append(0.0)
					bh.append(first + w + j + 1)   # (the next rank is two wider: the same x is one further in)
					bs.append(first + j - 1 if j > 0 else -1)
					rk.append(row)
					fm.append(1 if row == 0 or j == 0 or j == w - 1 else 0)
				row += 1
		"square":
			# four equal sides SQUARE_RANKS deep, each facing out, the corners closed: each rank a square ring inside the
			# one before, each side starting at its own corner (its corner man faces out on the slant)
			var rings := SQUARE_RANKS
			var c0 := 1
			while true:
				var tot := 0
				for r in rings:
					tot += 4 * maxi(floori((c0 * fr - 2.0 * r * rd) / fr), 0)
				if tot >= men:
					break
				c0 += 1
			var starts: Array = []
			for r in rings:
				var h := c0 * fr * 0.5 - r * rd
				var c := maxi(floori(2.0 * h / fr), 0)
				starts.append(pos.size())
				if c == 0:
					continue
				var step := 2.0 * h / c
				var corners := [Vector2(-h, -h), Vector2(h, -h), Vector2(h, h), Vector2(-h, h)]
				var along := [Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0), Vector2(0, -1)]
				for sd in 4:
					for j in c:
						pos.append(corners[sd] + along[sd] * (j * step))
						face.append(sd * PI * 0.5 - (PI * 0.25 if j == 0 else 0.0))
						rk.append(r)
						fm.append(1 if r == 0 else 0)
				var first: int = starts[r]
				var cnt := pos.size() - first
				for j in cnt:
					bs.append(first + (j - 1 if j > 0 else cnt - 1))
			starts.append(pos.size())
			_behind_by_nearest(pos, face, rk, starts, bh)
		"circle":
			# a solid ring, every man facing out, the outer ring first; each ring a rank inside the one before
			var r0 := fr
			while _circle_count(r0, fr, rd) < men:
				r0 += 0.25
			var starts: Array = []
			var r := 0
			while true:
				var rad := r0 - r * rd
				if rad < -0.01:
					break
				starts.append(pos.size())
				var c := 1 if rad < fr * 0.5 else floori(TAU * rad / fr)
				for j in c:
					var t := TAU * j / c
					pos.append(Vector2(sin(t), -cos(t)) * (rad if c > 1 else 0.0))
					face.append(t)
					rk.append(r)
					fm.append(1 if r == 0 else 0)
				var first: int = starts[r]
				for j in c:
					bs.append(first + (j - 1 if j > 0 else c - 1))
				r += 1
			starts.append(pos.size())
			_behind_by_nearest(pos, face, rk, starts, bh)
	return {"pos": pos, "face": face, "bh": bh, "bs": bs, "rk": rk, "fm": fm}


static func _circle_count(r0: float, fr: float, rd: float) -> int:
	var tot := 0
	var rad := r0
	while rad >= -0.01:
		tot += 1 if rad < fr * 0.5 else floori(TAU * rad / fr)
		rad -= rd
	return tot


## The man behind each man of a ring: the nearest place of the next ring in from him, more behind him than beside him.
static func _behind_by_nearest(pos: PackedVector2Array, face: PackedFloat32Array, rk: PackedInt32Array, starts: Array, bh: PackedInt32Array) -> void:
	bh.resize(pos.size())
	for i in pos.size():
		bh[i] = -1
		var r: int = rk[i]
		if r + 1 >= starts.size() - 1:
			continue
		var back := -Vector2(sin(face[i]), -cos(face[i]))
		var best := INF
		for j in range(starts[r + 1], starts[r + 2]):
			var d: Vector2 = pos[j] - pos[i]
			var ab := d.dot(back)
			if ab <= 0.05 or absf(d.cross(back)) > ab * 1.2:
				continue
			if d.length_squared() < best:
				best = d.length_squared()
				bh[i] = j


## A group stopped where its men stand on their way into a new shape (0.6 step 3, your words: "immediately freeze the
## pattern transition where everyone currently stands, redraw right/rear ties on their current positions"): a place under
## each man (`pos`, in the group's frame; `face`, how each faces), and the links the fill needs drawn from them as they
## are: the man behind him, the nearest more behind him than beside him within 3 m; the man on his right, the nearest
## more beside than ahead within 2 m; a front man, nobody ahead of him; his rank, how many men are ahead of him in his file.
static func free_full(pos: PackedVector2Array, face: PackedFloat32Array) -> Dictionary:
	var n := pos.size()
	var cell := {}
	for i in n:
		var c := Vector2i(floori(pos[i].x / 3.0), floori(pos[i].y / 3.0))
		if not cell.has(c):
			cell[c] = []
		cell[c].append(i)
	var bh := PackedInt32Array()
	var bs := PackedInt32Array()
	var rk := PackedInt32Array()
	var fm := PackedByteArray()
	bh.resize(n)
	bs.resize(n)
	rk.resize(n)
	fm.resize(n)
	for i in n:
		var f := Vector2(sin(face[i]), -cos(face[i]))
		var rt := Vector2(-f.y, f.x)
		var best_b := INF
		var best_s := INF
		var ahead := false
		bh[i] = -1
		bs[i] = -1
		var c := Vector2i(floori(pos[i].x / 3.0), floori(pos[i].y / 3.0))
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				for j in cell.get(c + Vector2i(dx, dy), []):
					if j == i:
						continue
					var d: Vector2 = pos[j] - pos[i]
					var al := d.dot(f)
					var ac := d.dot(rt)
					if al > 0.5 and al < 3.0 and absf(ac) < al:
						ahead = true
					if -al > 0.5 and -al < 3.0 and absf(ac) < -al and d.length_squared() < best_b:
						best_b = d.length_squared()
						bh[i] = j
					if ac > 0.5 and ac < 2.0 and absf(al) < ac and d.length_squared() < best_s:
						best_s = d.length_squared()
						bs[i] = j
		fm[i] = 0 if ahead else 1
	# his rank: down each file from its front man
	rk.fill(-1)
	for i in n:
		if fm[i] == 1:
			var h := i
			var r := 0
			while h >= 0 and rk[h] < 0 and r < n:
				rk[h] = r
				h = bh[h]
				r += 1
	for i in n:
		rk[i] = maxi(rk[i], 0)
	return {"pos": pos.duplicate(), "face": face.duplicate(), "bh": bh, "bs": bs, "rk": rk, "fm": fm}


## Which man walks to each place (0.6 step 3: "marches soldiers into their new place[i] positions using your existing
## non-crossing spatial pairing"): men and places are halved again and again across the way they spread most, the same
## number of each on each side, so the men on one side of each cut walk to the places on that side and nobody's way
## crosses the cut. `men` and `places` in one frame; for each place, the number of its man.
static func pair(men: PackedVector2Array, places: PackedVector2Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(places.size())
	out.fill(0)
	var n := mini(men.size(), places.size())
	if n == 0:
		return out
	var stack: Array = [[range(n), range(places.size()).slice(0, n)]]
	if places.size() > n:
		stack = [[range(n), range(places.size())]]
	while not stack.is_empty():
		var job: Array = stack.pop_back()
		var mi: Array = job[0]
		var pi: Array = job[1]
		if pi.is_empty():
			continue
		if pi.size() == 1 or mi.size() <= 1:
			for k in pi.size():
				out[pi[k]] = mi[mini(k, mi.size() - 1)] if not mi.is_empty() else 0
			continue
		var lo := Vector2(INF, INF)
		var hi := -lo
		for m in mi:
			lo = lo.min(men[m])
			hi = hi.max(men[m])
		for p in pi:
			lo = lo.min(places[p])
			hi = hi.max(places[p])
		var ax := 0 if hi.x - lo.x >= hi.y - lo.y else 1
		var km: Array = []
		for m in mi:
			km.append([men[m][ax], men[m][1 - ax], m])
		km.sort()
		var kp: Array = []
		for p in pi:
			kp.append([places[p][ax], places[p][1 - ax], p])
		kp.sort()
		var hm := mi.size() / 2
		var hp := hm if pi.size() == mi.size() else pi.size() / 2
		var m0: Array = []
		var m1: Array = []
		var p0: Array = []
		var p1: Array = []
		for k in km.size():
			(m0 if k < hm else m1).append(km[k][2])
		for k in kp.size():
			(p0 if k < hp else p1).append(kp[k][2])
		stack.append([m0, p0])
		stack.append([m1, p1])
	_untangle(men, places, out)
	return out


## Two men near each other (where they stand, or where they are going) whose ways would be shorter swapped trade places
## before they set off (the spec's "Dynamic Place Swap": "if ... Man A closer to Man B's assigned place than Man B is
## (reducing combined walk distance), swap their assigned places"); two ways that cross are always shorter swapped, so
## by the squares of the ways, as the places slide together: two places that would meet on the way are always nearer
## swapped. Each against those near his new place and the men standing near him; again till none is left, at most 40 times.
static func _untangle(men: PackedVector2Array, places: PackedVector2Array, out: PackedInt32Array) -> void:
	var n := out.size()
	var by_place := {}
	var by_man := {}
	for i in n:
		var c := Vector2i(floori(places[i].x / 3.0), floori(places[i].y / 3.0))
		if not by_place.has(c):
			by_place[c] = []
		by_place[c].append(i)
	for m in men.size():
		var c := Vector2i(floori(men[m].x / 3.0), floori(men[m].y / 3.0))
		if not by_man.has(c):
			by_man[c] = []
		by_man[c].append(m)
	var where := PackedInt32Array()   # (the place each man goes to)
	where.resize(men.size())
	for rep in 40:
		var swaps := 0
		for i in n:
			where[out[i]] = i
		for i in n:
			var cands: Array = []
			var cp := Vector2i(floori(places[i].x / 3.0), floori(places[i].y / 3.0))
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					cands.append_array(by_place.get(cp + Vector2i(dx, dy), []))
			var cm := Vector2i(floori(men[out[i]].x / 3.0), floori(men[out[i]].y / 3.0))
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					for m in by_man.get(cm + Vector2i(dx, dy), []):
						cands.append(where[m])   # (the places of the men standing near him)
			for j in cands:
				if j == i:
					continue
				var mi: Vector2 = men[out[i]]
				var mj: Vector2 = men[out[j]]
				if mi.distance_squared_to(places[j]) + mj.distance_squared_to(places[i]) < mi.distance_squared_to(places[i]) + mj.distance_squared_to(places[j]) - 0.01:
					var t := out[i]
					out[i] = out[j]
					out[j] = t
					where[out[i]] = i
					where[out[j]] = j
					swaps += 1
		if swaps == 0:
			break
