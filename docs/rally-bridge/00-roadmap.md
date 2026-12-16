# YGG-0 — The rally bridge: roadmap (cleared to proceed by Josh, 2026-12-15)

Drafted 2026-12-15 by the watchman (lucid-stag) from the four lane notes in this folder:
01-data-feed (soaring-oasis), 02-tree (rugged-gull), 03-instruments (jade-blenny) and
04-journey (chipper-chipmunk). Mockup: https://claude.ai/artifact/Xy7mvK7fgkp4Nz7TimaZ4T.

**Goal.** The rally is the journey the ship Yggdrasil makes. While a rally runs, the cockpit
shows at a glance whether every team is working, whether anything is waiting on the operator,
and whether the machine is healthy. The agents' terminals keep the clear middle. Everything is
read-only: the cockpit never writes to Rally or Marshal.

**Rules carried from SPEC and NERViewer.** It is beautiful at idle. It keeps one register, with
gold only for what is live. The art layer never touches the network. Anything held or waiting
says so on screen, with its reason, in a few words. Idle cost gets benched before and after.

## Milestones (story IDs are reserved by the teams once this is cleared; none are assigned here)

### M1 — Foundation: data without visuals (lands first; everything else builds on its contract)
- **Tree source seam:** `tree.gd` reads an injected source instead of `Workspace` in its 9 places
  (tree.gd:127-336), with no change in behaviour. *(02)*
- **Rally autoload and records contract:** one story covering 01's "Rally autoload" and 02's
  "Rally records contract". It gives App-shaped team records, `source_name` rally/none/scripted,
  last-known values with ages, and `failed`/`stalled`. *(01, 02)*
- **Synthetic rally source:** scripted calm, caution, service-down and Marshal-down scenarios,
  after NERViewer's SyntheticStatSource. M2-M5 are built against it before live data exists. *(01)*
- **yggrally helper:** read-only, through the CLI client's `/v1/*` with its own pairing. It
  probes `/v1/export?after=head` every 10 s and reads full state on change or every 30 s; it
  reads the roster every 30 s. Each source reports up/down with a reason, it exits when
  orphaned, and it has a `--once` smoke test. It never uses the viewer's `/api/status` or
  `/api/tick`. This also covers 03's "Rally feed". *(01, 03)*
- **Operator needed = inbox URGENT > 0** (ruling 12-15, issue 1.8): the live inbox holds long-open
  questions, so 'any open item' would hold the ship forever. Helper and bridge.
- **Events and backlog:** rally opened/closed, landed, need set/cleared (from the operator
  inbox crossing 0), and `--after N` on respawn. A reconnect backlog arrives as ONE coalesced
  line. *(01, 04)*

### M2 — The tree in rally mode
- **Rally mode toggle:** the R key, a `--rally` flag, the key-card line, and the swap on the T
  stow fade. One tree, two sources. *(02, 04)*
- **Rally tree semantics:** claim → bud, running job → sap and heat (not CPU), stall → dim,
  parked → ghost. *(02)*
- **Session-keyed twigs:** a session that `--succeeds` regrows in its predecessor's place. *(02)*
- **Rally labels:** MARSHAL at the root, and a two-line label of team, claim and elapsed time. *(02)*
- **Follow-up (from review 12-15): nudge, don't hide, live names;** succession when the successor
  already grew a branch; keep twigs within MAX_TWIGS while old ones wither. Before rallies of 6+ teams.

### M3 — Instruments
- **Watchman sigil:** an arc per submission waiting (gold once read), the team-check sweep on
  the outer ring, a centre count and up to three lines. Rabbits and a reason when Rally is
  unreachable. *(03)*
- **Lamplighter report contract** (replaces "lamps in the helper", D16): the lamplighter publishes a
  health report (daemons, `/tmp`, disk), yggrally passes it through, and a stale report counts as a
  stall. *(01, 03)*
- **Lamplighter sigil:** four lamps, two gauges and "n / 4 LIT", with the dark lamp's reason
  shown. *(03)*
- **Ledger rail:** record ticks, verify ticks, the roadmap bracket and %, and the last-records
  line. It is redrawn only when the head moves. *(03)*
- **Garage slots** for the two new blocks (left:1, right:1, persisted). *(03)*

### M4 — The register (calm, caution, critical)
- **Register autoload:** priorities, a 2 s hold and a "+n" queue. It refuses any proposal that
  has no reason. *(03)*
- **`caution` palette key** in both the cockpit and NERViewer, so a palette swap stays one
  family. *(03)*
- **Caution band and critical mood:** a band with one hairline on the instrument at fault, the
  tree only dimming, and critical turning the frame toward alarm (NERViewer palette.gd:138). *(03)*
- **Failure rendering:** rabbits, the ghost register and dated last-known values. *(01)*
- **Follow-up (from the M5 bench, 12-15): rally mode in desktop mode and zen,** untested so far.
  Check first and report what each shows; design questions go to the watchman.

### M5 — The journey
- **Voyage takes requests:** reserved movements through `_waiting` (voyage.gd:178), never
  `drive.shift` directly. In rally mode, gate, warp and the port call are reserved for rally
  events. *(04)*
- **Event queue and limits:** coalescing, a warp cooldown, a minimum gap between movements,
  and a backlog that collapses to one movement. *(04)*
- **Event → movement map:** open → gate, landing → warp, need → squall then hold ether,
  cleared → next leg, close → arrival and berth. *(04)*
- **Helm sharing:** a gear key mutes the bridge, backtick resumes with at most one catch-up. *(04)*
- **Headless rally sim, plus idle-cost benches** of rally mode against plain Voyage, recorded in
  SPEC "Cost at idle". *(02, 04)*
- **Doc drift:** the gear numbers in the headers of gate.gd:2 and ether.gd:2. *(04)*

### M6 — The voyage loop (Josh, 12-16: "sit down at the cockpit, decide on a rally for the day, tell the watchman through the TUI; the watchman coordinates the teams; the cockpit cycles through travel sequences until the agents have finished, and goes back to idle when all the agents are idle")
- **Drive pace from running jobs (D6), not yet built:** in rally mode the drive reads `Rally` teams'
  `running`, not workspace CPU. More running teams, a faster cruise. *(found missing 12-16)*
- **Idle when every team is idle:** a rally is open but no team has run for a while, so the ship
  eases down to idle (engine off, the void still beautiful). The first job anywhere resumes the cruise.
  This is distinct from the hold (operator needed, D7) and the berth (closed, D9).
- **The destination:** the gate on open, and the chrono, name where we're going: the rally's name,
  which Josh chooses.
- **The watchman's side (process, not code):** Josh names a destination in the watchman's TUI.
  The watchman opens the rally, writes or chooses its roadmap, and assigns the available teams;
  `rally open-rally` already exists.
- **The first live voyage:** Josh picks a real destination and watches it from open to berth.

**Where it lives (Josh, 12-16):** rally mode stays inside YggdrasilSystem, off by default (R or
`--rally`); the plain cockpit must look and behave as before. NERViewer changes only for shared palette keys.

### M7 — Why and how hard (voyage 0xE, Josh 12-16)
The sap (how hard), the constellation (why), and honesty at scale, with no exposition: state by
light, motion and shape, and words only on demand. See [06-why-and-how-hard.md](06-why-and-how-hard.md).

### Not in YGG
- `marshal-shim roster --watch` (push instead of a 30 s spawn) belongs on Marshal's roadmap. *(01)*

## Lanes once cleared (four teams in parallel, all against the synthetic source until M1's helper lands)
| Team | First | Then |
|---|---|---|
| soaring-oasis | M1 contract and synthetic source (lands first) | yggrally helper, events and backlog |
| rugged-gull | M1 tree source seam | M2 |
| jade-blenny | M4 register and caution key | M3 |
| chipper-chipmunk | M5 Voyage requests and queue | M5 map, helm sharing, sim, bench |


## Design answers from the references (Josh, 12-15: "use the reference material to answer design questions … EVANGELION and Yggdrasil … proceed")

The references are NERViewer's `references/` (Evangelion: seven Rebuild screens and the original
MAGI display) and NERViewer SPEC's "references, read as a vocabulary" table. Yggdrasil (Ah! My
Goddess) is the palette and the world: pale light and gold, the tree that is a diagram, bugs as
rabbits. Each answer below is taken from those sources and replaces the recommendations under
"Decisions" where they differ.

- **D1 Colours.** Eva's alarm device is the dense text column with a wide red bar (12.20.33,
  `ledger`). It arrives only in the alarm state, and "serious brings the ledger in and reddens the
  frames; critical is the only time anything blinks". So: CAUTION is the band (the ledger device,
  drawn in a new `caution` amber key, the way NERViewer's memory gauge "warms toward amber"), plus
  the frame of the instrument at fault warming toward amber. CRITICAL reddens every frame toward
  `alarm`, and it is the only state that blinks. The tree never turns orange: it dims (Yggdrasil:
  nothing saturated). The mockup's orange branch is withdrawn.
- **D2 Gold on the rail.** "Thickness carries no data; only luminance does", and gold is Yggdrasil's
  core light, kept for what is live. Past verifies are ticks in `cool`. Only the newest landing is
  gold, until the next one.
- **D3 A stalled bud.** Rebuild tempo: "nearly still … motion is data arriving, plus one slow breath".
  A stalled claim keeps its bud (the claim is live) but loses its breath. Stillness is the tell.
- **D4 Watchman and lamplighter** are instruments, not branches. Eva puts its systems in rings
  (`core_ring`, `gauge`), and the tree is the crew's work. The original MAGI display (12.20.22) shows
  ring text and orange numerals, and that register stays in `counters` only (rally clock, T+).
- **D6 Drive pace** comes from running jobs, not CPU: "motion is data arriving".
- **D7 Operator needed.** Ah! My Goddess: "bugs are literally rabbits. Errors hop." So a single
  squall, then hold ether, and the CAUTION band names what is waiting. Nothing decorative keeps moving.
- **D8 Warps.** "Nothing decorative moves", so a warp is earned. It fires on a verified story's
  landing on main, coalesced and with a cooldown, never on unverified pushes.
- **D9 After the close** the ship is berthed until the next rally (the station is "the only sequence
  that ends a voyage").
- **D11 Parked teams.** Yggdrasil's tree "remembers the day": a parked team is a ghost that can
  revive on its branch, and ghosts fade when the rally closes.
- **D5, D10, D18** are not reference questions; the recommendations stand (R or `--rally`,
  persisted; gear keys mute until backtick; doc drift fixed in M5).

Still the operator's, not design (they don't block starting work): installing the digest as a
systemd unit (D17); re-designating the watchman (Rally still names vibrant-ibex); Marshal's auth
mode before the Mac sees Marshal (D15).

## Decisions for Josh (original recommendations; superseded where answered above) (the watchman's recommendation is in bold; "accept all" is fine)
1. **Colours:** **amber only in the band plus one hairline on the instrument at fault; the tree only
   dims; critical shifts the whole frame toward alarm; a new `caution` key in both palettes.**
   This replaces the orange branch in the mockup. *(02 Q1, 03 Q5, Q6)*
2. **Gold on the rail:** **past verifies are drawn in `cool`; only the newest landing is gold until
   the next one** (SPEC: gold is for what's live). *(03 Q4)*
3. **A stalled team's bud:** **stays (the claim is live) but stops breathing.** *(02 Q2)*
4. **Watchman and lamplighter:** **instruments only, not branches.** *(02 Q5)*
5. **Turning it on:** **R key or `--rally`, persisted like zen; not automatic.** *(02 Q3, 04 Q3)*
6. **Drive pace in rally mode:** **running jobs set it, not CPU.** *(02 Q4)*
7. **Operator needed:** **one squall, then hold ether until it's cleared; the banner is the lasting
   signal.** *(04 Q1)*
8. **Warps:** **every landing on main, coalesced and with a cooldown.** The alternative is only
   landings that close a roadmap item, which is rarer and means more. *(04 Q5)*
9. **After the close:** **berthed until the next rally opens.** *(04 Q4)*
10. **Gear keys:** **mute the bridge until backtick.** *(04 Q2)*
11. **Parked teams:** **can return and revive on the same branch; ghosts fade when the rally ends.** *(02 Q6)*
12. ANSWERED by Josh (relayed by soaring-oasis, 12-15): the records ticker shows open/close_rally,
    claim, submit, verify, send_back, merge, operator_item and close_item, with no note text. *(01 Q5)*
13. ANSWERED by Josh (relayed): the stall window ADAPTS. It is the mean of each team's last 20
    record gaps, clamped to 15-60 min, and 30 min until 5 gaps exist. yggrally passes it to
    `rally stalls --quiet-after`, which gives the sweep its source. *(01 Q2, 03 Q1)*
14. ANSWERED by Josh (relayed): the cockpit shares the viewer's read-only pairing (`viewer.json`). *(01 Q1, 03 Q3)*
15. PARTLY ANSWERED (relayed): both Marshal lines have auth (upstream OIDC, castor --tls with
    pairing), and both are off by default. Until Josh picks an auth mode, the Mac shows rally
    state only. **The lamps stay Linux-only.** *(01 Q3, 03 Q7)*
16. ANSWERED by Josh (relayed): the lamplighter owns system health. yggrally passes the
    lamplighter's report through, and a stale report is a stall in itself. The report's shape
    is to be agreed with the lamplighter. This REPLACES M3's "lamps in the helper", which
    becomes "lamplighter report contract". *(01 Q4)*
17. **The digest:** **becomes a systemd user unit** that you install (agents can't write units). It
    has been dead since 11-29. *(03 Q2)*
18. **Doc drift:** **fixed in M5.** *(04 Q6)*
