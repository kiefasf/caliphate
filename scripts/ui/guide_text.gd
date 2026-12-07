extends RefCounted
## What the guidebook says (Game Design 13), page by page. Every number is read from the rules
## file, so the book and the game never disagree (13: "Numbers in the guide").
##
## A page is {"head": its running head, "blocks": [...]}. The blocks:
##   ["title"]                         the title page
##   ["contents"]                      the list of chapters (each a link)
##   ["h1", numeral, title]            a chapter opens (its first paragraph gets a drop capital)
##   ["h2", text]                      a heading within a chapter
##   ["p", text]                       a paragraph ([i]...[/i] for italics, [r]...[/r] in red ink)
##   ["plate", picture, caption, h]    a picture from the game (assets/book/plates), h tall
##   ["sketch", kind, caption, h]      an ink drawing made in code (guidebook.gd _sketch)
##   ["bar", fill, caption]            the danger bar itself, drawn as in the game
##   ["table", [[left, right], ...]]   two columns joined by dotted leaders
##   ["quote", text, who]              words set apart
##   ["gap", h]

const Rules = preload("res://scripts/rules/rules.gd")
const UnitTypes = preload("res://scripts/battle/unit_types.gd")

const BOOK := "The Commander's Book"


static func _n(x: float) -> String:
	return str(roundi(x)) if absf(x - roundf(x)) < 0.01 else ("%.2f" % x).rstrip("0")


static func _pct(x: float) -> String:
	return "%d%%" % roundi(100.0 * x)


static func _thousands(n: int) -> String:
	return "%d,%03d" % [n / 1000, n % 1000] if n >= 1000 else str(n)


## The chapters, for the contents page: [numeral, title, first page].
static func chapters() -> Array:
	var out := []
	var ps := pages()
	for i in ps.size():
		for b in ps[i]["blocks"]:
			if b[0] == "h1":
				out.append([b[1], b[2], i])
	return out


static func pages() -> Array:
	var t: Dictionary = UnitTypes.TYPES
	var inf: int = int(t["infantry"]["men"])
	var arch: int = int(t["archers"]["men"])
	var foot: int = 6 * inf + arch
	var k: Dictionary = Rules.KINDS
	var ride := (Rules.GENERAL_BACK - Rules.SHOUT_DIST) / Rules.MESSENGER_SPEED
	var p := []

	# ---- 0, 1: the title page and the contents
	p.append({"head": "", "blocks": [["title"]]})
	p.append({"head": "Contents", "blocks": [["contents"]]})

	# ---- I. The two armies
	p.append({"head": "The Two Armies", "blocks": [
		["h1", "I", "The Two Armies"],
		["p", "Two equal armies meet on open ground, man for man. Neither has more men, better arms or a better hill to stand on. [i]Only your manoeuvres can decide it.[/i]"],
		["h2", "Each army"],
		["table", [
			["Infantry 1 to 6", "%s men each" % _thousands(inf)],
			["Archers 1", "%s men" % _thousands(arch)],
			["The Mobile Unit", "%s riders" % _thousands(foot / 8)],
		]],
		["p", "The infantry stand in one line, the archers behind its centre, the riders of the Mobile Unit behind them, one rider for every eight men on foot."],
		["p", "Every group has its own general, riding [r]%s m[/r] behind it with his banner. You never command the men themselves: you command their generals." % _n(Rules.GENERAL_BACK)],
	]})
	p.append({"head": "The Two Armies", "blocks": [
		["plate", "armies", "The armies drawn up, a little over a kilometre apart. Yours stand at the bottom of the field, his at the top.", 500],
		["p", "Far out, each group is drawn as one block: a box for men on foot, drums for riders. Come close and you see every man in his place."],
	]})

	# ---- II. Giving orders
	p.append({"head": "Giving Orders", "blocks": [
		["h1", "II", "Giving Orders"],
		["p", "Click a group to choose it, or drag a box round several. Hold Shift to add more. Ctrl and A chooses them all; Esc lets them go."],
		["p", "[i]Right-click[/i] one of your groups, or its general, and its orders open beside it on a sheet of parchment, in tabs: Movement, Manoeuvres, Arrangement and Engagement. Each kind of group has only the orders it can carry out."],
		["h2", "Quicker ways"],
		["table", [
			["Move the chosen groups", "right-click the ground"],
			["Form them along a line", "right-drag the line"],
			["Attack", "right-click an enemy"],
			["Hurry", "hold Ctrl"],
			["Halt", "H"],
			["Pause, and plan", "Space"],
		]],
		["p", "Paused, you can still give every order. They are carried out when the battle runs on."],
	]})
	p.append({"head": "Giving Orders", "blocks": [
		["plate", "orders", "A group's orders. At the top, its danger bar: how near the men are to giving way.", 500],
		["p", "Every order can be cancelled, or changed for another, and the men go back to how they stood."],
	]})

	# ---- III. Generals and messengers
	p.append({"head": "Generals and Messengers", "blocks": [
		["h1", "III", "Generals and Messengers"],
		["p", "An order is not obeyed the moment you give it. You tell the group's general; he tells one of his [r]%d messengers[/r]; the messenger rides to the group at %s m a second, and once within %s m he shouts it as coming from the general. Then it passes down the ranks, which takes %s seconds more." % [Rules.MESSENGERS, _n(Rules.MESSENGER_SPEED), _n(Rules.SHOUT_DIST), _n(Rules.ORDER_DELAY)]],
		["sketch", "messenger", "The general tells the messenger; the messenger rides and shouts; the ranks pass it on.", 210],
		["p", "With the general at %s m, an order takes about half a minute, saying the words and all: some %d s to ride, the rest in the telling. If all his messengers are out, the next order waits for one to come back." % [_n(Rules.GENERAL_BACK), roundi(ride)]],
	]})
	p.append({"head": "Generals and Messengers", "blocks": [
		["h2", "Bringing him nearer"],
		["p", "At the foot of the Movement tab, [i]The general[/i] sets how far behind his group he rides, from 30 to 300 m. Nearer, the orders reach the men sooner; within %s m he shouts them himself. He hears this at once, without a messenger." % _n(Rules.SHOUT_DIST)],
		["p", "Further back, he sees more of the field, and is further from harm; but every order is slower."],
		["h2", "Without messengers"],
		["p", "Press M, or turn them off in Settings, and every order arrives at once. It is easier, and less true."],
		["quote", "Orders arrive in the order they were sent, and so do cancels.", ""],
	]})

	# ---- IV. Moving the line
	var i_: Dictionary = k["infantry"]
	var m_: Dictionary = k["mobile"]
	p.append({"head": "Moving the Line", "blocks": [
		["h1", "IV", "Moving the Line"],
		["p", "Choose [i]Move[/i] and the cursor becomes the group, exactly its size. It keeps to a straight line forward or back from where the group stands; move off that line to place it anywhere. Click, and it goes there and stops exactly there."],
		["p", "A line never turns or spins. Sent behind itself, it walks backwards, still facing the enemy, at [r]%s m a second[/r]." % _n(Rules.BACKWARDS)],
		["h2", "Paces, in metres a second"],
		["table", [
			["Foot: walk, quick, charge", "%s,  %s,  %s" % [_n(i_["walk"]), _n(i_["quick"]), _n(i_["charge"])]],
			["Horse: walk, trot, charge", "%s,  %s,  %s" % [_n(m_["walk"]), _n(m_["quick"]), _n(m_["charge"])]],
			["Messenger, a canter", _n(Rules.MESSENGER_SPEED)],
		]],
		["p", "Attacking men break into the charge by themselves over the last stretch: foot the last %s m, horse the last %s m." % [_n(i_["charge_from"]), _n(m_["charge_from"])]],
	]})
	p.append({"head": "Moving the Line", "blocks": [
		["h2", "The ground"],
		["p", "Slopes, rough ground, woods and fords all slow the men. Horse suffer most in woods. Hills hide what is behind them: you see only what your men could see."],
		["h2", "Standing to fight"],
		["p", "A group standing in its place fights as soon as an enemy reaches it. No order is needed."],
		["h2", "Arrangement"],
		["p", "In the Arrangement tab you choose how deep the group stands. Thinner is wider: more men touch the enemy, but fewer stand behind them. [i]Shield wall[/i] turns most arrows; [i]Face both ways[/i] turns the rear ranks about. It helps only a little."],
	]})

	# ---- V. How men fight
	p.append({"head": "How Men Fight", "blocks": [
		["h1", "V", "How Men Fight"],
		["p", "Only men touching the enemy fight. Each enemy man touching your group puts some of your men out of the fight every minute, and how many depends on where he strikes."],
		["sketch", "edges", "Where the blow falls, men put out a minute by each enemy man touching.", 240],
		["p", "Men turned away from the enemy do not fight back. Running men are cut down at %s by each rider and %s by each man on foot." % [_n(Rules.KILL_CHASE_RIDER), _n(Rules.KILL_CHASE_FOOT)]],
	]})
	p.append({"head": "How Men Fight", "blocks": [
		["plate", "front", "Two lines front to front. The bars over them are still low.", 230],
		["h2", "Bursts and pauses"],
		["p", "Two groups fighting front to front fight for [r]%d minutes[/r], step back, rest for %d, then close again. A group struck on its side or rear gets no rest." % [roundi(Rules.BURST / 60.0), roundi(Rules.PAUSE / 60.0)]],
		["h2", "Pushing"],
		["p", "More men pushing on a front push the enemy back, up to %s m a minute. The Engagement slider decides whether your men give ground, hold, or push." % _n(Rules.PUSH_MAX * 60.0)],
	]})

	# ---- VI. The danger bar
	p.append({"head": "The Danger Bar", "blocks": [
		["h1", "VI", "The Danger Bar"],
		["p", "Men do not count their dead. They see their friends falling, faster and faster, and fear what staying will cost. Each of your groups carries a bar that shows that fear."],
		["bar", 0.62, "The bar past its first mark: the men are falling back."],
		["p", "It holds the men already put out in this fight, and those the blows now falling on it will put out in the next %d minutes, as a share of the men it had when the fight began. Flanked, the blows come faster, and the bar climbs quickly." % roundi(Rules.BAR_HORIZON / 60.0)],
		["table", [
			["At %s" % _pct(Rules.BAR_BACK), "they fall back and regroup"],
			["At %s" % _pct(Rules.BAR_FLEE), "they flee the field"],
		]],
	]})
	p.append({"head": "The Danger Bar", "blocks": [
		["plate", "rear", "Riders on a group's rear. Its bar is past the first mark.", 240],
		["p", "The men do this themselves. You cannot hold them, as no general could."],
		["p", "The enemy's bars are hidden: you can only guess how near his men are to breaking. Alone against the AI you may show them in Settings."],
		["p", "The list down the left of the screen shows every bar of yours at once; click a name to look at that group."],
	]})

	# ---- VII. Falling back, and flight
	p.append({"head": "Falling Back, and Flight", "blocks": [
		["h1", "VII", "Falling Back, and Flight"],
		["p", "A group falling back runs [r]%d m[/r] straight back, or out an open side. While the enemy is on its heels it runs on, up to %d m, but never past its own camp. Then it stands and re-forms, which takes %d seconds. Surrounded, it has nowhere to go, and stands." % [roundi(Rules.RUN_BACK), roundi(Rules.RUN_BACK_MAX), roundi(Rules.REFORM_TIME)]],
		["p", "A group that flees is gone from the battle."],
		["h2", "The end"],
		["p", "The battle ends when every group of one side is running at the same time. Groups that have fallen back and re-formed count again: a line that wavers is not yet beaten."],
		["sketch", "fallback", "Falling back a bowshot, then standing again.", 170],
	]})
	p.append({"head": "Falling Back, and Flight", "blocks": [
		["h2", "Chasing"],
		["p", "Men who beat a group follow it while it runs. Halt them, or send them where you need them: a group chasing is a group not in your line."],
		["h2", "What it means for you"],
		["p", "Watch the bars. A group near its first mark can be relieved before it gives way: send riders at whatever presses it, or step the line back level with it."],
		["p", "And watch the enemy's gaps. Every group of his that falls back leaves its neighbours' sides bare."],
	]})

	# ---- VIII. The U
	p.append({"head": "The U", "blocks": [
		["h1", "VIII", "The U"],
		["p", "In the infantry's Manoeuvres tab. [i]Backstep U[/i]: the centre walks back to where you click, still facing the enemy, at up to %s m a second, and the ends hold their ground. [i]Wings forward[/i], the Roman way: the centre holds and the ends march forward. Either way the line becomes a U, and an enemy fighting your centre is inside it." % _n(Rules.back_speed("infantry", "quick"))],
		["sketch", "u", "He follows the centre in; the ends close round him in files.", 230],
		["p", "Then the ends close round him in files: each man walks along his lane, and turns to face the enemy only at his place, as the Africans did at Cannae."],
	]})
	p.append({"head": "The U", "blocks": [
		["h2", "How wide is wide enough"],
		["p", "To close behind him, each end must walk the length of his side and half his front. So a U closes when your front is about [r]twice his front and twice his depth[/r]."],
		["p", "An enemy 112 m wide and 12 m deep needs about 254 m of front. %s men 8 deep make only 150 m; the same men 4 deep make 300 m, and close it. The line does not thin by itself: form it thinner first, in the Arrangement tab." % _thousands(inf)],
		["p", "The cursor tells you before you click whether the ends can close."],
		["h2", "If he does not follow"],
		["p", "Cancel, and the group re-forms where it was. He may strike it while it does."],
	]})

	# ---- IX. The Mobile Unit
	p.append({"head": "The Mobile Unit", "blocks": [
		["h1", "IX", "The Mobile Unit"],
		["p", "The riders of the Mobile Unit are kept out of the line to strike where the enemy is weak: his sides and his rear."],
		["h2", "Making a gap"],
		["p", "His groups stand side by side in one line. Step one of yours back a little, giving ground and taking his blows, and the group fighting it follows. It now stands ahead of its neighbours, and a gap opens at its side. Send your riders through that gap and on to its rear."],
		["p", "He may see it coming and not follow, or send his own riders to close the gap and meet yours."],
		["h2", "The feigned retreat"],
		["p", "The riders wheel about and gallop back as if beaten, to where you click, then wheel to face him again. Whoever was fighting them follows, out of his line. [i]Pull up[/i] stops them where they are."],
	]})
	p.append({"head": "The Mobile Unit", "blocks": [
		["h2", "Charge along a route"],
		["p", "Press inside the ring round the riders and draw their path. They file into a column ten abreast, ride it at the trot, form line at its end and charge what stands within %s m." % _n(m_["charge_from"])],
		["p", "Caught while forming, they are weaker: only the riders already in their places fight."],
		["h2", "Split and join"],
		["p", "Type how many riders form a new part. Each part has its own general, name and shade of colour, and takes its own orders. [i]Join[/i] brings them back together."],
		["gap", 6],
		["sketch", "gap", "Making a gap: one group steps back, his follows it, and the riders slip through and behind.", 200],
	]})

	# ---- X. Archers, XI. The field, XII. Keys
	p.append({"head": "Archers", "blocks": [
		["h1", "X", "Archers"],
		["p", "Archers only move, shoot at the group you click, and stop shooting. Each man carries %d arrows and looses about %d a minute. Within %d m an arrow puts a man out 1 time in %d; out to %d m, half as often." % [roundi(Rules.ARROWS), roundi(Rules.SHOTS_PER_MIN), roundi(Rules.ARROW_NEAR), roundi(1.0 / Rules.ARROW_HIT), roundi(Rules.ARROW_FAR)]],
		["p", "They shoot at that group and no other until you say. Another can walk up to them unshot: turn them on it in time."],
		["p", "Men on foot under arrows stop and raise their shields by themselves, struck a tenth as often, until %d seconds after the last arrow. Riders ride on through them." % roundi(Rules.COVER_QUIET)],
	]})
	p.append({"head": "Archers", "blocks": [
		["h2", "Empty quivers"],
		["p", "Every arrow shot counts, however often you start and stop. When they are gone, fresh ones take [r]%d minutes[/r] to come up, and the archers cannot shoot at all. Caught then, they fall %d times as fast." % [roundi(Rules.ARROW_REFILL / 60.0), roundi(Rules.ARCHER_EMPTY)]],
		["p", "Struck on their front they fall as fast as other men struck on a side: keep them behind your foot."],
	]})
	p.append({"head": "The Field", "blocks": [
		["h1", "XI", "The Field"],
		["p", "Drag with the middle button, or WASD, to look about; the wheel brings you near or far. V tilts the view across the field or looks straight down. Tab goes to your next group."],
	]})
	p.append({"head": "Keys at a Glance", "blocks": [
		["h1", "XII", "Keys at a Glance"],
		["table", [
			["Choose groups", "click, or drag a box"],
			["Add to the choice", "Shift + click"],
			["All, or none", "Ctrl+A, Esc"],
			["Their orders", "right-click one of yours"],
			["Move", "right-click the ground"],
			["Attack", "right-click an enemy (archers shoot)"],
			["Hurry", "Ctrl"],
			["Halt", "H"],
			["Pause", "Space"],
			["Speed", "1, 2, 3, 4"],
			["Next group", "Tab"],
			["Names, banners", "N, B"],
			["Messengers", "M"],
			["Tilted view", "V"],
			["This book", "F1"],
			["New battle", "R"],
		]],
	]})
	return p
