# Caliphate (working title)

A realistic 2D battle game made with Godot 4. Two armies, the same on both sides, meet on
open ground, and you command one of them. Every soldier is a body of his own (a small
pentagon, its point to his front); men fight only where their bodies touch, and a group
breaks when the blows on it grow too heavy. Play alone against the AI, or with friends,
up to 4 on each army.

## How to run

1. Download Godot 4 (standard version, not .NET) from https://godotengine.org/download/windows/
2. Unzip it and run the Godot exe.
3. Click **Import**, choose this folder's `project.godot`, then press **Run** (F5).

The game opens on the **start** screen (`scenes/start.tscn`). Press **Start battle** to
open `scenes/battle.tscn`; the guidebook (F1 in battle) explains every control. The
design is `Documents/Caliphate Roadmap/Game Design.md`. (`scenes/main.tscn` is an old
city screen from an earlier plan, not used.)

Each army (both are the same, 9,000 men): Infantry 1 to 6 (1,200 each, one line,
numbered from the army's left), Archers 1 (800, 35 m behind the centre) and the Mobile
Unit (1,000 riders, one per 8 foot, 180 m behind). Every group has its own general riding
behind it; there is no army commander on the field.

## Playing with friends (Game Design 14a, 14b)

Play with Friends on the start screen. One player hosts; the others join with the
host's address on a shared private network such as Radmin VPN (port 24600, UDP). Everyone
picks an army, up to 4 on each; the host can rename the armies ("Army 1" and "Army 2" at
first) and starts the battle. An army nobody picked is the AI's. Two or more on an army
share it along the line, left wing first; each commands only their own groups.

## Deployment (not used for now: Game Design N11)

Before battle you place your army on your side of the field (`scenes/deploy.tscn`).
Time runs (Pause / x1 / x4 / x10 / x30 in the sidebar, Space pauses) because men take
real time to move.

New groups:
1. In the sidebar's Army tab, click Infantry, Archers or Cavalry.
2. Type the exact number of men and how many ranks deep.
3. The cursor shows the formation with every man as a dot; Q/E turn it.
4. Click empty ground inside the dashed area. Green = allowed, red = not.
   New groups stand already formed.

Placed groups: click one to select it, then
- change "Ranks deep" to reform it (wider and shallower, or narrower and deeper),
- Q/E or the buttons to turn it,
- right-click the ground to march it there.
After an order the men wait a few seconds (the order reaching them), then each walks
to his new place at a real pace (1.3 m/s on foot, 1.7 m/s for horses at a walk). A note
under the group counts down until it is formed. "Send back to the reserve" returns it.

Formations tab: shapes saved with "Save this shape as a formation". Click one to place
men already standing that way. Saved in the user folder, kept between games.

Rules: groups can't overlap, must keep 10 m clear between them, must be fully inside
your area, and can't stand in the river (fords are fine).

Map: click and drag (or middle-drag, or WASD) to move it, mouse wheel to zoom, close
enough to see each man (and each horse). The sidebar tucks away with the tab on its
edge or the Tab key.

All movement numbers (spacing, walking speeds, order delay) live in one file,
`scripts/rules/rules.gd`, so every part of the game uses the same maths.
Files: `scripts/deploy/` (group.gd = the men of one group), close-up ground detail in
`scripts/battle/ground_detail.gd`, parchment look in `scripts/ui/parchment.gd`.

## Battle (milestone 2, rebuilt on the shared rules)

- Random 8 km x 5 km battlefield: hills, forests, sometimes a river with fords.
- Two equal armies of 8 groups (above): the foot in one line with 15 m between groups,
  the archers just behind its centre, the Mobile Unit behind them.
- Every number for how men stand and move comes from `scripts/rules/rules.gd`, the same
  file the deployment screen reads, with its sources written next to it (Vegetius'
  marching steps, the Strategikon's spacing, horse gait studies, camel speeds). Figures
  with no good source are marked "estimate" there.
- A formation is files x ranks: 1 m of front and 1.5 m between ranks a foot soldier,
  0.9 m x 2.4 m a horse. As men fall the files close up and the line gets narrower.
  Every man is drawn as a dot at his true size and place.
- Three paces: walk (foot 1.3 m/s), quick (full step 1.6 m/s, horses trot 3.4-4.2),
  charge (a 2.6 m/s jog for foot over the last 30-40 m, horses gallop 10-12.5 m/s over
  the last 200-250 m). There is no stamina: hurrying costs nothing.
- A line wheels with its outer end walking round the middle, so a 141 m line needs
  about 90 seconds for a quarter turn; turning about takes 2 s, each man in his place.
  An order takes 6 s to pass down the ranks before the men move.
- The battle runs in fixed steps of 0.1 s of game time. A faster speed only runs more
  steps a second, so a battle at x30 comes out exactly the same as at x1.
- Orders are plain data naming formations by number (`battle.command({...})`), the
  same for the player, the AI and, later, a second player over the network. Every AI
  runs inside the battle's steps.
- Combat (build step 2, Game Design section 8): no stamina, health or morale. Only men
  touching the enemy fight. Each enemy man in contact puts out 0.01 of ours a minute on our
  front, 0.05 on a side, 0.15 on the rear (0.3 a rider, 0.05 a foot soldier, chasing running
  men); men facing away don't fight back. A third of those put out in a frontal fight die,
  two thirds on a side, the rear or running. Face-to-face fights go in 15-minute bursts with
  5-minute pauses (5 m apart); a group hit on a side or the rear gets no pause. More men on a
  front push the enemy back (0.1 x (r - 1) m/s, at most 0.78, the speed of walking
  backwards). Each group has a danger bar: (men lost in this fight + men the blows now
  falling on it will put out in the next 15 minutes) / men it began the fight with. At 20%
  it falls back a bowshot and re-forms in 30 s; at 40% it flees the field. Arrows: 35 an
  archer, 6 a minute, 1 in 200 within 133 m, half that to 300 m; archers shoot only the group
  they are told to, and when the arrows are gone fresh ones take 3 minutes, during which
  they fall 3 times as fast. All numbers are in
  `scripts/rules/rules.gd`.
- The battle ends only when every group of one side is running.
- Fog of war, messengers carrying orders.
- The ground slows men by researched figures (Tobler's hiking function for slopes, his
  off-path factor for the river's rough banks, orienteering speed grades for woods;
  fords and deep water are estimates). A formation goes at the pace of its slowest part.
- Formations are solid: they can't walk or wheel through each other. Ordered through a
  friendly formation, a line goes round the nearer end.
- Messengers canter at 6 m/s (a canter is 4.4-7.5 m/s), slowed by the ground.
- Sight: hills, woods deeper than 100 m and the horizon block it. Beyond 1,500 m you see a
  body of troops but not what it is. You never see the enemy's losses.
- Trees are real size (crowns 5-16 m, about 40% of a wood's ground), drawn as one batch
  per square and only when close enough to see.
- The AI gives its orders through the same generals and messengers and sees only what its
  men see.
- Files: `scripts/battle/`, `scripts/rules/rules.gd`

## Tests

Headless checks (no window), run from this folder with the console version of Godot:

- `--headless --path . --script res://tests/sim_test.gd`: three full AI-vs-AI battles, prints who won
- `--headless --path . --script res://tests/sim_trace.gd`: one battle, army state every 30 minutes
- `--headless --path . --script res://tests/battle_rules.gd`: x1 and x30 give the same battle; march, wheel and about-face times match the rules
- `--headless --path . --script res://tests/combat_rules.gd`: every combat number against the worked examples in Game Design section 8
- `--headless --path . --script res://tests/terrain_rules.gd`: slopes, a march through a wood, a messenger's ride, going round a friendly line, sight over a hill and at 1,500 m
- `bash tests/duel_test.sh`, `bash tests/net_test.sh`, `bash tests/coop_test.sh`: copies of the game on one computer playing each other over the network (one against one; two against two with a player leaving and another joining; two together against the AI). Each prints NET VERDICT.
- `--path . --script res://tests/trees_shot.gd -- <folder>`: a wood at four zooms
- `--path . --script res://tests/shot.gd -- <folder>`: battle screenshots (start, mid-battle, close up)
- `--path . --script res://tests/fps_probe.gd -- novsync` and `tests/fps_battle.gd`: frame rate at each zoom, with each layer switched off in turn
- `--path . --resolution 1600x900 --script res://tests/fps_all.gd`: frame rate on every menu page, the guidebook, and the battle from its start at each speed and zoom (pass: all above 200)
- `--path . --resolution 1600x900 --script res://tests/fps_late.gd -- 7 13`: the same 13 minutes into a heavy fight, and how fast the battle really runs at each speed
- `--headless --path . --script res://tests/ai_full.gd -- <seed>`: a whole battle, the AI on both sides; run it with `CROWD_HELPERS=0` and without to check the result is the same however many threads the crowd uses
- `--headless --path . --script res://tests/column_native.gd`: the riders' column worked out in the crowd module matches the GDScript
- `--path . --script res://tests/start_shot.gd -- <folder>`: start screen, presses Start battle, checks both armies are equal, screenshots
- `--headless --path . --script res://tests/deploy_rules.gd`: checks the deployment rules
- `--path . --script res://tests/deploy_shot.gd -- <folder>`: deployment screenshots
- `--path . --script res://tests/deploy_input.gd -- <folder>`: simulated drag, click and Tab
- `--headless --path . --script res://tests/group_reform.gd`: reforming times, nobody sharing a place
- `--path . --script res://tests/deploy_orders.gd -- <folder>`: orders, refusals, formations, screenshots

## City controls

| Action | Input |
|---|---|
| Pan | Right or middle mouse drag, or WASD / arrow keys |
| Zoom | Mouse wheel |
| Pause | Space |
| Speed | 1 = normal, 2 = x4, 3 = x12 |
| New random map | R |
| See who someone is | Hover over a dot |

## What exists so far (milestone 1)

- A generated map: river, roads, a walled city, palace, mosque, market,
  barracks, workshops, about 190 houses, fields and two villages.
- About 800 people with a daily routine: home at night, work by day, the mosque
  at prayer times, the market in the morning and evening, guards on patrol.
- Day and night, with a 20-minute in-game day at normal speed.

## Dot colours

| Colour | Role |
|---|---|
| Gold | Farmer |
| Orange | Merchant |
| Light blue | Craftsman |
| Red | Guard |
| White | Scholar |
| Lilac | Townsperson |

## Files

- `scripts/main.gd`: sets up the screen and keyboard shortcuts
- `scripts/world.gd`: map generation and drawing
- `scripts/npcs.gd`: the people and their daily routine
- `scripts/game_clock.gd`: time of day, prayer times, day/night colour
- `scripts/camera_rig.gd`: pan and zoom
- `scripts/hud.gd`: on-screen panels

## Art credits

Shapes are placeholders for now. Painted terrain tiles planned from
David Baumgart (dgbaumgart.com); the licence asks for credit.

Fonts (SIL Open Font License 1.1, licence files in `assets/fonts/`, which must ship with the game):
- Amiri, by the Amiri Project Authors (aliftype): body text, with Arabic support
- IM Fell English, by Igino Marini: titles

Ground textures (CC0, public domain, from ambientCG.com; credit not required but given):
- `assets/textures/grass.jpg`: Grass004
- `assets/textures/earth.jpg`: Ground037
- `assets/textures/sand.jpg`: Ground054

## The world around the field

The battlefield (8 x 5 km) sits in a world that runs 20 km past it on every side (`FAR` in
`scripts/battle/battlefield.gd`). All of it follows the battlefield's own rules: the same
number, size and height of hills and woods per square km, the same trees, the same ground.
The world is cut into 2 km squares. Each square is made from the map's seed and its place,
so it always comes out the same, and only when first needed: `features()` makes its hills
and woods, and `scripts/battle/ground.gd` makes its ground and trees when it comes into view,
nearest the middle of the screen first, about 6 ms per frame (a square takes about 4 ms).
A plain sheet of the same ground lies underneath, so a square not yet made never shows a hole.
The river runs on through the whole world. `shaders/ground.gdshader` paints the ground from the
three photo textures, blended by noise, forest floors and river banks, and lit by the hills.

The camera can pull back to see about 40 km across but never past the edge of the world
(`view_margin` and `_fit_zoom()` in `scripts/camera_rig.gd`). F glides back to the army
(`focus_on()`); M hides map symbols. Men are drawn at true size at every zoom.
Tests: `tests/chunk_speed.gd` (time per square, same land every time, density),
`tests/world_edge_shot.gd`, `tests/view_shot.gd` (far view, true view, back to the army).

3D models and sounds (all CC0, see `assets/models/SOURCES.txt` and `assets/sounds/SOURCES.txt`):
Poly Haven rocks, shrubs and trees; Quaternius Medieval Village MegaKit; OpenGameArt medieval weapon sounds.
