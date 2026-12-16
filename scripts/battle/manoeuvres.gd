extends RefCounted
## The Manoeuvres framework (version 0.6, step 1; your specification of 16 Dec 2026, 6a). Each manoeuvre is a slot: the
## kinds of group it belongs to and the shapes it needs the group formed in. A slot whose shape the group is not formed
## in (or still walking into) is greyed, with one line saying what it needs. Scripted manoeuvres to come drive the
## orders there are and end through battle.end_manoeuvre; none of the eight future examples is built.

const SHAPE_NAMES := {"line": "a Line"}

## key -> [the kinds of group, the shapes it needs]. The three built before 0.6 need a formed Line.
const SLOTS := {
	"backstep": [["infantry", "spearmen"], ["line"]],
	"wings": [["infantry", "spearmen"], ["line"]],
	"feign": [["mobile"], ["line"]],
}


## The shape u stands formed in, or "" while its men are still walking into a new arrangement (your words: "While a
## group is still actively walking into a newly ordered Arrangement (not yet settled on its places), keep the
## Manoeuvres tab entries greyed out until the soldiers finish forming up").
static func shape_of(u) -> String:
	if u.reform_t < 1.0 or u.regroup or not u.shift_from.is_empty() or u.col or u.loose:
		return ""
	return u.formation


## Why the slot is greyed for u ("" when it can be ordered).
static func why_locked(u, key: String) -> String:
	if not SLOTS.has(key):
		return ""
	var needs: Array = SLOTS[key][1]
	var now := shape_of(u)
	if now in needs:
		return ""
	var names: Array = needs.map(func(s): return SHAPE_NAMES.get(s, s))
	if now == "" and u.formation in needs:
		return "Needs them formed up in %s: they are still forming up" % " or ".join(names)
	return "Needs them formed up in %s" % " or ".join(names)
