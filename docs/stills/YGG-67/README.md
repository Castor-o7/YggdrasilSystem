# YGG-67: Leg 2 sketches, the waypoints and threads

This sketch is for Leg 2 of voyage 0xE, *why* (docs/rally-bridge/06-why-and-how-hard.md). The
voyage's legs are faint stars above the crown, each a small glyph. Each working branch draws a
hairline thread up to the leg its story serves. Josh chooses a variant before anything is wired
into the cockpit.

The stills were made off-display by `tools/constellation_sketch.tscn` in a virtual KWin
(`kwin_wayland --virtual` under `dbus-run-session`, with its own XDG_RUNTIME_DIR and a scratch
XDG_DATA_HOME). They are drawn by `scenes/void/constellation.gd`. The data is synthetic, because
Rally has no leg tag yet (jade-blenny's RAL story):

- **The voyage:** five legs. Leg 0 is passed, Leg 1 (the sap) is in hand, and Legs 2, 3 and 4 are
  ahead.
- **The crew:** seven teams.
  - Three are on Leg 1, two already work on Leg 2, and one is on Leg 3.
  - bold-lynx's story has no leg, so it draws no thread.
  - Nobody serves Leg 4 (landfall).
  - vibrant-gull and amber-wren are idle, so their threads are pale. The others work, so theirs
    are gold.

## No words: what the light says
- **The leg in hand:** a lit gold glyph with a glow and a faint cross-sparkle. The glow widens a
  little with each team serving it.
- **A leg ahead:** a faint glyph that brightens slightly with each team on it.
- **A passed leg:** a dim glyph in a spent ring.
- **A leg nobody serves:** an empty socket, a broken ring around its glyph.
- **A thread:** a hairline from the team's bud to its leg's star. It fades as it nears the star,
  so many threads meet softly rather than as a knot.
- **On demand:** each `*-hover.png` shows the one line a hover would give (here on Leg 2). Nothing
  else ever writes.

## The variants
| Still | Idea |
|---|---|
| `arc.png`, `arc-hover.png` | A shallow arc of waypoints over the crown, in voyage order left to right: a horizon of where the ship is going. Threads rise from the buds and bend toward their star. |
| `meridian.png`, `meridian-hover.png` | The waypoints stacked along the heading, straight up the trunk's axis. The passed leg is nearest the crown and the legs ahead recede, smaller and closer together. Threads converge on the axis like a mast's shrouds. It is the most literal "along the ship's heading", but threads to the same axis can crowd. |
| `orbit.png`, `orbit-hover.png` | A tilted ring of waypoints in the crown's own perspective, faint dots marking the path, with the leg in hand at the front. Threads are straight in 3-D. Each working thread carries a mote climbing to its leg, the one motion here, which echoes the sap. |

## Not settled
- **Glyphs:** each leg's glyph comes from the rings' grammar (sigil_block.gd), seeded by the leg's
  id, so a leg keeps its glyph for the voyage. A real leg tag could carry a chosen glyph instead.
- **Thread origin:** the threads leave the branch's bud. The twigs' tips (sessions) are an option.
- **Redraws:** the sketch redraws every frame. Once a variant is chosen, the real one draws on
  change, like the crown, and gives the motes a node of their own.
