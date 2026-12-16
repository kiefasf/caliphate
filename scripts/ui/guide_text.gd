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
		["p", "Two armies meet on open ground. They are exactly equal: the same men, the same weapons, the same ground. [i]Only how you use your men decides who wins.[/i]"],
		["h2", "What each army has"],
		["table", [
			["Infantry 1 to 6", "%s men each" % _thousands(inf)],
			["Archers 1", "%s men" % _thousands(arch)],
			["The Mobile Unit", "%s riders" % _thousands(foot / 8)],
		]],
		["p", "The infantry stand in one long line. The archers stand behind the middle of it. The riders of the Mobile Unit wait behind the archers."],
		["p", "Each group has a general on horseback, [r]%s m[/r] behind it, with a banner. You don't control the soldiers directly. You give orders to the generals, and they pass them on." % _n(Rules.GENERAL_BACK)],
	]})
	p.append({"head": "The Two Armies", "blocks": [
		["plate", "armies", "The two armies at the start, a little over a kilometre apart. Yours are at the bottom, the enemy's at the top.", 500],
		["p", "Zoomed out, each group is one block: a box for soldiers on foot, drums for riders. Zoom in and you see every soldier."],
	]})

	# ---- II. Giving orders
	p.append({"head": "Giving Orders", "blocks": [
		["h1", "II", "Giving Orders"],
		["p", "Click a group to select it. Drag a box to select several. Shift adds more. Ctrl+A selects all. Esc clears the selection."],
		["p", "[i]Right-click[/i] one of your groups (or its general) to open its orders. They are in tabs: Movement, Manoeuvres, Split, Join, Arrangement, Engagement and, for foot, Shield. Each kind of group only shows the orders it can do."],
		["h2", "Shortcuts"],
		["table", [
			["Move the selected groups", "right-click the ground"],
			["Line them up along a line", "right-drag the line"],
			["Attack", "right-click an enemy"],
			["Go faster", "hold Ctrl"],
			["Halt", "H"],
			["Pause and plan", "Space"],
		]],
		["p", "You can give orders while paused. They start when you unpause."],
	]})
	p.append({"head": "Giving Orders", "blocks": [
		["plate", "orders", "A group's orders. The bar at the top shows how close the group is to breaking.", 500],
		["p", "You can cancel or change any order. The soldiers go back to how they stood."],
	]})

	# ---- III. Generals and messengers
	p.append({"head": "Generals and Messengers", "blocks": [
		["h1", "III", "Generals and Messengers"],
		["p", "Orders are not instant. You tell the group's general. The general sends one of [r]%d messengers[/r]. The messenger rides to the group at %s m a second and shouts the order from %s m away. Then it takes %s more seconds to pass along the ranks." % [Rules.MESSENGERS, _n(Rules.MESSENGER_SPEED), _n(Rules.SHOUT_DIST), _n(Rules.ORDER_DELAY)]],
		["sketch", "messenger", "General to messenger, messenger to the group, then along the ranks.", 210],
		["p", "With the general %s m back, an order takes about half a minute in all (about %d s of that is the ride). If every messenger is out, the next order waits until one comes back." % [_n(Rules.GENERAL_BACK), roundi(ride)]],
	]})
	p.append({"head": "Generals and Messengers", "blocks": [
		["h2", "Moving the general closer"],
		["p", "At the bottom of the Movement tab, [i]The general[/i] sets how far behind the group the general rides: 30 to 300 m. Closer means faster orders. Within %s m the general shouts the orders directly, with no messenger." % _n(Rules.SHOUT_DIST)],
		["p", "Further back, the general sees more and is safer, but every order is slower."],
		["h2", "Turning messengers off"],
		["p", "Press M (or use Settings) and every order arrives instantly. Easier, but less realistic."],
		["quote", "Orders arrive in the order you sent them. So do cancels.", ""],
	]})

	# ---- IV. Moving the line
	var i_: Dictionary = k["infantry"]
	var m_: Dictionary = k["mobile"]
	p.append({"head": "Moving the Line", "blocks": [
		["h1", "IV", "Moving the Line"],
		["p", "Choose [i]Move[/i] and your cursor becomes the group's outline, at its real size. It slides straight forward or back from where the group stands; move the mouse off that line to put it anywhere. Click, and the group walks there and stops exactly there."],
		["p", "A group never turns around. Sent backwards, it walks backwards, still facing the enemy, at [r]%s m a second[/r]." % _n(Rules.BACKWARDS)],
		["h2", "Speeds, in metres a second"],
		["table", [
			["On foot: walk, quick, charge", "%s,  %s,  %s" % [_n(i_["walk"]), _n(i_["quick"]), _n(i_["charge"])]],
			["Riders: walk, trot, charge", "%s,  %s,  %s" % [_n(m_["walk"]), _n(m_["quick"]), _n(m_["charge"])]],
			["Messenger", _n(Rules.MESSENGER_SPEED)],
		]],
		["p", "Attacking soldiers charge on their own for the last stretch: %s m on foot, %s m on horseback." % [_n(i_["charge_from"]), _n(m_["charge_from"])]],
		["p", "Sent to attack an enemy who isn't in front of them, your soldiers turn to face him themselves: each walks to his place in the line facing the new way, and they go at him face first. If he moves off to one side on the way, they turn to him again. A plain move never turns the line."],
	]})
	p.append({"head": "Moving the Line", "blocks": [
		["h2", "The ground"],
		["p", "Slopes, rough ground, woods and river crossings slow everyone down. Woods slow riders the most. Hills block the view: you only see what your soldiers can see."],
		["h2", "Standing still"],
		["p", "A group standing still fights any enemy that reaches it. You don't need to order it."],
		["h2", "Struck from the side"],
		["p", "A group in its ranks that is attacked turns to face the first enemy to strike it. Nobody moves: each man turns where he stands. A line struck on its end then fights with that end for its front: few men across it, the rest of the line behind them. Others striking it afterwards hit whatever edge they reach; it keeps facing the first until he is beaten off, then turns to any other still at it. Your orders end this; a shield wall never turns. A column of riders on the move can be caught off guard."],
		["h2", "Arrangement"],
		["p", "The Arrangement tab sets how deep the group stands. Fewer ranks make a wider line: more soldiers touch the enemy, but fewer stand behind them. [i]Face both ways[/i] turns the back ranks around; it helps only a little."],
		["h2", "Shield"],
		["p", "The Shield tab holds [i]Shield wall[/i]: shields up, arrows hit a tenth as often, but the group can't move or push."],
		["p", "[i]Select men[/i] (foot of 100 men or more) makes a shield selection: chosen men turn to face out, shields up, while the rest stand as they are. Drag along any row or file of the group, from any man, its edges or its middle; still holding, right-click to turn there and go on along the other way, as often as you like. With Outward, a row in the front half faces the front, one in the back half the back; a file in the left half faces left, one in the right half right. Let go, then click an enemy group for them to face it however near another comes, or [i]Lock to closest enemy[/i] for them to keep turning to whichever is nearest (not one running from the field), or [i]Outward[/i], and [i]Confirm[/i]. Each bar in the list has the same three buttons, to change it as it stands; with no enemy left to face, they hold the way they last faced. The turned men meet what strikes their edge face to face and fight it as a held line does, losing half as many and killing half as many, and stop most arrows from the side they face; the front loses the men taken from it."],
		["p", "A group keeps up to 12 selections, each in its own colour, listed as bars in its Shield tab. [i]ON[/i] and [i]OFF[/i] turn one's men out or back to the front, keeping it; [i]×[/i] deletes it; [i]Activate All[/i] and [i]Deactivate All[/i] do every one, and with several groups selected, every one of theirs, each group by its own messenger. Click a bar to ring its men on the field in its colour, fainter while it is OFF; click it again to put the rings out. Several can be lit at once, and they stay lit while you command other groups. Each selection keeps to the same edges as men fall. The shield wall holds them all until it is lowered; falling back puts them all OFF; fleeing, splitting, joining, a new number of ranks or being broken apart deletes them. One facing a group that runs or is gone goes OFF, and so do the newest ones when too few men remain."],
	]})
	p.append({"head": "Moving the Line", "blocks": [
		["h2", "Splitting foot"],
		["p", "Infantry and archers split under their own [i]Split[/i] tab. Type into how many groups, or leave it empty, then drag across the men: whole rows or whole columns, always from an edge. Let go, then [i]Finalize selection[/i] or [i]Re-select[/i]. Each part chosen takes its own colour."],
		["p", "With a number typed, the men left over become the last group by themselves. With none, choose as many parts as you like, then [i]Confirm split[/i]. Every man stays where he stands; each part is a group of its own with its own general. Not while falling back or fleeing."],
		["h2", "Joining foot"],
		["p", "Under the [i]Join[/i] tab, [i]Choose the groups[/i] lights every group of the same kind whose ranks touch this one's, 2 m apart at most, or touch one already chosen. Click them, then [i]Finalize selection[/i] and [i]Join groups[/i]. When the order arrives they become one group in one grid, under this group's name and general; each man walks to his place."],
		["p", "Not while fighting, falling back or fleeing. If a group moves apart or is caught in a fight before the order arrives, the join is called off."],
	]})

	# ---- V. How men fight
	p.append({"head": "How Soldiers Fight", "blocks": [
		["h1", "V", "How Soldiers Fight"],
		["p", "Only soldiers who touch the enemy fight. Every enemy soldier touching your group takes some of your soldiers out of the fight each minute. How many depends on where the blow lands: front, side or back."],
		["p", "Fights start on purpose: two groups standing near each other don't fight until one is sent at the other or walks into him. A group stops to fight only when an enemy stands in its way, or when it has no order. Marching past an enemy that touches its side, it keeps marching: the soldiers touching him strike him as they go, and he strikes them. This holds for every order: when an enemy steps into a group's way, whether it is moving, pulling back, feigning flight or stepping back into a U, the order ends and it fights him there. Riders caught in a feigned retreat stay turned about, their backs to whoever was chasing them."],
		["sketch", "edges", "Soldiers taken out each minute by one enemy soldier, by where the blow lands.", 240],
		["p", "The blows add up, and the soldier who is hit is the one who falls. A soldier with enemies on several sides falls fastest. A surrounded crowd is cut down from the outside in. When a soldier falls, the one behind steps forward into the gap."],
	]})
	p.append({"head": "How Soldiers Fight", "blocks": [
		["plate", "front", "Two lines fighting face to face. The danger bars above them are still low.", 230],
		["h2", "Pressing into gaps"],
		["p", "Soldiers in a fight push into any open ground in front of them, walking straight ahead. If the enemy steps back or leaves a gap, they follow into it on their own, and their ranks break up. Press [i]Halt[/i] to stop them and put them back in ranks where they stand."],
		["h2", "No rest"],
		["p", "Two groups fighting face to face fight on without a break until one of them falls back or runs."],
	]})
	p.append({"head": "How Soldiers Fight", "blocks": [
		["h2", "Running soldiers"],
		["p", "Soldiers facing away from the enemy don't fight back. Running soldiers are cut down at %s a minute by each rider and %s by each soldier on foot." % [_n(Rules.KILL_CHASE_RIDER), _n(Rules.KILL_CHASE_FOOT)]],
		["h2", "Pushing"],
		["p", "While an enemy touches your group, on any side, its Engagement tab lights up: [i]HOLD[/i] and [i]PUSH[/i]. With neither chosen it stands on its line and fights, the men behind stepping up into the places of the fallen. HOLD locks it on its line: its front kills half as many and loses half as many. PUSH, with its Force from 0 to 100%%, kills up to a quarter more at the front and loses up to %s more; each time it cuts down a whole rank of the enemy files it touches, it steps forward a rank and shoves them back a rank. If they have men or the field's edge close behind, they can't go back and are crushed in instead. Pushed through part of its front only, a group gives way file by file: the files pushed back stand a rank behind the rest, tied to its next rank, their neighbours' sides laid open; pushed back past its last rank, it breaks apart into separate groups. Out of the fight, files pushed back walk up into line again. A group in shield wall can't push. When no enemy touches it, or it falls back or flees, both go dark again." % "15%"],
	]})

	# ---- VI. The danger bar
	p.append({"head": "The Danger Bar", "blocks": [
		["h1", "VI", "The Danger Bar"],
		["p", "Soldiers don't count their losses. They see their friends falling, faster and faster, and get scared. Every group has a bar that shows that fear."],
		["bar", 0.62, "This bar is past the first mark: the group is falling back."],
		["p", "The bar counts the soldiers already lost in this fight, plus the ones the blows landing right now will take in the next %d minutes, out of how many the group had when the fight started. Hit from the side or back, the blows come faster and the bar rises fast." % roundi(Rules.BAR_HORIZON / 60.0)],
		["table", [
			["At %s" % _pct(Rules.BAR_BACK), "the group falls back and re-forms"],
			["At %s" % _pct(Rules.BAR_FLEE), "the group runs from the battle"],
		]],
	]})
	p.append({"head": "The Danger Bar", "blocks": [
		["plate", "rear", "Riders attacking a group from behind. Its bar is past the first mark.", 240],
		["p", "The soldiers decide this themselves. You can't stop them."],
		["p", "You can't see the enemy's bars, so you have to guess how close the enemy is to breaking. Against the computer you can show them in Settings."],
		["p", "The list on the left of the screen shows all your bars at once. Click a name to jump to that group."],
	]})

	# ---- VII. Falling back, and flight
	p.append({"head": "Falling Back and Running", "blocks": [
		["h1", "VII", "Falling Back and Running"],
		["p", "A group that falls back runs [r]%d m[/r] straight back, or out an open side. If the enemy keeps chasing, it keeps running, up to %d m, but never past its own camp. Then it stops and re-forms, which takes %d seconds. A surrounded group has nowhere to run, so it stays." % [roundi(Rules.RUN_BACK), roundi(Rules.RUN_BACK_MAX), roundi(Rules.REFORM_TIME)]],
		["p", "A group that runs from the battle is gone for good."],
		["h2", "How the battle ends"],
		["p", "You beat the enemy one group at a time. Each group you drive from the battle is gone for good. The battle is won when the enemy has no group left standing. A group that only fell back re-forms and fights again, so it isn't beaten yet."],
		["sketch", "fallback", "Falling back a bowshot, then standing again.", 170],
	]})
	p.append({"head": "Falling Back and Running", "blocks": [
		["h2", "Chasing"],
		["p", "Soldiers who beat a group chase it while it runs. Halt them, or send them somewhere useful: a group that is chasing is a gap in your line."],
		["h2", "What to watch"],
		["p", "Watch your bars. A group close to its first mark can be saved before it breaks: send riders at whatever is hitting it, or step the line back level with it."],
		["p", "Watch for gaps in the enemy line too. Every enemy group that falls back leaves the sides of its neighbours open."],
	]})

	# ---- VIII. The U
	p.append({"head": "The U", "blocks": [
		["h1", "VIII", "The U"],
		["p", "Find it in the infantry's Manoeuvres tab. [i]Backstep U[/i]: the middle of your line walks back to where you click, still facing the enemy, at up to %s m a second, while the two ends stay put. [i]Wings forward[/i]: the middle stays put and the two ends march forward. Either way your line becomes a U." % _n(Rules.back_speed("infantry", "quick"))],
		["sketch", "u", "The enemy comes into the U; the two ends close around it.", 230],
	]})
	p.append({"head": "The U", "blocks": [
		["p", "The enemy group fighting your middle pushes into the open ground on its own. Nobody orders it in. Its soldiers walk straight forward and lose their ranks. Then your two ends close around it: the soldiers walk in files to their places and turn to face the enemy there. That is how the Africans surrounded the Romans at Cannae."],
		["h2", "How wide is wide enough"],
		["p", "To close behind the enemy, each end has to walk the whole side of the enemy group and half its front. So the U closes when your line is about [r]twice as wide as the enemy's front, plus twice its depth[/r]."],
		["p", "An enemy group 112 m wide and 12 m deep needs about 254 m of line. %s soldiers 8 ranks deep make only 150 m; the same soldiers 4 deep make 300 m, which is enough. The line won't thin out by itself: make it thinner first, in the Arrangement tab." % _thousands(inf)],
		["p", "Before you click, the cursor shows whether the ends can close."],
	]})
	p.append({"head": "The U", "blocks": [
		["h2", "If another enemy group is next to it"],
		["p", "The U only closes around the enemy group that came in. If an enemy group next to it is fighting one of your ends, that end stays and fights. The other end closes alone, along the side and across the whole back."],
		["h2", "If the enemy doesn't come in"],
		["p", "Cancel, and your group goes back to how it stood. The enemy may attack while it does."],
		["h2", "How to stop the U being done to you"],
		["p", "Watch for it: the enemy's middle steps back while its ends stand still. Press [i]Halt[/i] and your soldiers stop and re-form their ranks. The ends need about a minute and a half to close, so you have time. Send another group or riders at one of the ends: an end that is busy fighting can't close."],
	]})

	# ---- IX. The Mobile Unit
	p.append({"head": "The Mobile Unit", "blocks": [
		["h1", "IX", "The Mobile Unit"],
		["p", "The riders of the Mobile Unit stay out of the line, ready to strike where the enemy is weak: the sides and the back."],
		["h2", "Making a gap"],
		["p", "The enemy groups stand side by side in one line. Step one of your groups back a little, giving ground. The enemy group fighting it follows. Now it sticks out ahead of its neighbours, and a gap opens beside it. Send your riders through that gap and around to its back."],
		["p", "The enemy may see it coming and not follow, or send riders to close the gap."],
		["h2", "The feigned retreat"],
		["p", "The riders turn and gallop back as if beaten, to where you click, then turn to face the enemy again. Whoever was fighting them follows, out of their own line. [i]Pull up[/i] stops your riders where they are."],
		["p", "It needs open ground. No enemy may be able to get into their way before they are past: a group standing still needs about 9 s for an order to reach it, then comes at its fastest, so foot must stand farther off than enemy riders do. The cursor turns red where the way back isn't open and names the group that could cut them off. A friend only must not stand in the way."],
	]})
	p.append({"head": "The Mobile Unit", "blocks": [
		["h2", "Charge along a route"],
		["p", "Press inside the ring around the riders and draw their path. They form a column ten wide, ride the path at the trot, form a line at the end and charge anything within %s m." % _n(m_["charge_from"])],
		["p", "If they are hit while forming up, they are weaker: only the riders already in place fight."],
		["h2", "Split and join"],
		["p", "Type how many riders go into a new group. Each part gets its own general, name and shade of colour, and takes its own orders. [i]Join[/i] puts them back together."],
		["gap", 6],
		["sketch", "gap", "Making a gap: one group steps back, the enemy follows, and the riders slip through and around.", 200],
	]})

	# ---- X. Archers, XI. The field, XII. Keys
	p.append({"head": "Archers", "blocks": [
		["h1", "X", "Archers"],
		["p", "Archers move, rain arrows on a box you drag on the ground, and stop shooting. Each shoots about %d arrows a minute. Within %d m the first three rows shoot straight: 1 arrow in %d takes a soldier out. The rows behind, and everyone beyond %d m, lob their arrows: half as many. Nothing reaches past %d m." % [roundi(Rules.SHOTS_PER_MIN), roundi(Rules.ARROW_NEAR), roundi(1.0 / Rules.ARROW_HIT), roundi(Rules.ARROW_NEAR), roundi(Rules.ARROW_FAR)]],
		["p", "Shields catch arrows from the front and the left: lobbed ones are a tenth as likely to hit, straight ones a quarter. From the right or behind, or on men fighting or fleeing, shields don't help, and archers carry none. Horses are twice the mark. Deep blocks catch more."],
		["p", "They keep shooting into that box until you tell them otherwise. An enemy group outside it can walk right up to them unshot, so drag a new box in time."],
	]})
	p.append({"head": "Archers", "blocks": [
		["h2", "Fire on an area"],
		["p", "Drag a box on the ground, within %d m of their front: arrows fall on [r]everyone[/r] in it, your own men too. At most %d m² an archer; the smaller the box, the thicker the arrows. Moving them ends it." % [roundi(Rules.ARROW_FAR), roundi(Rules.BOX_AREA)]],
		["h2", "Arrows"],
		["p", "Each archer carries %d minutes of shooting. Resting, they get arrows back slowly, but not while fighting or fleeing. Run dry, they can't shoot again until a minute's worth is back. The bar under their danger bar shows what is left." % roundi(Rules.AMMO_FULL)],
		["p", "Hit from the front, archers fall as fast as other soldiers hit on their unshielded side. Keep them behind your infantry."],
	]})
	p.append({"head": "The Field", "blocks": [
		["h1", "XI", "The Field"],
		["p", "Drag with the middle mouse button, or use WASD, to look around. The wheel zooms in and out. V switches between a tilted view and straight down. Tab jumps to your next group."],
	]})
	p.append({"head": "Playing with Friends", "blocks": [
		["h2", "Playing with friends"],
		["p", "On the start screen, choose [i]Play with Friends[/i]. One of you presses [i]Host[/i] and tells the others their address. The others type it in and press [i]Join[/i]. Everyone needs the same private network, such as Radmin VPN (free)."],
		["p", "Then everyone picks an army, up to 4 on each. The host can rename the armies, then starts the battle. An army nobody picked is played by the computer."],
		["p", "Two or more on one army share it along the line: the first player takes the left end, the next the part to their right. You command only your own groups. Your teammates' groups carry their names."],
		["p", "Anyone can pause. If a player leaves, a teammate takes over their groups. If everyone on an army leaves, the battle pauses: press Space and the computer plays that army until someone joins again."],
	]})
	p.append({"head": "Keys at a Glance", "blocks": [
		["h1", "XII", "Keys at a Glance"],
		["table", [
			["Select groups", "click, or drag a box"],
			["Add to the selection", "Shift + click"],
			["Select all / none", "Ctrl+A, Esc"],
			["Open orders", "right-click one of yours"],
			["Move", "right-click the ground"],
			["Attack", "right-click an enemy (archers shoot)"],
			["Go faster", "Ctrl"],
			["Halt", "H"],
			["Pause", "Space"],
			["Game speed", "1, 2, 3, 4"],
			["Next group", "Tab"],
			["Names, banners", "N, B"],
			["Messengers on/off", "M"],
			["Tilted view", "V"],
			["This guide", "F1"],
			["New battle", "R"],
		]],
	]})
	return p
