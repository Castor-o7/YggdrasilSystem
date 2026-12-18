# 03 · Hull instruments and the alert register

YGG-0 design research (jade-blenny, 2026-12-15). Nothing here is built. It follows the approved mockup
(artifact `Xy7mvK7fgkp4Nz7TimaZ4T`, `project/Main.dc.html`). Paths are relative to `game/` unless
they name another repo.

## What the hull gives us today

- **A slot is a SigilBlock.** It has three rings (glyphs, the inscription, arcs), each drawn once per layout and
  turned by its `rotation` (`scenes/hull/sigil_block.gd:24-28`, `:146-158`). Its `Content` margin container sits
  inside the inner ring (`:101-111`). Anything we add must keep the 2026-09-15 cost rule: draw on layout or on
  change, then move by rotation or modulate, never redraw per frame (SPEC.md "Cost at idle"; `sigil_block.gd:8-12`).
- **The arcs ring is already a gauge, just unused.** It holds three 74° gold arcs (`sigil_block.gd:195-199`), so
  "an arc per item" fits the existing vocabulary.
- **Failure already has a shape.** `SigilBlock.failing` brings out rabbits (`sigil_block.gd:48-56`,
  `scenes/hull/rabbits.gd:1-16`), and NERViewer's block fails past twice its launch grace
  (`scenes/hull/nerviewer_dock.gd:85`). Its waiting label, "AWAITING NERVIEWER", already practises the house
  rule (`scenes/main.gd:177-198`).
- **Docking is two calls**, `hull.dock(block, side, index)` (`scenes/hull/hull.gd:63`) plus
  `_place_from_prefs` (`main.gd:166-167`). Garage mode moves blocks and remembers where (`hull.gd:19-32`, `:85-98`).
- **The rail is drawn once per layout.** It has two hairlines and a tick every 48 px, a long one every fifth
  (`hull.gd:206-225`), and it breathes by modulate (`hull.gd:60`).
- **Palette.** The cockpit's palette has `ground frame light core cool alarm` (`autoload/palette.gd:22-30`), with
  gold (`core`) "reserved for what is live or frontmost" (`:6`, SPEC principle 3). There is **no amber key**: the
  mockup's caution `#ff8a3d` sits next to `alarm #FF7A1A`. NERViewer's palette has the same Yggdrasil set plus
  `magi #D9B27C` (`../NERViewer/game/autoload/palette.gd:21-30`). It also shows how to render critical:
  at thermal ≥2 the `frame` color itself lerps toward `alarm`, "the whole piece changes mood, not one glyph"
  (`../NERViewer/game/autoload/palette.gd:131-140`).

## (a) The WATCHMAN sigil

A 200 px SigilBlock, left column, index 1 (under the chrono).

- **Arcs ring = the waiting queue.** There is one arc per submission in `GET /v1/waiting`, oldest first, clockwise
  from 12 o'clock. Each arc spans 360°/max(n, 6) minus a 4° gap, so up to six read as discrete. Past six they
  share the circle and the count carries the number. An unread arc is `light` at 0.55. Once the watchman's
  verify for that story is in the ledger, the arc turns gold (`core`) and stays until the story merges or
  leaves the waiting list. The source for "read" is `/v1/verifications`, a verify at the submitted sha.
  An arc older than *M* (the digest's 10 min max, `~/src/rally/docs/digest.md:3`) thickens rather than
  changing color, so color stays for read and unread.
- **Outer ring = the team check.** A single gold hairline runs from 12 o'clock to the angle `elapsed/20 min`.
  It is drawn once as a full arc, and a short leading segment is turned by rotation, so there is no per-frame
  redraw. It resets when the check runs. The "20 min" is `rally stalls --quiet-after 20m`
  (`~/src/rally/docs/stalls.md:8`, `:195`). **No cron runs it on Murph today** (`crontab -l` is empty), so the
  sweep needs a source. See Q1.
- **Centre:** the waiting count, plus one caps line ("2 WAITING · 1 READ"). Below the disc go at most three mono
  lines, as in the mockup. The last one is always the next check time.
- **Failing (rabbits)** when the rally service is unreachable. The label then says why, for example
  "RALLY DOWN · 6300 REFUSED". That is today's state.

## (b) The LAMPLIGHTER sigil

A 200 px SigilBlock, right column, index 1 (under NERViewer).

- **Four lights on the outer ring** at 12, 3, 6 and 9 o'clock, as in the mockup. Each is lit gold, dark as a
  `frame` hairline ring, or `alarm` when it failed. Where each one can actually be read on Murph:

  | Light | Source on Murph | Note |
  |---|---|---|
  | rally | `systemctl --user is-active rally.service`; then a TLS `GET /v1/whoami` on Murph's LAN address, port `6300`, as the pairing's `client.json` names it (`~/.config/systemd/user/rally.service`) | **inactive right now.** Active-but-not-answering is its own state |
  | marshal | `marshal-daemon.service` (+ `marshal-postgres.service` as its precondition) | active; binds 6155/6156 per drop-ins |
  | digest | **no unit.** A process held by `~/.config/rally/digest.pid`, logging to `digest.log` (`~/src/rally/docs/watchman.md` §3) | pidfile names pid 133324 / mellow-weevil, **dead**; log last wrote 2026-11-29 17:58. `rally brief --digest-quiet-after 10m` is the doc'd staleness check |
  | ci-local | `ci-local.service`; per-job state in `~/.cache/ci/state.json` (`~/src/rally/docs/ci-local.md:53`) | active |

  `muster-daemon.service` also exists (inactive, deprecated 2026-11-17 per `marshal-daemon.service.d/upstream.conf`).
  Leave it off the sigil.
- **Gauges on the arcs ring.** There are two arcs, `/tmp` used/size and `/` used/size, from
  `statvfs`. Godot has no statvfs, so this needs a helper, as `yggapps` already is, or `df -B1 --output`. `/tmp`
  matters because on Murph it is a **16 G RAM tmpfs with no swap** (`findmnt /tmp`;
  `~/src/rally/docs/ci-local.md:110`), so filling it is memory pressure. Disk is 61% today.
- **Collection: one small poller in the helper, not in GDScript.** `OS.execute` blocks the frame (cf.
  `nerviewer_dock.gd:173-189`, which bounds `systemctl` with `timeout`). Proposed: extend `helper/` with a
  `--lamps` line every 10 s, `{"lamps":{"rally":"active|inactive|failed|silent",…},"tmp":[used,size],"disk":[used,size]}`,
  read by the Workspace stream like the `win` lines (SPEC "The workspace helper"). It is Linux-only at first. On macOS
  the block shows "NO LAMPS ON THIS HOST".
- **Centre:** "3 / 4 LIT". Below it goes the one dark lamp's reason, for example "DIGEST · PID GONE SINCE NOV 29".

## (c) The rail as the ledger

- **The ruler ticks become record ticks.** Each ledger record (`seq` from `ledger.head`, 5538 today) is one tick,
  newest at the right edge, scrolling left as records arrive. The existing 48 px ruler pitch is too coarse.
  Use 14 px, as the mockup does, which gives about 100 visible ticks at 1440 px. The rail is still drawn on
  layout and redrawn only when `seq` advances (`hull.gd:53-60` already gates on that).
- **Gold ticks are records whose `kind` is `verified`** (`~/src/rally/src/record.rs:79-85`). They stand taller
  (16 px against 6), in `core`. Observed and declared ticks stay `frame`. This is the one place gold marks a
  past event rather than something live. See Q4.
- **The roadmap bracket** is a gold square bracket over the ticks that span the open rally, from the record
  that cleared its roadmap to now. The caps text "ROADMAP ▸ 64%" sits at the right end, as stories
  merged/total from `GET /v1/stories` for the open rally.
- **Under the rail** (the 16 px strip that already takes clicks, SPEC "Frame"): "LEDGER 5,538" and the last four
  records' verbs, in mono. This line goes away when the register is in caution. See (d).

## (d) The register: calm, caution, critical

There is one band and one sentence. **Only one thing asks for attention at a time.**

- **Calm:** no band. Instruments in their own colors.
- **Caution:** an amber band, top centre, between the columns (mockup: 330 px insets, 40 px tall). It has a 1 px
  border, 135° hatching at 10% alpha, and one line of caps text: **WHAT · WHY · SINCE**, for example
  "VIBRANT-GULL IDLE 24 MIN · NO CLAIM MOVING · NUDGE 14:13". One hairline of the owning instrument warms to amber
  (the mockup's `sweep`), so the eye goes from band to source. Amber is a new Palette key, `caution`. It is
  **not** `alarm`, which is kept for critical.
- **Critical:** the same band in `alarm`, with hatching at 18%. Following NERViewer's thermal precedent, the
  hull's `frame` color lerps toward `alarm` (`../NERViewer/game/autoload/palette.gd:138-139`), so the whole
  cockpit changes mood. Rabbits come out on the failing block.
- **Where the register's colors may appear.** This is proposed. It lines up with rugged-gull's 02-tree.md Q1.
  - **Amber (caution):** the band, plus **one hairline** on the instrument at fault (its outer ring, for
    example the watchman's sweep). Never a fill and never a text color outside the band.
  - **The tree never takes amber.** A stalled branch only dims, as rugged-gull proposes, and the band names it.
    This replaces the mockup's orange dashed branch, which breaks SPEC principle 3 ("nothing saturated").
  - **`alarm` (critical):** the band, the failing block's rabbits, and the hull-wide frame mood. The mood is a
    lerp of the whole register, not a saturated mark on one thing, which NERViewer already does for thermal.
  - **Everything else** stays in `frame` / `light` / `core`.
- **Arbitration** is a single `Register` autoload. Every instrument *proposes*
  `{level, what, why, since, owner}`. The register shows the highest level, then the oldest. Everything else
  waits in a queue that is shown only as a count ("+2") at the band's right end. When the current item clears,
  the next one steps up after a 2 s hold, so the band never flickers between two items.
- **House rule, enforced in code:** a proposal without a `why` is refused at the `Register` and logged. Anything held,
  waiting or blocked must say so in a few words. The same rule covers the instruments' own lines
  ("AWAITING NERVIEWER" is the model).
- **What counts as which.** Caution: a `stalls` row (`missed_check_in`, `out_of_work`), an arc past *M*, `/tmp`
  over 70%, or a non-core lamp dark. Critical: rally or marshal down, `every_team_waiting`, `/tmp` over 90%, or
  a `declared_blocked` with no answer. These cut-offs are proposals.

## Open questions for Josh

1. **The 20-minute sweep:** should the cockpit run `rally stalls --quiet-after 20m` itself (read-only, sends nothing),
   or follow a cron or timer that you install? Today nothing runs it on Murph, and the mockup's "CHK 14:33"
   has no source.
2. **The digest has no unit**, and its pidfile is stale (dead since 2026-11-29). Should it become a systemd
   user unit, so the lamp reads like the other three? Agents can't write unit files, so this one is yours.
3. **Can the cockpit reach rally at all?** It binds Murph's LAN address (DHCP, so it moves), port `6300`, over TLS with its own cert. The cockpit
   needs a read credential (the watchman's `client.json`, or a read-only one), and the service is down now.
4. **Gold on the rail** marks verifies, which are past events. That bends the rule "gold is for what is live or
   frontmost" (SPEC principle 3). Keep the gold, or use `cool` for verifies?
5. **Alert colors, one question shared with 02-tree Q1.** Do caution and critical colors stay in the band plus one
   hairline on the instrument at fault, with the tree only dimming and critical shifting the whole frame's
   mood (see "(d) Where the register's colors may appear")? Or may the branch or instrument at fault be painted
   amber too, as the mockup has it?
6. **Amber:** add a `caution` key to both palettes (cockpit and NERViewer, so the swap stays one family), or
   reuse `alarm` at low alpha for caution?
7. **Lamps on macOS:** none of these daemons run on the Mac. Should the lamplighter block be Linux-only, or
   should it show the remote Murph lamps over rally?

## Proposed stories (scope only)

- **Watchman sigil.** A SigilBlock with one arc per waiting submission, gold once read, a team-check sweep on the
  outer ring, a centre count and up to three lines. It fails (rabbits) with a reason when rally is unreachable.
- **Lamps in the helper.** A `--lamps` line from `helper/` covering the four daemons (systemd state plus a rally
  `whoami` probe; digest by pidfile) and `/tmp` and `/` gauges. Linux first, and it never blocks the frame.
- **Lamplighter sigil.** Four lamps and two gauges, a centre "n / 4 LIT", and the dark lamp's reason under the disc.
- **Rally feed.** A read-only client for `/v1/waiting`, `/v1/verifications`, `/v1/stories` and the ledger head,
  polled. It reports "unreachable · why" instead of going silent.
- **Ledger rail.** Record ticks at 14 px, gold verify ticks, the roadmap bracket and percent, and the last-records
  line under the rail. Redrawn only when the head moves.
- **Register.** A `Register` autoload with proposals, priority, a 2 s hold and the "+n" queue. It refuses
  proposals with no reason. Adds the caution band and the critical mood (frame toward alarm, after NERViewer's
  thermal rule).
- **Palette `caution` key** in both apps, pending Q6.
- **Garage slots for the two new blocks.** Default left:1 and right:1, persisted like the others.
