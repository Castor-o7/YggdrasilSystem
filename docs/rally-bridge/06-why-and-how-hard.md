# Voyage 0xE: why and how hard

Josh, 12-16: the cockpit exists so that the operator is not the bottleneck when 7 or 8 teams, a
lamplighter and a watchman are working. It is a design language for three things:
- the device's health;
- the agents on it;
- the work they do, **why** they do it, and **how hard** they work.

After 0xD the tree shows the agents, the glyph cores show the caretakers, and the voyage shows
whether the ship is busy or idle. "Why" and "how hard" are the gaps. This voyage closes them.

## The rule: no exposition
The UI is ethereal, minimalist magitechnology. State is said with light, motion and shape. Words
appear only on demand (a hover or a click), one line at a time. No leg adds always-on text. Each
visual change is shown to Josh as 2 or 3 off-display variants before it merges, as the ARCS lamps
were (YGG-60).

## What is honest to read (checked 12-16)
- **The Marshal roster, per session:** `activity`, `last_tool`, `last_tool_at`,
  `last_activity_at`, `pid`.
- **Murph:** the CPU of each session's process tree, read from its `pid`. It is local only.
- **The Rally ledger:** each team's claimed story, the story's title, and the cadence of claim,
  submit and verify.

## Leg 1: how hard (the sap)
- **The sap:** faint light rises from root to tip along a team's branch, in pulses.
  - **Pulse rate** comes from the team's tool rhythm (changes in `last_tool_at` per minute).
  - **Brightness** comes from its process-tree CPU.
- **Idle:** the branch is still.
- **Stuck:** a claimed team whose sap thins and slows. The bud cools from gold toward the frame
  colour over time, so a stall reads without words.
- **The trunk** carries the sum of every branch: how hard the whole crew is working.
- **Owners:**
  - soaring-oasis: the helper's effort signal (tool cadence, plus CPU from the lamplighter's read).
  - rugged-gull: the sap and the bud's cooling.
  - sparkling-pronghorn: the per-session process-tree CPU, read safely and cheaply.

## Leg 2: why (the constellation)
> **Josh, 12-16, on the three sketches (arc, meridian, orbit): "nix the waypoints entirely, they
> are too busy."** No waypoints or threads are drawn. "Why" is the branch's one-line hover (YGG-72).
> The Rally leg tag (RAL-212) stays for the ledger and `rally brief`. What follows is the original
> plan, kept for the record.

- **Waypoints:** the voyage's legs are faint stars along the ship's heading above the crown, each
  a small glyph.
- **Threads:** each working branch draws a hairline thread up to the leg its story serves. You can
  see which teams serve which goal, and which leg has nobody on it.
- **On demand:** hovering a branch or a star gives one line (the story's or the leg's title).
  Clicking opens the existing card style.
- **Rally side:** stories carry a leg. This is a small RAL change: a leg on new-story and on
  open-rally's roadmap.
- **Owners:**
  - jade-blenny: the RAL leg tag, and the hover line.
  - chipper-chipmunk: the waypoints and threads.

## Leg 3: honest at scale
- **Live-data review** of every new signal with a full crew (7 or 8 teams): no false calm, no
  crying wolf, and nothing stale after a restart (the 0xD defect class).
- **The watchman disc** may name the longest-stuck team (the one the watchman should chase), in
  place of QUIETEST.

## How we fly it
- **One leg at a time.** Josh flies each leg live and gives feedback, and the watchman names the
  next leg.
- **Same rules as 0xD:**
  - Render off Josh's display (nested `kwin_wayland --virtual`, its own `XDG_RUNTIME_DIR`, no
    portals, a scratch `XDG_DATA_HOME`).
  - Run `git diff origin/main...HEAD --stat` before each submit.
  - Wait for VERIFIED before merging.
  - The lamplighter rebuilds and restarts the cockpit after each merge.
