# YGG-0 · 04 · The journey, and the way in

Lane: how rally events drive the ship, and how a non-expert turns rally mode on.
Design research only; nothing here is built. Paths are relative to `game/`
unless they start with `tools/`. Mockup: https://claude.ai/artifact/Xy7mvK7fgkp4Nz7TimaZ4T

## The idea in one line

A rally is one voyage. It opens through a gate, every landing on main is a
warp, the quiet hours are the open-space legs Voyage already flies, trouble
is weather, and the close is the port call. The drive gets no new gears;
rally mode gives the existing ones **meaning**.

## What the drive already gives us

- Gears 1–5 are states that hold, and 6–0, −, = are sequences that settle by themselves (`scenes/void/drive.gd:12-17`). Any shift cuts a sequence short (`drive.gd:197-199`).
- Lengths: gate 9+12+5 = 26 s (`drive.gd:61-63`), warp 4+3+3 = 10 s (`drive.gd:71-73`), squall 6+12+6 = 24 s (`drive.gd:90-92`), arrival 7+24+6 = 37 s, then idle berthed (`drive.gd:116-118`, `:420-421`). Departure works only from a berth (`drive.gd:202`).
- Voyage is a state machine on `_waiting`; it moves on when the drive *settles* (`scenes/void/voyage.gd:177-192`). Its passages are picked at random from gate, warp, debris and the great ship (`voyage.gd:137-138`), and after 45–90 min it calls at a port on its own (`voyage.gd:150-153`).
- A gear key stops Voyage and shifts (`scenes/main.gd:809-812`); backtick toggles, tilde skips (`main.gd:862-866`).

## Event → movement

| Rally event | Movement | Notes |
|---|---|---|
| Rally open | **Gate (6)**, then Voyage on | From a berth, cast off first (−), then the gate, as Voyage already does when started in port (`voyage.gd:74-77`). Lands in cruise (`drive.gd:314`). |
| Cockpit starts mid-rally | **Cruise (2)**, no gate | The gate means "the rally opened"; replaying it on every login would lie. The engine's catch (`drive.gd:139-144`) is the "already under way" moment. |
| Landing on main | **Warp (7)** | New stars and a new course (`drive.gd:334-337`) read as "the codebase moved". The hull's warp answer comes with it (`main.gd` `_warp`, SPEC Plan 4). |
| Quiet stretch | Voyage's legs: **cruise / ether** | Nothing new: this is Voyage. Rally mode only reweights the legs toward cruise (4) and ether (3) over nebula and ring (`voyage.gd:155-156`). |
| Operator needed | **Squall (9) once, then hold ether** | See below. |
| Operator need cleared | Voyage picks the next leg | Same as tilde (`voyage.gd:93-108`). |
| Rally close | **Arrival (0)**, then berthed; Voyage off | The only sequence that ends a voyage (SPEC, gear 0). Stars hold, station stays (`drive.gd:110-114`) until the next rally opens. |

### Two changes to Voyage in rally mode (the important part)

1. **Gate and warp are reserved.** Voyage must stop picking them as random passages (`voyage.gd:137-138`), or a random warp reads as a merge. Debris and the great ship stay as filler.
2. **No port calls of its own.** The 45–90 min port call (`voyage.gd:150-153`) is off; only the rally close may berth the ship.

### Operator needed

The mockup puts this on the hull: the orange CAUTION banner and the idle
team's branch going dashed orange. The void should support that without
pretending the problem is solved. The squall is the right *onset*: rough
weather caught at the edge of the eye, and its discharges and the ribbons
toward `alarm` are already the palette's warning register (`scenes/void/ether.gd:13-17`).
But it clears by itself after 24 s (`drive.gd:396-399`) while the problem may
last an hour. So: the squall on the rising edge, it clears into ether, and
**Voyage holds ether** (no new legs or passages) until the need clears. The
lasting signal is the hull banner, not the void. If several needs stack up,
there is still just one squall. Alternative for Josh: hold nebula (gear 4):
slow at 22, with cores warmed toward alarm (`shaders/void.gdshader:285-296`).

## Sharing control

Priority: **the pilot's keys > rally events > Voyage.**

- **The bridge goes through Voyage, never straight to the drive.** If it called `drive.shift(WARP)` mid-leg, Voyage would ignore the settle back to cruise (`voyage.gd:178-182` acts only when `_waiting` is set), and the leg clock would run on in the wrong gear. Proposal: a Voyage entry such as `request(gear, reason)` that sets `_waiting = "passage"` (or `"arrive"`) and shifts, so the settle runs `_next_leg()` as usual, and the log prints the reason ("voyage: passage, the warp (landed DSM-125 @c60f5ef)").
- **Never cut a sequence.** Keys may cut one (`drive.gd:197-198`); the bridge may not. If an event lands mid-sequence, it waits for the settle. Exception: the rally close may cut a filler passage (debris, the great ship), but never a gate or warp.
- **A gear key takes the helm** as today (`main.gd:810-812`): Voyage stops, and the bridge stops driving. Events still reach the hull (ledger, banner), but they don't move the ship. Backtick hands the helm back; the bridge then plays at most **one** catch-up movement (see rate limits). Tilde works as now.

## Rate limits (so a busy hour doesn't thrash the drive)

Values are suggested defaults for Josh to tune by eye.

- **Coalesce.** Events go into a small queue keyed by kind. Three merges while one warp plays become *one* next warp, not three. The ledger on the hull still lists all three.
- **Warp cooldown:** at most one warp per ~10 min; merges in between fold into the next one. On a busy hour that's ~6 warps (~60 s of the hour).
- **Movement gap:** at least ~2 min of a held state between any two bridge sequences, so the void is mostly open space, as Voyage intends (`voyage.gd:7-16`).
- **Squall:** once per need episode, and at most one per ~15 min.
- **Gate and arrival** are once per rally, by definition; a duplicate open or close is ignored.
- **Reconnect / backlog:** after the link drops (the rally service is down today), a backlog replays as at most one movement, the latest that matters (close > need > merge). Never a warp storm.
- **Stale events** (older than the cooldown when they arrive) go to the hull only.

## Cost at idle (Pace)

The floor is 30 fps and Pace only manages the trip above it (`autoload/pace.gd:1-10`, SPEC "Cost at idle"). On the M2, 30 → 60 costs ~21% → ~37% of a core (SPEC table).

- Who asks for 60 today: gate throughout (`drive.gd:298`), warp **only in its 3 s sweep** (`drive.gd:332`), debris (`:348`) and squall (`:376`). Arrival, departure and the great ship stay at 30.
- Budget for a busy hour under the limits above: 6 warps × 3 s + one squall 24 s ≈ 42 s at 60 fps, under 1.5% of the hour. A gate costs 26 s once per rally. That is the order of what Voyage's own passages already spend, and gate and warp no longer play as filler. **Rally mode should cost no more than Voyage does today**, which is the acceptance line to bench (`tools/bench.tscn`).
- **The link itself must cost nothing per frame.** No polling in `_process`. Read events off the helper or a socket on a slow timer (seconds), or on a wake, and never `Pace.stir` for data, only for movement. Keep `low_processor_usage_mode` (`pace.gd:22`) meaningful: no redraws when no event arrived.
- Minimized stays 3 fps (`pace.gd:270-271`); events queue and play once at most on restore.

## The way in (for a non-expert)

Three doors, one switch underneath (a `rally` flag on the cockpit):

1. **A key: `R`.** It's free (`main.gd:839-866`). It toggles rally mode and turns Voyage on with it. Add it to the key card's VOYAGE group (`scenes/hull/key_card.gd:48-50`): "R  rally: the ship flies the rally".
2. **A launch flag:** `dist/linux/YggdrasilSystem.x86_64 -- --rally`, read with `OS.get_cmdline_user_args()` as `--unzen` already is (`autoload/workspace.gd:67`). Same on macOS (`open … --args -- --rally`).
3. **Autostart on KDE:** `tools/launch_agent.sh install --rally` writes the same user unit with `ExecStart="$BIN" -- --rally` (today `ExecStart="$BIN"`, `tools/launch_agent.sh:49`). `remove` stays as is. No new unit and no new service: the cockpit is still one process tied to the graphical session.

### The first 10 seconds

Boot is always idle, drifting (`drive.gd:6`); rally mode starts from there.

- **0–1 s:** the cockpit as ever: hull, tree, idle drift.
- **1–3 s:** the chrono's inner line reads `RALLY · LINKING`, then `RALLY 0xC · T+02:41` (as in the mockup). The Watchman and Lamplighter blocks fill.
- **Rally just opened:** the gate. A ring appears far ahead and swells for 9 s (`drive.gd:59-61`), so the first 10 s *are* the approach. Unmissable, and it explains itself.
- **Rally already running:** the engine catches into cruise with a lurch (`drive.gd:139-144`), Voyage on, under way.
- **Rally service down** (as today): `RALLY · NO LINK` on the chrono, and the ship flies plain Voyage. No sample data, no invented events, and a rabbit on the block if it stays down past its grace (the `SigilBlock.failing` pattern, SPEC Plan 4).

## Open questions for Josh

1. Operator needed: squall-then-hold-ether, or hold nebula? Or should the void stay out of it and leave it to the hull banner alone?
2. Should a gear key mute the bridge until backtick (as proposed), or should rally events still take the helm back?
3. Does rally mode persist in prefs like zen and HUD do, or reset on boot like Voyage (`voyage.gd:20`)?
4. After the close, does the ship stay berthed until the next rally opens (proposed), or does plain Voyage depart after a while?
5. Should every landing on main warp, or only landings that close a roadmap item? The second is rarer, and each warp means more.
6. Doc drift seen in passing: `scenes/void/gate.gd:2` calls the gate "gear 3" and `scenes/void/ether.gd:2` calls ether "gear 4" (they are 6 and 3). Fix it with the rally work, or separately?

## Proposed stories (scope only)

- **Voyage takes requests:** a request entry on Voyage that runs a reserved movement through `_waiting`, with its reason in the log; a rally-mode switch that reserves gate and warp and turns off the port call.
- **The event queue and limits:** coalescing, cooldowns, the movement gap, collapsing backlogs on reconnect, stale events to the hull only.
- **The event → movement map:** open → gate (or depart, then gate), mid-rally start → cruise, merge → warp, need → squall then hold, cleared → next leg, close → arrival and berth.
- **Helm sharing:** a gear key mutes the bridge, backtick resumes with at most one catch-up, tilde unchanged.
- **The way in:** the R key and its key-card line, the `--rally` flag, and `launch_agent.sh install --rally`.
- **First-10-seconds states on the chrono:** linking, linked, no link.
- **A headless rally sim:** a scripted event timeline (a busy hour, a need, a reconnect backlog) driven through Voyage, in the shape of `tools/voyage_sim.gd`, which prints the movements and the seconds at 60 fps.
- **An idle-cost bench in rally mode:** the bench run with the sim's busy hour against plain Voyage, with the result recorded in SPEC "Cost at idle".
