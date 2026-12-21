# Yggdrasil System — Spec

The Mac desktop as the cockpit of a magic spaceship, in the register of
early-90s anime and games. Two references, with distinct jobs:

- **Yggdrasil** (Ah! My Goddess) is the world: the abstract space the
  cockpit looks out onto. Pale, severe, thin light on a deep ground; a
  lattice that drifts; a tree that is secretly a diagram; bugs that are
  literally rabbits. Spells are system calls. Errors hop.
- **The Gummi ship** (Kingdom Hearts) survives as structure only: the
  hull is built from instruments snapped into slots, and one day a garage
  mode rearranges them. Its jelly look was tried on 2026-09-09 and
  abandoned the same day (Josh: "it looks bad" against the void). The
  instruments are now **magic circles**: concentric rings of glyphs
  turning around each instrument, each ring at its own speed, every
  other ring the other way, in the void's own hairline register.

Decided 2026-09-09. Sibling of NERViewer (`../NERViewer`), which becomes
the first instrument block. Named the Yggdrasil System the same night;
the working title MagitechDesk is retired (project name, bundle id
`edu.pdx.josh.yggdrasil`, the dock file's `by`).

## Frame

1440x900 design space, scaled to cover the usable screen in desktop mode.
The window stretches in canvas_items/expand, so a screen wider than
16:10 (the Dock and menu bar showing, zen off) widens the frame past
1440. Main is a Node2D, so the void's anchors bind to nothing; it
follows the viewport by hand (void.gd `_fit`), as the hull does. Until
2026-09-11 it stayed 1440 wide and stopped 136 design px short of the
right edge over the desktop; Josh caught it.

```
┌──────────────────────────────────────────────────────────────┐
│ ·   ·    the void: lattice, motes, slow drift         ·    ·  │
│   ( sigil )                                      ( sigil )   │
│   ( sigil )  side columns: docked sigil blocks   ( sigil )   │
│                          Yggdrasil, live, rooted on the rail │
│──┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───┴───│
│  hull rail: a hairline with ruler ticks; the tree's root     │
└──────────────────────────────────────────────────────────────┘
```

The middle stays nearly clear: that is where real windows live. In
desktop mode the window is always on top and covers the screen, but the
mouse passthrough polygon is only each instrument's disc and a 16 px
strip under the rail's hairline, somewhere to click so the keys reach
the cockpit. Clicks anywhere else go straight to the desktop. The void
is a canopy you look through, not a wall. Tightened twice: 2026-09-09
from the full columns to the columns as far down as their instruments,
and 2026-09-11 to the discs and the strip, after Josh found the
top-left column sitting over the traffic lights of most windows and the
rail band over their bottom edges, so he could not minimize them and
kept leaving zen. The polygon is one even-odd shape (macOS tests it by
ray cast): every disc is reached from the strip along a retraced,
zero-width bridge.

The HUD can be stowed (H): the hull, its instruments, and NERViewer
(hidden as an app through System Events, shown again when the HUD
returns or the cockpit quits) fade out over 0.8 s while the void and
Voyage fly on, and the click area shrinks to the strip. The tree has its
own key (T). Both persist. Josh's ask, 2026-09-11: still floating
through the void while reading email, the cockpit put away until
wanted.

## Principles

1. **Beautiful at idle.** Same rule as NERViewer.
2. **Real alpha, no glow pass.** Godot's glow writes no alpha and macOS
   drops it. Every halo in this project is drawn by hand, with alpha.
   HDR output is parked (2026-09-15): asking macOS for it forces the
   float 2D viewport, which blends in linear light, and every hairline
   here is tuned as an alpha over a dark ground in sRGB; a 16% line came
   out at 37% and the lattice turned from a whisper into a grid. The
   hooks stay in for when the light sources move into shaders (the tree
   in light): `Palette.headroom` and `Palette.emit`, and the void
   shader's `headroom` uniform, all identity while the viewport is
   8-bit. `tools/hdr_probe.tscn` reports the screen's headroom.
3. **One register.** Void, tree, rail and instruments are all hairlines
   and pale light on the same palette. Gold is reserved for what is live
   or frontmost. Nothing is chunky, nothing is saturated.
4. **The tree is the workspace.** Decided 2026-09-09: the trunk is the
   machine, one luminous node above the rail is the operating system
   (one node, never the litany of services), each branch is a running
   application with a Dock presence, each twig one of its windows. The
   frontmost app carries a gold bud; branches warm with the CPU they and
   their child processes burn; a branch grows in at launch and withers
   to a ghost at quit, so by evening the tree remembers the day (the
   last five apps that were open two minutes or more; briefer ones and
   older ghosts fade out whole, since 2026-10-01). Branch
   length grows with how long the app has been open. Since 2026-09-15
   each branch is a Line2D of its own on one shared shader
   (`shaders/bough.gdshader`): the shader draws the hairline, its depth
   softness, the heat halo and the sap, a bead of light walking root to
   bud only while the app burns CPU, faster and brighter the harder it
   works, so at rest the tree is still. Heat follows CPU with 1.5 s of
   inertia (the helper's samples are noisy; a halo shows it where a
   hairline hid it) and each bead is walked by the tree, never computed
   from the clock, so a change of pace never moves it. Twigs, buds and
   names are still drawn by hand on the crown above. Every branch is a
   node, addressable by name. The warp's surge runs through every bough
   as a bead of light, root to bud (see the plan's item 4).

## Layout

```
YggdrasilSystem/
  SPEC.md
  screenshots/               rendered by tools/shots.tscn; judged by eye
  helper/
    main.swift               yggapps: the workspace daemon (one file, no deps)
    build.sh                 swiftc -O -o ../game/bin/yggapps main.swift
  tools/
    build_app.sh             helper + export + bundle + re-sign -> dist/YggdrasilSystem.app
    launch_agent.sh          install|remove a LaunchAgent that starts it at login
    entitlements.plist       Apple Events automation, kept through the re-sign
    terminal_zen_profile.*   builds and imports the "Yggdrasil" Terminal profile
  dist/                      built app (gitignored)
  game/
    project.godot            4.7, Forward+, transparent, canvas_items/expand,
                             theme font fonts/ui.tres
    export_presets.cfg       macOS preset for tools/build_app.sh; carries the
                             NSAppleEventsUsageDescription zen needs
    fonts/the_one_ring.ttf   dingbat font: s,t,u,v are the Ring verse in Tengwar
                             (freeware, non-commercial; see the .txt beside it)
    fonts/ui.tres            Avenir Next Condensed (system), letterspaced: every
                             label in both apps, via the theme and Palette.FONT
    fonts/display.tres       its Ultra Light cut, for the clock's numerals
    bin/yggapps              built helper (build.sh makes it)
    autoload/palette.gd      "Palette": VOID colors, breath
    autoload/pace.gd         "Pace": the frame rate governor (see Cost at idle)
    autoload/register.gd     "Register": calm, caution or critical; instruments
                             propose {what, why}, one shows at a time (YGG-4,
                             docs/rally-bridge/03-instruments.md (d))
    autoload/workspace.gd    "Workspace": spawns yggapps, one App record per
                             application, alive or withered; scripted day
                             as the fallback
    scripts/osa.gd           Osa: AppleScript via files in user://
    scripts/paths.gd         Paths: files outside the pck (the sibling
                             NERViewer app, tools/) found from the editor
                             or an exported app alike
    shaders/void.gdshader    lattice x2, nodes, motes, radial/bottom mask
    scenes/main.tscn/.gd     window modes, prefs, passthrough, keys
    scenes/void/             void.tscn: the shader quad + tree.gd (live);
                             in rally mode the trunk is named as the
                             service, smaller than any team and never a
                             team's bare name (YGG-76: "marshal service")
                             + drive.gd (the gearbox of movements) and its
                             set pieces gate.gd, warp.gd, ether.gd, limb.gd,
                             debris.gd, station.gd, ship.gd; voyage.gd,
                             the autopilot
    scenes/hull/             hull.tscn: drawn rail (hairline + ruler ticks)
                             and column slots, dock(); sigil_block.tscn:
                             SigilBlock, a magic circle (no drawn name) with a
                             Content container in the middle. Its core sits on
                             the ring's centre by ink, not line box (YGG-59):
                             the content grows about the centre and moves until
                             its Labels' glyphs are centred (ink.gd); the dials
                             centre each row the same way and say what they
                             drew (core_box). tools/core_probe checks it to
                             1 px, by the model and, windowed, by the pixels.
                             Known quirk: windowed, a block draws 3-4 px up
                             and left of its get_global_rect(), rings and core
                             alike, so nothing should be placed by that rect;
                             core_probe measures against the drawn rings
    scenes/blocks/           instruments that go inside blocks: clock;
                             watchman.gd, the rally's watchman (YGG-7): the
                             queue on the arcs ring, the stall clock on the
                             outer ring, its proposals to the Register
    scenes/hull/nerviewer_dock.gd  measures the NERViewer sigil, writes the
                             dock file, launches NERViewer, cleans up
    scenes/hull/band.gd      the register's caution band (Eva's ledger device);
                             critical reddens the hull's frames and blinks it
    scenes/hull/detail_card.gd  the band's detail card (YGG-45): a click on the
                             band shows its item in full (an urgent inbox
                             item's ask, what it holds up, age, record) and
                             "Open in Rally" (`rally view --window --at
                             <route>`), run in a systemd scope of its own so
                             a cockpit restart never takes the viewer with it
                             (YGG-64); V opens the viewer's home the same
                             way, and says so when --window isn't there; the
                             cockpit only reads, and the card says where an
                             action is done. Esc, any key, a click outside or
                             the focus leaving closes it. In desktop mode the
                             band joins the click area only while it shows
                             an item
                             The band is for operator action items and
                             ship-level faults only (Josh, YGG-61): a team's
                             stall row stays on the tree, never the band
                             Every item can be dismissed (YGG-62): × on the
                             band or DISMISS on the card hides it until its
                             level, what, why or urgent seqs change, or it
                             clears and returns; kept by content in user
                             data across restarts. A dismissed critical
                             leaves a faint tick at the band's edge, no text
    scenes/hull/ledger_rail.gd the rail as the ledger while a rally runs
                             (YGG-8): a tick per record, verifies in cool,
                             the newest landing gold; the voyage's done /
                             total and %, with a hairline under it
                             that fills left to right (YGG-75; it was a
                             bracket over the rally's ticks)
    scenes/hull/inscription.gd  Inscription: the verse strips rasterized near
                             display size and laid along the middle ring as
                             textured quads (replaced the text ring 2026-09-09)
    tools/shots.tscn/.gd     headless render: void_live (real apps, if the
                             helper runs), void_ground, void_overlay
    tools/bench.tscn/.gd     idle-cost bench: windowed, prefs untouched,
                             prints % of one core at a chosen frame rate
    tools/profile.tscn/.gd   where the frame goes: the cockpit with a part
                             hidden or stopped, CPU and render items per frame
    tools/gearwalk.tscn/.gd  every gear walked, stills per phase and the
                             frame either side of each boundary (review)
    tools/band_card_probe.tscn/.gd the band's detail card: its content per
                             kind of item, the clicks and keys, the action,
                             and the band in the desktop click area
    tools/register_probe.tscn/.gd the register's rules, and shots of calm,
                             caution and critical in screenshots/register/
    tools/watchman_probe.tscn/.gd the watchman against the synthetic rally,
                             shots in screenshots/watchman/
    tools/ledger_probe.tscn/.gd the ledger rail against the synthetic rally
                             played fast, shots in screenshots/ledger/
    tools/failure_probe.tscn/.gd failure rendering against the synthetic
                             rally, shots in screenshots/failure/
    tools/voyage_sim.tscn/.gd eight hours of Voyage headless, grammar checked
```

Run: `/Applications/Godot.app/Contents/MacOS/Godot --path game`
Shots: `... --path game res://tools/shots.tscn`
Build: `tools/build_app.sh` (then `tools/launch_agent.sh install` to start
it at login; NERViewer has the same pair). The exported app finds the
helper beside its executable and NERViewer through `Paths.find_up`, so
the two repos only have to stay siblings.

Keys: B desktop mode, Z zen, H stow the HUD, T stow the tree, G garage
mode, W fake wallpaper (windowed), S screenshot, Q quit, number keys the drive's gears: 1-5 states, 6-0 and -, = sequences (see
Movement), backtick Voyage on or off, tilde its next movement.

## Movement

Decided 2026-09-10. The Suite is a game whose loop is using the computer,
and what the void lacked was travel: three layers crawling along one
diagonal at nearly the same rate, so no parallax, a periodic lattice the
eye cannot track, and no heading or cause. The 90s cockpits (Bebop's
gates, Outlaw Star's ether, Tenchi's tree-ships, Panzer Dragoon's ruins,
Homeworld's streaks) all keep the hull still and move a mid-ground past
it at a speed the background does not share.

Movement is an interactive cutscene the pilot shifts into: `Drive`
(scenes/void/drive.gd, a child of Void) is a gearbox on the number keys.
Boot is always gear 1; the gear is never saved. Nothing cuts: speed opens
like a throttle (half a second's worth per second; hyperspace and the
warp's stop harder) and the bow swings with inertia.

**Forward flight** (2026-09-10, on Josh's note that stars sliding
diagonally made no sense for a ship moving ahead; reference: the
Starfield screensaver). The drive's heading is the bow's bearing: it
places the vanishing point on an arc 120 px around the frame's center.
`Void` turns speed into depth per second (`SPEED_SCALE` 900: at cruise a
star crosses far to near in about 25 s, in hyperspace in two) and hands
the shader the vanishing point, depth travelled and a streak length in
depth. The shader's stars are six depth slices cycling from far to near,
each a jittered grid on the far plane projected through the vanishing
point: stars are born dim near the bow and run outward, near ones fast
and far ones slow, each trailing a streak toward where it was 0.8 s ago,
the head a round bead and the tail thinning to a point, keeping its
light until near the tip (0.4 s and a fading trail until Trev's playtest,
2026-09-10: cruise did not read as faster than
idle; the frame-change measure was 0.38 idle against 0.40 cruise, and is
0.38 against 0.50 now; Josh's note after: not uniform lines, so the
bead and the taper).
Parallax lives inside the field. The lattice is the far fabric: still at
constant heading, and it slides only when the bow swings (near layer
half the lean, far layer 0.15 in its rotated space). The set pieces share
the vanishing point: the gate and tunnel converge on it, ether ribbons
run from it outward in depth, ruins fly out in depth and grow.

Two kinds of gear, and the keyboard says which (layout decided
2026-09-10 when the project was greenlit in full; fold and slingshot
retired the same night on review, replaced, and two keys added): keys 1
to 5 are states, which hold until the next shift; keys 6 to 0, then
minus and equals, are sequences, which run their phases and settle by
themselves, into cruise unless the row says otherwise (0 is gear 10,
minus 11, equals 12). Any shift leaves a sequence at once and its set
piece dissolves over a second. Set pieces are drawn, in the tree's
perspective, beneath the tree.

| Gear | Movement | Built |
|---|---|---|
| 1 | Idle (state): a starry vista, very slow drift, the engine off. | 2026-09-10 |
| 2 | Cruise (state): clear parallax, speed 48 (36 until 2026-09-10), the stars trailing; opens up to 35% faster under a full core of workspace CPU. Opening from idle the engine catches: the drive lurches to 1.8 times cruise for 1.5 s, hard, then settles (1.4 for 2 s at first; Josh wanted a proper lurch), so pressing 2 is a moment. | 2026-09-10 |
| 3 | Ether (state, ether.gd): Outlaw Star's currents. Ten seeded hairline ribbons in the palette's cool color running the length of the flight from near the bow out past the rim. The current is continuous, never an object: a slow swell of light and the ribbon's own sway run inward toward the bow at one steady pace on screen (in 1/z, so nothing whips at the rim), the stream carrying the ship. Packets (dashes, some gold) were tried first and replaced the same day: a dash is a thing, a current is not, and gold is for what is live. | 2026-09-10 |
| 4 | Nebula (state, in the shader): the pale clouds every 90s series flew through, Outlaw Star's Grave of the Dragon among them. Cloud density from three octaves of value noise on three depth slices flown through like the stars, drawn as a faint haze in the cool color with hairline contours where the density steps (a weather chart of the void), the densest cores warmed toward alarm, the stars dimmed inside the cloud; a slow drift at 22. Eases in and out over 1.5 s. Ruins (Panzer Dragoon fragments flying out in depth) held this slot earlier on 2026-09-10 and were retired the same day: Josh liked the idea but not the state. | 2026-09-10 |
| 5 | Ring passage (state, in the shader + limb.gd): Cowboy Bebop's opening through Saturn's rings, Planetes' debris belts. The ship flies just above a flat plane of particles: a hairline horizon at the bow's height with a band of haze under it, and below it a jittered world grid (3-unit cells, a quarter filled) projected with a 900 px focal length from 12 units up, each particle streaking 0.15 s of motion toward the horizon; the plane runs 250 world units per unit of depth travelled, so it rushes under the ship at cruise. Thinner across the lower middle so the tree stays legible. The planet's limb, off the bow's high side: a dark disc that dims the stars, a hairline limb with bands of atmosphere inside and a haze line outside, still as a planet is. Speed 44. Eases in and out over 1.5 s. | 2026-09-10 |
| 6 | Gate (sequence, gate.gd): Bebop's astral gate far ahead grows for 9 s at constant depth speed (slow, then a rush). The ring holds the portal: a disc of deep blue (frame toward ground) with a luminous rim inside the ring and a soft halo outside, translucent far off and opaque well before the pass, so at the pass the whole frame is its blue; the tree and hull stay drawn over it. Hyperspace 12 s at 420 px/s is washed in the same blue, easing from full to a 0.35 tint over 1.5 s: rings cycling from far to near with gold beacons and the walls' rays converging on the far end, rings fading in only once wider than the clear middle; 5 s of thinning, the wash fading with it; cruise. The pace governor is asked for 60 fps throughout. **The destination** (YGG-34, M6): the bridge's gate for a rally's opening (RallyQueue, YGG-15) names the rally. The queue keeps the opening's name as `destination` and gives it with the gate it owes; when Voyage takes that gate, the bridge sets the plate. Joined mid-rally there's no gate and so no plate. Berthed, which is Josh's every morning after yesterday's close (D9), the opening is a departure and then the gate the queue still owes. Both carry the name, and the plate (scenes/void/plate.gd, YGG-35) is one plate throughout: it letters in at the cast, holds through the departure and the gate, and goes out with the gate's return. A departure with no gate after it holds the plate 6 s into the first leg, then lets it go over 5 s. Eva's lettering in the references is a hairline plate with corner brackets: a tag (DESTINATION · 0xC, plus · SIM for a scripted rally), the title in the display face (the name after its number, up to a colon), and a sub-line (the rest). Through a gate it letters in over the approach's first 1.2 s, holds through the transit and goes out with the return. An ordinary gate stays unlabelled. The chrono keeps "RALLY 0xC · T+…": a destination word would take it to 152 px (171 with SIM) against its 150 px. | 2026-09-10 |
| 7 | Warp (sequence, shader seam + warp.gd): Homeworld's hyperspace, seen from the bow. The drive stops over 4 s while a point ahead is opened: a gold point brightens at the vanishing point and five hairline rings converge on it from the frame's edge, each starting a little after the last and closing tighter (warp.gd). Then the jump, 3 s: new space blooms out of the point, the seam a ring of pale light growing from the vanishing point past the farthest corner with the new star field inside it (the shader hashes motes with a seed per side of the seam, measured from the point), while the drive spikes to 2400 for 1.2 s so the stars stretch into radial streaks toward the point, then falls dead still in the new field. The course is new (up to 45 degrees off) and the ship opens up to cruise over 3 s. The one movement that crosses the middle. Reworked 2026-09-10 on review: the first cut's plane of light wiping across the frame read as a scan, with no visible cause and nothing that jumped. | 2026-09-10 |
| 8 | Debris passage (sequence, debris.gd): Star Wars' asteroid field, Star Fox 64's Meteo, Outlaw Star's wrecks. Fragments come out of the vanishing point and stream past on every side: dark hairline polygons that hide the stars behind them, tumbling slowly, one lit facet each, a pool of 40 respawning far ahead as the phase's density allows, the middle kept clear. Over 5 s the first appear and the drive eases to 24; for 14 s the field is full and the bow weaves to thread it, a new lean of up to 25 degrees every 3 s or so, alternating sides, turning hard; over 5 s the field thins and the drive opens to cruise. Replaced the fold 2026-09-10 (the gate already had the portal). | 2026-09-10 |
| 9 | Ether squall (sequence, in ether.gd): Outlaw Star's currents turned rough. The ribbons come in and over 6 s darken, thicken and sway three and a half times as far with a faster shiver riding the sway, the flow quickening; for 12 s they thrash, hairline discharges arc between neighboring ribbons (dim, a third of a second each, never a flash), the bow is shoved up to 20 degrees off course every 2 s or so and fights back, and the drive surges and sags around ether's 60; over 6 s it clears. Settles into ether (gear 3), not cruise: the squall passes and the ship is in calm current. Replaced the slingshot 2026-09-10 (retired on review: nobody could tell what it was). | 2026-09-10 |
| 0 | Arrival (sequence, station.gd; key 0 is gear 10): Bebop's port approaches, the Nautilus coming home. A gold light on its own bearing, a little off course, resolves into a station over 7 s of sighting as the drive eases to 30; over 24 s of approach the bow bends onto the port's bearing and the drive eases to a crawl as the docking arm comes down to the bow; over 6 s of berth the ship stops dead and the port answers: the arm's five guide lights come up one by one, hub to cradle, then the cradle's pair. Structure: a hub with spokes, a turning dashed ring, an outer ring with dashes and four gold running lights, two long spars with windows, the arm and its cradle around the bow, kin to the hull's own instruments. Then the drive settles into idle, berthed: speed zero, the stars holding, no course corrections, the station ahead until the next shift. The only sequence that ends a voyage. Reworked 2026-09-10 on review: the first cut parked the station overhead with the stars still sliding. | 2026-09-10 |
| - | Departure (sequence, station.gd; the minus key is gear 11): the mirror of arrival, and the only sequence with a condition: it fires from a berth only (idle, berthed) and the key does nothing otherwise, since anything else would invent a port we were never at. Over 6 s of cast-off the port's lights go down, the cradle's pair first, then the guides cradle to hub; over 8 s under way the drive opens to a crawl and the station grows and slides up out of the frame, passed beneath (Bebop's leaving-port shot); over 6 s the stars streak up to cruise. | 2026-09-10 |
| = | The great ship (sequence, ship.gd; the equals key is gear 12): Bebop's colony liners, Yamato, Macross. A hull far bigger than ours overtakes from behind on a parallel course, below and to one side (chosen at random), so it enters from the corner close and huge, converging on the vanishing point as any parallel course must. Over 8 s its forward hull slides in; for 14 s it passes, gaining 0.3 depth a second, six deep, its stern clearing the frame's edge at the end; over 8 s it pulls ahead and dwindles into the point. A hairline silhouette in the tree's perspective: spine, keel and deck lines with ribs, a bridge tower, fins at the stern, windows on the breath, gold running lights bow and stern and on the tower, the engines' glow. Our course and speed never change; the middle is dimmed for it, not cut. The scale is the show. | 2026-09-10 |

### Voyage

Voyage is the autopilot (scenes/void/voyage.gd, a child of Void):
with it on, the ship works the gearbox itself in the grammar the
movements were built in, so the void travels all day with the keys
untouched. Proposed by Josh 2026-09-10, built the same night.

Backtick toggles it. Tilde ends the current movement now and lets Voyage
choose the next. Any gear key takes the helm: Voyage ends and the gear
runs; backtick resumes. Voyage does not survive a restart: boot is idle,
drifting, whatever was on before.

The grammar, with cruise as the spine:

- A leg is a state held for 6, 9 or 12 minutes, chosen per leg: cruise
  (weight 4), ether (3), nebula (2), ring (2), an idle drift (1). Never
  the same state twice running.
- Leaving a leg there is a 60 percent chance of a passage first: the
  gate (3), warp (2), debris (3), the great ship (2), never the same one
  twice running. Every passage lands in cruise, then the next leg.
- An ether leg has a 50 percent chance of a squall, decided when the leg
  begins and placed in its middle third. It clears back into ether and
  the leg carries on.
- After 45 to 90 minutes under way the next leg is a port call: arrival,
  2 to 3 minutes berthed, departure, then the clock resets.
- Course corrections from the frontmost app work as ever: Voyage steers
  the gearbox, not the bow.

In rally mode (docs/rally-bridge/04-journey.md) the rally is the voyage.
The bridge asks for movements with `request(gear, why)`, and they run
through Voyage's plan like its own: a request is refused while Voyage is
off (the pilot has the helm) or busy (it never cuts a sequence), and the
caller asks again. Gate, warp, squall and the port call are the rally's,
so Voyage never picks them; its passages are debris and the great ship,
and its legs lean on cruise (4) and ether (3), with nebula, ring and an
idle drift at 1 each. A requested gate or warp opens into a cruise leg. A
requested squall clears into ether and holds there until `release()`.
An arrival moors the ship: it stays berthed, through tilde and backtick,
until the rally asks for the departure. Rally mode off turns a mooring
into an ordinary berth and a hold into the next leg. `tools/voyage_sim`
checks all of this after its eight hours (YGG-11).

The rally's events wait their turn in a `RallyQueue`
(`rally/rally_queue.gd`, YGG-14), coalesced by kind, and the queue
gives at most one movement at a time, in priority order: the close, the
open, letting go of a hold, the onset of a need, a landing. Limits: a
warp at most once per 10 min, the landings between folded into the next
one; 2 min from the start of a gate, squall or warp to the next warp (the
squall, the operator's need, waits on nothing but its own limit); a squall once per need and at most once per 15 min; one gate and
one arrival per rally; nothing for a landing outside a rally, while the
operator is needed or while moored. A reconnect's backlog becomes at most
one movement. `tools/rally_queue_probe.tscn` checks it.

The bridge (`scenes/void/bridge.gd`, a child of Void beside Voyage,
YGG-15) is what rally mode switches on (main.gd `_start_rally`): it puts
Voyage in rally mode and on, feeds Rally's events and backlog into the
queue, and asks Voyage for the movement owed whenever Voyage is free. The
rally opening is the gate (cast off first from a berth); a cockpit started
mid-rally takes the first state line as the standing and opens a cruise
leg instead; a landing is a warp; the operator needed is the squall, then
ether held; the need cleared lets the hold go; the close is the arrival,
moored. It never shifts the drive itself. `tools/bridge_probe.tscn` plays
the synthetic `voyage` rally through it, from the start and mid-rally.

The crew sets the pace (D6, YGG-31): in rally mode the drive's cruise
throttle is the number of teams running a job (`Rally.running_count`,
`crew_changed`), a quarter for each, full at four (`Drive.CREW_FULL`),
not workspace CPU; `Drive.set_crew(-1)` hands it back when rally mode ends.
While Marshal or the service is failing, the crew is stale (Rally keeps the
last known `running`): the pace holds, and the first good read sets it.

The crew's quiet (YGG-32): with the rally open, no team running and no
activity (`Rally.last_activity`, a landing, a backlog of landings) for
`rest_after` (300 s; `-- --rest-after=N`), the ship rests: Voyage's
`rest`, idle with the engine off, not berthed, no stirs, so it costs what
the plain cockpit's drift costs. The first job (or a landing) wakes it into
cruise, the engine catching. It ranks below the close (the arrival, then
moored), the open and the operator's need (the squall, then the hold), and
a need let go into a quiet crew goes straight back to the rest. Tilde
leaves it alone. On stale data the ship neither enters nor leaves it. The
bridge probe and `tools/rally_sim.tscn` play the synthetic `voyage_day`
through it: gate at 5 s, rest at 50 s, awake at 75 s, arrival at 110 s.

The pilot's helm (YGG-20): a gear key turns Voyage off, and with it the
bridge's say; the bridge still listens, so the queue knows what the rally
is. When backtick hands the helm back, `RallyQueue.catch_up` keeps only
the one movement that matters most: the close, else the open, else a need
still standing (picked up again as a hold in ether, without a second
squall if its squall already blew: `Voyage.hold`), else one warp for all
the landings. The bridge probe checks all three.

Nothing is drawn for it. Every choice is printed with its reason
(`voyage: leg, ether for 9 min, squall at 4:12`), so the log shows it
think. If Voyage is switched on mid-sequence it waits for the settle;
otherwise the first leg begins two seconds in.

A change of frontmost app is a course correction: the bow leans up to
22 degrees off the default course by an angle that is the app's own, so
the same app always means the same course.

Reviewed 2026-09-15 under Godot 4.7.2 with two tools that now ship:
`tools/gearwalk.tscn` walks every gear windowed and saves a still every
few seconds of each phase plus the frame either side of every phase
boundary (every boundary differed by under 2 of 765; the gate's pass at
9 is the portal's soft rim moving at approach speed, checked by eye);
`tools/voyage_sim.tscn` runs eight hours of Voyage headless a second at
a time and checks the grammar (passages never twice running, port calls
between 45 and 90 minutes, squalls in ether legs' middle thirds). One
gap found and fixed: Voyage switched on in port used to shift straight
into a leg and the port vanished; it casts off first now.

Nothing in the shader may run on an accumulator it does not wrap
exactly. Found 2026-09-10 as a frame cut in the nebula: the clouds ran
on the stars' travel at 0.7 of its rate, so its wrap at 1.0 was not
theirs, and every cloud slice jumped 0.3 in depth at once (the frame
across the wrap differed 23 times more than an ordinary pair; after the
fix, the same). The clouds now have their own travel. The same fix
covered the engine's TIME, which rolls over hourly: every rhythm (the
stars' twinkle, the nebula's drift) now runs on a clock Void wraps on a
period they all divide (PULSE_BASE), and the ring plane wraps on a
multiple of its cell.

All six built 2026-09-10 under Josh's authorization of the full spec,
then rebuilt as forward flight the same evening, checked by stills from a
gear-walking probe, then judged by eye by Josh and reviewed; the review
rework (arrival, warp, the retired gears, the added keys) and Voyage
followed the same night. Idle-cost re-bench 2026-09-10 with the full
void (starfield, nebula, ring plane, seam): 24.6% windowed, 24.7% over
the desktop, both holding 30 fps; the same as before the starfield, so
the desktop app was rebuilt that night.

## Zen

Z. Three things happen, all undone by Z again or by quitting:

1. The Dock and the menu bar auto-hide (System Events, dock preferences;
   the prior values are kept in prefs and handed back).
2. Terminal dissolves: every tab, and the default and startup profile,
   switch to the "Yggdrasil" settings set — the user's default profile
   with a fully transparent background and no blur — so the text sits on
   the void. `tools/terminal_zen_profile.sh` builds and imports that
   profile (Swift patches the archived NSColor's alpha; `open` imports
   the .terminal file); the cockpit runs it if the profile is missing.
   Terminal's title bar cannot be scripted away, so the cockpit covers
   it: scenes/void/cover.gd, drawn under the void, paints the wallpaper
   (read via System Events, aspect-fill mapped; sips converts formats
   Godot cannot load) back over the top 28 points of every Terminal
   window and a thin band (4pt outside, 3pt inside) down both sides and
   along the bottom, which hides the window's hairline border. The strips
   are still Terminal's to click and drag.
3. Over the desktop, every other on-screen window gets a hairline frame
   with corner brackets and its app's name, gold for the frontmost app
   (scenes/void/frames.gd, from the `rects` the helper reports in screen
   points; Terminal and NERViewer are exempt).

One Space, one screen, for now.

The profile handed back when zen ends is never "Yggdrasil" itself: if
that is what Terminal reports when zen begins (a restart with zen on),
the earlier answer stands, or failing that "Basic". Found 2026-09-09
after a restart had saved "Yggdrasil" as the profile to restore.

## Cost at idle

Measured 2026-09-09 on the M2, windowed 1440x900 with the live
workspace (`tools/bench.tscn`, the % of one core the cockpit's process
used over 20 s):

| frame rate | Forward+ | Mobile | Compatibility |
|---|---|---|---|
| 12 | 11% | | |
| 30 | 21% | 22% | 22% |
| 60 | 37% | | |

Re-measured 2026-09-10 with the full void (starfield, nebula, ring
plane, warp seam) at 30: 24.6% windowed, 24.7% over the desktop.

Linear in the frame rate, indifferent to the renderer, so Forward+ stays. Over the desktop (the screen-sized,
always-on-top window) the same frame costs about the same: 24% desktop,
21% desktop without per-pixel alpha, 23% windowed, in one later run at
12 fps. The absolute numbers drift with the machine's power state (that
later run was on a low battery and read twice the first one for the
same work), so compare within one session, never across the table. Before this the cockpit held 60 fps
whenever zen was on and 30 otherwise, and over the desktop it and the
docked NERViewer each took about 40% of a core with WindowServer
another 16% behind them, on battery.

Where the cost lived, found 2026-09-15 with `tools/profile.tscn` (which
runs the cockpit with one part hidden or stopped and reports the process's
CPU and the render items per frame): not in the void's shader, which is
GPU work and costs the process nothing measurable, but in redrawing. The
sigil rings turned and breathed by rebuilding every antialiased stroke of
every glyph, tick and arc thirty times a second, and the tree's crown
reshaped its eight names every frame; one antialiased line is 18 render
items, so a frame carried four thousand. Rendering the void at half
resolution was tried first and saved nothing. Now each ring is a node
drawn once per layout and turned by its rotation, the breath is a
modulate, the rail likewise, and the crown redraws only when a tip has
moved a third of a pixel or an app's heat, focus, life or twigs changed.
Same real workspace, same session, windowed at 30: 30% before, 24% with
the rings static, 20% with the crown cached; an empty frame is 6%. The
picture is unchanged (stills differ on under 1% of pixels, all star
drift), and Josh found the rings clearer than before.

Two more tries the same day, measured back to back in one session:
the tree now rebuilds its geometry (curves, projection, order) only when
a branch's angles, growth or length have moved, and sets only heat, sap
and the breath each frame: 19.5% to 16%. Rendering each ring once to a
texture at twice the size and turning a sprite cut the render items to
a thousand and the process to 12%, but bilinear filtering mixes
transparent black into the hairlines (straight alpha) and the
inscription went faint, so it was dropped; two-point polylines in place
of antialiased lines cut the items the same way and cost two points
more, so they were dropped too. What is left above the 6% floor is the
static render of the hull's strokes and the frame loop's own work.

`Pace` (autoload) owns `Engine.max_fps`. At rest it is 30, and 30 is
the floor: a 12 fps rest was tried on 2026-09-10 and read as harsh, so
below 30 the rate is not a lever for cost. What Pace manages is the
excursion above it: the zen paint asks for 60 with `Pace.stir(seconds)`
whenever the helper reports a window rect changed, for 0.75 s, so a
drag stays locked and a still desktop never pays for 60. Minimized
drops to 3. The saving against the first build is that 60 is no longer
held for as long as zen is on.

Rally mode (YGG-22), measured 2026-12-15 on Murph (5900X, RTX A4000,
Linux), windowed at 30 with the live workspace, three rounds of 30 s
each, alternated in one session (`tools/bench.tscn -- --seconds 30`,
with `--voyage`, `--rally-scripted calm` or `--rally`). On Linux the
bench now reads its CPU from /proc at 1/100 s: procps' `ps` prints whole
seconds, so a 20 s run could only say 0, 5 or 10%.

| | out of rally mode | rally mode, synthetic calm | rally mode, live |
|---|---|---|---|
| at rest | 5.9, 5.6, 5.4 (mean 5.6%) | 7.3, 6.3, 6.6 (mean 6.7%) | 6.2% (one run) |
| Voyage flying | 9.3, 7.2, 9.0 (mean 8.5%) | 6.5, 7.8, 6.7 (mean 7.0%) | 8.3% (one run) |

At rest rally mode costs about a point of a core: the crown's second
lines (redrawn once a minute, as the signature carries them) and a
synthetic state line every 2 s, where the live feed sends one every 10
to 30 s, so the synthetic is the pessimistic case. Under Voyage the
movements' own swing between runs (two points) is larger than rally
mode's cost, and the means fall the wrong way round: no difference can
be read there. The yggrally helper, a process of its own and not in
these numbers, used under one clock tick in 60 s, its children
included (below 0.02%).

With the journey (M5, YGG-11/14/15/20/27) on main, benched again
2026-12-16 at 1339bb3 (YGG-37), same machine, method and rounds, the
load average logged before each run (0.6 to 1.3). yggapps got no
answer from KWin that afternoon, so the tree had no apps in any run
(apps=0, against 4 in the table above): the columns compare with each
other, not with that table. `--rally-scripted voyage` is new: the
synthetic rally whose events fly the ship through the bridge.

| | out of rally mode | rally mode, synthetic calm | rally mode, synthetic voyage | rally mode, live |
|---|---|---|---|---|
| at rest | 5.8, 5.2, 5.2 (mean 5.4%) | 7.8, 7.1, 7.2 (mean 7.4%) | 12.8, 13.7, 13.7 (mean 13.4%) | 7.5% (one run) |
| Voyage flying | 5.2, 6.2, 5.1 (mean 5.5%) | 7.3, 7.9, 7.1 (mean 7.4%) | | 7.5% (one run) |

Plain and calm agree with the first bench: rally mode at rest is a
point and a half or two of a core, with the queue and the bridge
added. The voyage scenario is the cost of the journey: it held 58 fps
for the whole 30 s in every round, as gate, debris, squall and the
warp's sweep each `Pace.stir(0.5)` every frame they run, and the
scenario's events keep one movement or another going: twice the frame
rate, a little under twice calm's cost. A live rally only pays that
while its events keep the ship moving.
Voyage flying out of rally mode came in three points under the first
bench, with nothing in the tree; that difference is not rally mode's.

The voyage loop's rest (YGG-32), benched 2026-12-16 at 0a8e28f
(YGG-38): `--rally-scripted voyage_day --rest-after=15`, where every
team goes idle at 35 s and the ship rests from about 50 s to 76 s. The
bench's new `--warmup 52 --seconds 22` measures that stretch, and the
runs it is set beside measure the same stretch of their own runs.
Every voyage_day run reported Voyage resting at both ends. Three
rounds, load 0.3 to 1.4, apps=0 again.

| out of rally mode | out of rally mode, Voyage flying | rally mode, synthetic calm | rally mode, voyage_day at rest |
|---|---|---|---|
| 5.0, 5.1, 4.8 (mean 5.0%) | 5.4, 8.9, 8.1 (mean 7.5%) | 7.3, 6.9, 6.5 (mean 6.9%) | 7.2, 7.3, 6.6 (mean 7.0%) |

At rest the ship costs what rally mode costs with nothing moving
(calm): 30 fps held, no movement stirring Pace. It is under Voyage
flying out of rally mode, and two points over the plain cockpit, the
same two points rally mode's crown, queue and bridge cost at calm. The
rest itself adds nothing that can be read.

Where rally mode's points at rest go (YGG-40), 2026-12-16 at 23793fb:
rally mode on synthetic calm with the live workspace (4 apps), one part
switched off at a time (process stopped and hidden), 20 s a run, three
rounds, load 0.3 to 0.9. Plain 5.3%, rally mode 6.9%, so 1.6 points,
and the canvas doubles from 3,990 render objects a frame to 8,140.

| switched off | % of one core (mean) | render objects |
|---|---|---|
| nothing (rally mode) | 6.9 | 8,141 |
| the watchman and lamplighter discs | 6.1 (main.gd's process off too, where both read 7.3) | 5,199 |
| the Rally feed (its process) | 6.5 | 8,143 |
| the tree back on Workspace | 6.5 | 8,191 |
| the ledger rail | 6.8 | 6,303 |
| the band, the bridge or the Register | 6.8 to 7.0 | 8,141 |

The two rally discs are most of it: about 1.2 points and 2,900 render
objects, each disc some 1,400 to 1,600 (its rings and inscription, as
every SigilBlock's). Hiding them needs main.gd's process off as well,
or its stow fade shows them again each frame. The feed and the tree's
crown are the other half point. The ledger rail holds 1,800 objects but
no CPU that can be read; drawing its ticks as one multiline per kind
changed neither number, so its objects are not the ticks, and it was
left as it is. The band, the bridge and the Register are within noise.
No cheap fix: the discs cost what the hull's other discs cost, and the
cheaper ways to draw a ring (a texture, two-point polylines) were
tried and dropped in September.

## The workspace helper

`yggapps` prints one JSON line per interval (2 s): `{"t", "interval",
"apps": [{"id", "name", "pid", "launched", "windows", "visible", "cpu",
"active", "hidden", "self"}]}`. Apps are `NSWorkspace.runningApplications`
with activation policy regular, so background services never appear.
Windows come from `CGWindowListCopyWindowInfo` with option-all (every
Space, minimized included), normal layer, at least 40px, alpha above
zero; `visible` counts the on-screen ones. No permission is needed for
counts; titles would need Screen Recording and are not read. `cpu` is a
fraction of one core over the last interval for the app and every
process descended from it (Chrome's renderers, Godot's games), from
`proc_pid_rusage` with the mach timebase applied (rusage clocks are not
nanoseconds on Apple silicon). `self` marks the app that spawned the
helper; the art layer hides it. A second timer polls on-screen window
rects at 60 Hz and prints `{"win": {"<pid>": [[x,y,w,h]]}}` only when
something moved, so the zen paint stays locked to a dragged window; the
cockpit runs at 60 fps in zen for the same reason.

On Linux the helper's KWin script is run only under an id no other
script has (YGG-41). KWin 6.8 numbers a loaded script by its place in
the count, so after an unload out of order a new script can be handed
the id of one still loaded: run() on `/Scripting/Script<id>` then starts
that other script and ours never starts. That emptied Josh's tree on
2026-12-16, and the close in tools/launch_agent.sh would have run his
Script4. The paths are read before each load; an id that already had
one is unloaded and pushed past with a filler, a script never run,
until it comes back fresh (8 tries), and the fillers go once ours runs.
`Scripting.start()` is never called: it starts every stuck script on the
desk, other programs' too. desk.gd's `_kwin_run` and the close do the
same. The helper then waits 5 s for its script's first Update: silence
unloads and runs it once more, and a second silence, or no fresh id,
prints `{"fault": why}` and exits. Workspace puts that on the caution
band ("the tree has no apps"), and `{"kwin": "answered"}` from the next
helper clears it. `helper/kwin_id_check.py` and
`tools/kwin_run_probe.tscn` reproduce the collision with throwaway
scripts and check the fix; neither runs anything that is not its own.

## The rally feed

The rally bridge (docs/rally-bridge/) reads a running rally through one
autoload, `Rally` (`autoload/rally.gd`, YGG-1), the way the tree reads
the desktop through `Workspace`. It owns one `RallySource`
(`rally/rally_source.gd`): the yggrally helper (YGG-6: `helper/yggrally.py`, read through `rally/rally_helper.gd`), or a scripted
`SyntheticRallySource` (`rally/rally_synthetic.gd`, YGG-2). It is inert
until the rally mode calls `use_synthetic(scenario)` or `use_source()`,
so a cockpit out of rally mode pays nothing. Read-only throughout.

**For the tree**, the same four names Workspace gives: `apps` (one
`Rally.Team` per team, a `Workspace.App` with the rally's facts beside),
`alive_apps()`, `source_name` and `clock`. A team fills App's fields as
follows: `id` and `name` are the team. `launched` is its claim's start.
`windows` is its sessions on the roster, and `visible` the working ones.
`cpu` is heat: 0.8 while a job runs, else fading over the stall window
since its last record. `active` marks the newest record. `hidden` means
it's resting, and `alive` that it's in the open rally. Beside those:
`story`, `part`, `claim_since`, `last_record`, `running`, `resting`,
`stall`, `wake`, `activity`, `succeeds` and `session_names`. A session
restarted under a new nickname arrives as its own team, with `succeeds`
naming the one it restarts, as the ledger confirms it (RAL-110). Rally
doesn't re-key it: the tree maps it onto its predecessor's branch, and
the predecessor withers in the same read. `source_name` is `rally` (helper,
service up), `scripted` (synthetic, service up) or `none`. `none` means
no source is running, the service is down, or the source failed or went
silent for six intervals. Under `none`, every team withers to a ghost at
one loss time and revives in place on the first good read, as
Workspace's apps do. With Marshal down and the service up, the name
holds and the session facts keep their last value. A team withers for
good only when a good read no longer lists it.

**No roster reader** (YGG-42). The helper tries the roster readers in
order: `rally roster` (RAL-207, YGG-58), then `marshal-shim roster` as
the fallback. The lamplighter's standalone `marshal-roster`, a
0.60.2-era reader, is retired (YGG-80). When none runs, because each is
missing or doesn't know the command, Marshal is down with `no_reader`:
`Rally.no_reader()`, and the watchman raises a caution, "no roster
reader", with the helper's reason. It never raises "marshal unreachable",
since nothing has asked the daemon. Only a reader that runs and gets no
roster is unreachable, which is critical, and its reason is the first
reader that ran's, never a fallback's after it.

The readers run without `XDG_CONFIG_HOME` (YGG-80), so they find the
daemon's address, certificate pin and local token in `~/.config/marshal`,
as the helper finds Rally's pairing in `~/.config/rally`. A cockpit
started with a scratch config dir (for Godot, or NERViewer's dock) still
reads the real Marshal; under TLS a scratch dir would have no pin or
token, and the cockpit would show Marshal down while plain mode worked.

**The crew's pace** (YGG-33, M6 "the voyage loop"). The drive reads two
numbers and one signal. `running_count()` is how many teams run a job
now. It counts the teams in the rally's picture that aren't resting: those
`alive`, or `held` in the frozen tree, so a lost feed holds its count.
`last_activity()` is the newest activity across those teams, in unix
seconds. It is now while any runs; otherwise it is the latest of each
team's `last_ran` (when it was last seen running) and `last_record`; 0 if
none. `crew_changed(running)` fires only when the count changes, and
`stop()` sends 0. A team's `last_ran` only moves forward, and it outlasts
a helper respawn. While Marshal is down the helper leaves `running` out,
and Rally holds each team's last known value rather than read it as idle.

**For the instruments**, `state` holds the last good value of each
section, as the feed sent it. `up(section)`, `reason(section)` and
`age(section)` say whether its source is up, why not, and how long ago
it was read. Signals: `changed`, `source_changed`, `failed(reason)` (the
source itself gone), `stalled(reason)` (silent), `records_added(list)`
for the ticker (`records` keeps the last 32), `event(kind, data)` and
`backlog(data)` for the journey.

**The lines.** One JSON object per line, each with `t` (unix seconds)
and `kind`. Times inside are unix ms. A missing field means not read,
never zero. Agent-written text (names, stories) is drawn only as plain
text.

    {"kind":"state", "interval":30,
     "service":{"up":true, "commit", "read_at_ms"} | {"up":false, "reason", "since_ms"},
     "rally":{"open", "name", "projects", "opened_at_ms",         # only with the service up,
              "voyage"?:{"done", "open", "total", "pct", "since_seq", "complete"},
              "legs"?:[{"leg", "title"}]}
           | {"open":false, "last"?:{"name", "closed_at_ms"}},
     "ledger":{"head"},                                            # as are the rest of
     "roadmaps":[{"prefix", "done", "total", "cleared"}],          # these, to "teams"
     "waiting":{"count", "rows":[{"story", "part"?, "team", "age_ms", "read_commit"?}]},
     "inbox":{"open", "urgent"},
     "stalls":{"window_ms", "window_from", "rows":[{"team", "row"}]},
     "teams":[{"name", "story"?, "story_title"?, "leg"?, "part"?, "claim_since_ms"?, "first_record_ms",
               "last_record_ms", "running"?, "last_ran_ms"?, "resting", "stall", "succeeds"?,
               "session"?:{"count", "working", "wake", "activity", "names", "status"?, "status_at_ms"?,
                           "deaf_s"?},
               "effort"?:{"active_frac", "last_activity_ms"?, "cpu"?, "cpu_at_ms"?, "stuck_since_ms"?,
                          "newest_child_ms"?, "oldest_child_ms"?,
                          "bounded"?:{"limit_s", "ends_ms", "inside", "what"?}}}],
     "deaf"?:[{"nickname", "machine", "deaf_s"}],                  # YGG-82, not drawn yet
     "crew_idle"?:{"since_ms"},                                    # YGG-82, not drawn yet
     "marshal":{"up":true, "sessions", "read_at_ms"} | {"up":false, "reason", "since_ms", "no_reader"?},
     "lamplighter":{"up", "reason"?, "read_at_ms", "interval", "on_watch", "reporter":{"commit"?, "sha256"},
                    "daemons":[{"name", "up", "reason"?, "note"?}], "lit",
                    "tmp":{"used", "total", "used_frac"}, "disk":{"used", "total", "used_frac"}}}
    {"kind":"records", "after":N, "records":[{"seq", "at_ms", "change", "story", "team", "commit"?}]}
    {"kind":"events", "events":[{"kind":"rally_opened"|"rally_closed"|"landed"|"need_set"|"need_cleared", "seq", ...}]}
    {"kind":"events", "backlog":true, "from", "to", "counts":{"landed", "rally_opened", "rally_closed"},
     "latest":{"landed":{"story", "commit"}}, "need":{"was", "now"}, "truncated"?:true}

A team's `session` is missing while Marshal is down. Its `story` and
claim are missing while it holds no claim.

The open rally's `legs` (RAL-212, YGG-72) are the goals its work serves,
in the rally's order, missing while it has none. A claimed team's
`story_title` is its story's title, from the story's `new_story` record
(read once per story from `/v1/stories/<id>` and kept); it is missing for
a story only readied, or while that read fails. Its `leg` is the leg its
story serves, as the story's newest `story_leg` record says, missing for
none. In rally mode a pointer on a branch shows that title, one line,
beside the pointer and over no caption; nothing else is said, and only
while asked.

A team's `status` (YGG-79) is the newest Marshal status (`set_status`)
among its sessions, and `status_at_ms` when the daemon stamped it
(`recorded.current_task_at`, Marshal MAR-118), missing when the daemon
gave no time; a dated status wins over an undated one. The hover line
carries it after the title: `TITLE  ·  STATUS, AGE`, the status cut to 40
characters, no age without a time. A team holding a claim whose status
is older than 30 min gets a mark and no words: a dim dot past its second
line's outer end, and that line a step dimmer. A status with no time is
never called stale. A claim with no session keeps its caution instead.
`tools/stale_status_probe.tscn` checks it on the synthetic `stale_status`
rally; stills in `docs/stills/YGG-79/`.

**The lamplighter's report** (YGG-16, agreed with sparkling-pronghorn).
The lamplighter runs `helper/lamplighter_health.py --every 60 --on-watch
<name>`, from a commit of main it has read. It is a plain process for now:
no unit gets installed without Josh. Every interval it writes
~/.local/state/lamplighter/health.json atomically. It is read-only and
rootless. It covers:
- the units a rally needs: rally.service (system), and marshal-daemon,
  marshal-postgres, ci-local and the docked NERViewer (user). A unit
  that can't be read is reported down with its state, never left out;
- the digest, by its pidfile;
- the rally viewer, by a TCP connect to 127.0.0.1:7300 (its 401 before
  sign-in still counts as up);
- /tmp and / usage;
- `reporter`, the script's own commit and hash, so a stale reporter shows.

yggrally reads that file (or `--lamplighter FILE`) into the state line's
`lamplighter` section: one daemon per unit, then digest and viewer, with
`lit` counting those up. A report older than three of its own intervals
is `up: false`, "the lamplighter's report is N min old". A lamplighter
gone quiet is a stall in its own right, so the disc says so.

A lit lamp can carry a one-word `note` (YGG-85). The backups lamp's is
"partial" when the restore check left a proof out on purpose (RAL-257's
`skipped`); which proofs, and why, stay in the report's `restore.skipped`
for a hover or the lamplighter to read. The disc gives it one line per
noted lamp, after the dark ones: "BACKUPS · PARTIAL". It raises nothing
in the Register. With production defaults nothing is skipped, so the line
shows only when someone has set a proof to `none` (EXPECT_LEDGER=none,
MARSHAL_DB=none) or emptied RALLY_BACKUP_DIR. A proof left out by no
one's choice fails the restore check, so its lamp is dark like any
failure.

**Events and the backlog** (YGG-13):
- `rally_opened` and `rally_closed` come from `open_rally` and
  `close_rally` records.
- `landed` comes from a `merge` record. A landing not recorded with
  `rally merge` isn't seen.
- `need_set` and `need_cleared` come from the count of the operator's
  URGENT inbox items crossing 0. Open items alone, such as old questions,
  don't mean the operator is needed now (issue 1.8). This matches the
  watchman's sigil. The first read is a baseline and sends nothing.

A gap in the feed (the service unreachable, or a respawn, which the
cockpit starts with `--after <the last head it saw>`) never comes as
events one by one. The missed records still reach the ticker. Then ONE
backlog line follows, with the gap's seqs (`from`, `to`), counts of each
kind of event, the latest landing, and the inbox's need before and after.
`was` is null after a respawn, which can't know it. `truncated` means
the gap was longer than one probe pages through (1,000 records).

**The stall window** adapts (Josh, 2026-12-15). It's the mean of the
last 20 gaps between consecutive records by one team on one story of the
open rally, clamped to 15–60 min, and 30 min until 5 such gaps exist.
`rally stalls` is given it as `--quiet-after`, and the state line's
`stalls.window_ms` and `window_from` ("mean of n gaps" or "default") say
what was used.

**The helper** (`helper/yggrally.py`, installed as `bin/yggrally` by
`helper/build.sh`, whose smoke test is `--once`) is Python's standard
library on both OSes. It reads with the viewer's read-only pairing
(`~/.config/rally/viewer.json`). It makes GET requests to the service's
`/v1` routes over TLS pinned to the pairing's fingerprint, and sends the
token only once the certificate matches. It never touches the viewer's
`/api/status` or `/api/tick`. Its reads:
- `/v1/export?after=<head>` every 10 s, sending new records at once.
- A full state line every 30 s, or as soon as the head moves.
- The roster every 30 s, from the first `<command> roster` that prints
  one (`--roster`, default `rally,marshal-shim`).
- The effort signal (YGG-70), on each roster read, for the sap (YGG-66
  draws it): `active_frac` is the share of the roster reads in the
  trailing 5 min in which the team's newest `declared.last_activity_at`
  moved. That clock moves with each of a session's tool calls and has no
  keepalive (measured 12-16: idle sessions didn't move in 5 min), so one
  long command reads as cold, and `cpu` covers it. `last_activity_ms` is
  that newest. `cpu` is the team's sessions' process trees on this host
  in cores (helper/proc_cpu.py, the lamplighter's: the session's own
  cgroup when it has one, else its tree in /proc), summed over those
  read, with `cpu_at_ms` when (epoch ms, as the roster's at_ms); it's left out, never 0, on a first
  read, a reused pid, a failed read, or a session on another machine.
  `effort` is absent with `session`: no roster read, or no session.
  `stuck_since_ms` (YGG-71) is the one stuck rule, read by both the
  watchman's disc and the sap's bud: present, as the team's last
  activity, while it holds a claim, isn't resting, isn't parked in a
  Marshal wait (any session `recorded.waiting` or wake "waiting": it's
  waiting on someone, YGG-73), has had no activity for 5+ min, and its
  CPU is known and under 0.2 cores (unknown CPU isn't stuck: a long
  command and a hang look the same without it).
  The disc's last line names the longest-stuck team, "STUCK STEELY-RIDGE",
  or nothing; it replaced QUIETEST. It gives no age (YGG-73): the tree's
  line already gives that team one, from the ledger (since its last
  record, beside a stall reason) or its claim, and a tool-use age beside
  it would be a second clock. The disc's outer ring reads the
  same rule: calm with nobody stuck, else that team's time stuck over
  the stall window, warm at its end. The cpu time field is
  `cpu_at_ms` (was `cpu_read_ms`: it's when, not how long).
  proc_cpu.py ships beside yggrally (build.sh, build_app.sh).
- **Present, not yet drawn** (YGG-82): the data for four cockpit states
  proposed to Josh on 12-18 (crew idle, quiet job, waiting on CI, deaf;
  mocks in docs/proposals/). The feed carries them so that each is a
  drawing change alone the day he says yes; nothing reads them today.
  - `effort.newest_child_ms` and `oldest_child_ms`: when the newest and
    oldest process under the team's agents started (epoch ms), from
    proc_cpu's /proc scan on this host. The session's marshal-shim, and
    what runs under it, is left out. Missing with nothing running, or
    off this host. A new process within minutes is a quiet job; the
    newest 15+ min old is a hang.
  - `effort.bounded`: a `timeout N ...` among them, its limit, when it
    ends, whether it's still `inside` it, and `what` when it bounds
    `rally wait-green` or `gh pr checks` (waiting on CI). A team inside
    a bounded wait isn't stuck; past its end, the stuck rule applies
    again.
  - `session.deaf_s`: how long every session of the team has been deaf:
    connected, not parked in a Marshal wait, and either idle with no wake
    path (wake "none", or "unreachable", MAR-114) for 10+ min, or
    declaring busy with no activity for 30+ min (a frozen turn). Seconds
    since its last activity. An ended session is off the roster, so
    never deaf.
  - `deaf`: the deaf sessions on no team in the picture (a1's, holding
    nothing), longest first, for a line under the watchman disc.
  - `crew_idle.since_ms`: present while every team in the picture that
    isn't resting has sessions, none working, no job running, and no
    urgent operator need, for 10+ min since the newest activity among
    them, which `since_ms` is. A Marshal wait counts as idle. Missing
    when it can't be told (no roster read, or no team).
- **Present, not yet drawn** (YGG-84): Marshal MAR-165's usage limit.
  A session whose last turn ended on its usage limit, and that hasn't
  run since, has wake "limited" and `recorded.usage_limited` {`since`,
  `until`} on the roster (`until` is the reset, null when unknown). A
  daemon from before MAR-165 says neither, and the feed reads as before.
  How it's drawn is Josh's: see docs/proposals/usage-limited.md.
  - `session.usage_limited` {`since_ms`, `until_ms`}: while every
    session of the team is limited; the earliest of each that's known,
    either left out when none is. A limited session isn't deaf, and a
    limited team isn't stuck: it can't run until the reset or a
    keypress.
  - `usage_limited` {`teams`, `all`, `until_ms`}: while any team in the
    picture is limited. `teams` names them; `all` is true when every team
    that isn't resting and has a session on the roster is limited (the
    answer to "why is nothing moving"); `until_ms` is the earliest
    known reset among them, left out when none is known.
- `rally stalls` every 60 s, after the state line so that it never
  delays one.
- Roadmap progress (verified over all stories of each prefix, `-0`
  aside) every 5 min. It's the dashboard's lifetime count: the hull
  doesn't draw it.
- The voyage (YGG-65), every state read: the open rally's own stories,
  replayed from the ledger from its open-rally record (`seq` in
  /v1/rallies) on, read on from where the last read stopped. A story of
  the rally's projects (`-0` aside) with a lifecycle record since then
  counts by its latest: done once verified, open while claimed,
  submitted or sent back; one only reserved, or released, isn't counted
  (a merge or an evidence check moves nothing). `pct` is done over done
  + open as it stands, floored, so a new claim lowers it (YGG-69). The rail's
  right end draws "VOYAGE 0xE · 24 / 26 · 92%", "VOYAGE 0xE · 0%" for a
  fresh rally with no stories yet, and in berth the last rally
  (`rally.last`, the newest closed one) at "VOYAGE 0xD · 100%": closing
  is arrival, whatever was left open. "…" follows while the replay
  hasn't reached the head. `yggrally --voyage` prints
  the tally with the service's own state of each story beside it;
  tools/voyage_probe checks one by the other on the real ledger and
  then the rail's text, once the built helper (helper/build.sh) has
  given its own reading of that rally; without the helper it says so
  (YGG-78).

Upstream `marshal-shim` 0.60 has no `roster`, and Rally reads Marshal
itself (RAL-199) without printing it. Until one of them prints a roster,
the live feed reports Marshal down with that reason, and teams carry no
`session`. The helper leaves between any two steps once its parent has
gone or its stdout has closed. `HelperRallySource` respawns it 2 s apart and doubling, five
times. `Rally.use_helper()` starts it. `helper/test_yggrally.py` runs it
against a fake pinned service, and `tools/rally_helper_probe.tscn` runs
it end to end.

**The scenarios** (`SyntheticRallySource.SCENARIOS`) play the mockup's
rally 0xC, with a state line every 2 s and a record every 7 s:
- `calm`: sleek-moth parks at 8 s, and landings are records whose kind
  is merge.
- `caution`: vibrant-gull drops its claim and stalls from 15 s, and the
  operator is needed from 25 s to 55 s.
- `service_down`: the service is unreachable from 15 s to 45 s. It comes
  back with the missed records and one backlog line.
- `marshal_down`: the roster can't be read from 15 s to 45 s.
- `voyage`: the rally opens at 5 s, the operator is needed from 30 s to
  40 s, and the rally closes at 80 s.
- `restart`: at 20 s steely-ridge's session restarts as keen-ridge, which
  succeeds it and keeps its claim.
- `helper_dies`: the helper itself exits at 15 s. It sends `failed` once
  ("the rally helper exited; restarting it in 2 s"), then no lines at all
  until 45 s, as a dead helper says nothing. Then it comes back as a
  respawn with `--after` would: a state line, the missed records and one
  backlog line whose `need.was` is null.
- `voyage_day`: Josh's demo of the voyage loop (YGG-33). The rally opens
  at 5 s and all four teams run. At 35 s every team goes idle: no jobs, no
  records, their sessions idle. At 75 s deft-pelican alone resumes, until
  100 s. The rally closes at 110 s. The idle stretch is 40 s, so the
  drive's idle window must be shorter for the demo, or the scenario must
  run at a `speed` above 1.

**Failure** (YGG-19, 01-data-feed.md). A section whose source has been
down more than two intervals is `failing(section)`: the instrument that
reads it gets rabbits, its last known values dim to the ghost register and
say "AS OF 14:33", and the watchman proposes it to the Register. A blip
shorter than that shows nothing. `down_for(section)` dates the outage from
the line's `since_ms` where it has one. When the feed itself is the fault
(the helper missing, exited or silent), `hull_reason` gives only "the
rally feed is lost"; the full reason is `feed_fault()`, on the help card.

**The frozen tree** (YGG-30; Eva's NO SIGNAL freezes on the last frame, it
doesn't go blank). When the teams are lost, `Rally.frozen` is set and the
teams alive at that moment are `held`. They still read as withered
(`alive` false; the contract is unchanged). The tree keeps them as they
were: the same branches in their places, grown as they were, twigs, buds
and names. Nothing grows, turns, flows or breathes. During the grace they
are whole; once `failing("service")`, they and their buds dim to
`FROZEN` (0.45), the ghost register's level. That level was chosen from
stills over Josh's real ground, the Plasma colour (0,2,4), where 0.3 lost
the names. There are no second lines, since their times would run on. The
first good read thaws it; `stop()` ends it. This holds in every window
mode: desktop and zen change the desk's own chrome and never hide the
cockpit (lucid-stag, YGG-30).

`seek(t)` jumps to a moment (into helper_dies' death, it sends `failed`
and no state). `tools/rally_probe.tscn` checks the whole
contract headless against every scenario and exits 1 on any failure.

## Plan

1. Void layer — done 2026-09-09, first frames in screenshots/.
1b. Live tree — done 2026-09-09: helper, Workspace autoload, tree rewired.
2. First instrument — done 2026-09-09. A Gummi jelly block was built,
   judged, and replaced by the sigil block the same day. Blocks dock by
   (side, index) in columns 18% of the frame wide; the rail is a drawn
   hairline with ticks. The clock is the first instrument.
3. NERViewer docked — done 2026-09-09. Josh's call: NERViewer stays a
   standalone app. The cockpit reserves a sigil on the right column and
   writes NERViewer's `user://dock.cfg` (`[dock] rect=Rect2i, pid`) from
   the sigil's inner disc measured in screen pixels; NERViewer polls that
   file once a second and, while it exists and the pid is alive, shows
   its core ring alone filling the rect, borderless and on top. While
   NERViewer runs, the sigil paints nothing inside its inner ring: both
   apps float at the same window level and the system may put either on
   top, so the cockpit must never smoke over the guest. The file
   is removed on exit; a dead pid counts as removed. If NERViewer is not
   running when the workspace first reports, the cockpit launches
   `../NERViewer/dist/NERViewer.app` once. Godot on macOS measures
   windows in pixels, so both apps share one coordinate system.
3b. More instruments.
3d. Living with it: the click area cut to the discs and the rail strip,
   the HUD and the tree stowable (H, T). Built 2026-09-11 on Josh's
   brain dump of the day's obstacles.
3c. Movement: the drive, its twelve gears and Voyage (see Movement).
   Built, reviewed, re-benched and shipped to the desktop 2026-09-10.
3e. Garage mode — done 2026-09-15. G shows each column's slots as faint
   gold circles, the one after the last instrument empty; an instrument
   is dragged by its ring (NERViewer's by the ring outside its guest's
   window) and dropped: the side by which half of the frame, the index
   by how many of that column's other blocks sit above the drop, and
   the others ease over in 0.3 s. Over the desktop the whole columns
   take the mouse while the garage is open, so a drag can reach an
   empty slot; leaving it restores the disc-only click area. The
   arrangement persists (`[hull] <title>=side:index` in the prefs).
   Josh's brief: the desktop arranged to make the most of the screen
   without giving up personal preference.
4. Bugs and the warp transition — done 2026-09-15.
   Bugs are literally rabbits (scenes/hull/rabbits.gd): a failing
   instrument (`SigilBlock.failing`; the NERViewer block fails when
   NERViewer is not running past twice its launch grace) gets one on
   the floor of its inner disc, a hairline creature about 14 px tall in
   the void's register, that sits still and every 1.6 to 4.5 s hops,
   turning at the disc's edge. The hop is the error's own motion and
   nothing else moves. A second rabbit arrives after a minute of
   failure and a third after three; when the failure clears they hop
   off and fade over a second. `tools/rabbits_probe.tscn` forces the
   NERViewer block to fail and photographs them.
   The warp transition is the hull answering the jump (main.gd `_warp`):
   over the charge the sigil rings spin up to six times their pace and
   the inscription ring warms toward gold; at the jump a bead of light
   runs root to bud through every branch at once (the bough shader's
   `surge` uniform); over the arrival the rings wind down. The void's
   own warp is unchanged. Josh judged both live 2026-09-15.
