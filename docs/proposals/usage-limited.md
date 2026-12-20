# Proposal: drawing a team parked on its usage limit (YGG-84)

**For Josh to rule on, alongside the four states proposed on 12-18** (crew idle, quiet job, waiting on CI, deaf).
soaring-oasis's mocks for those four are PNGs that were never committed. They're in soaring-oasis's worktree,
`~/Documents/Grimoire/ygg-soaring-oasis/docs/proposals/`. **Nothing here is drawn**: since YGG-84 the feed carries
the data (SPEC.md, "Present, not yet drawn"), and the scene is untouched.

**The facts the feed now has, from Marshal's MAR-165:**
- each team's `session.usage_limited`, with when it hit its usage limit and, when known, when that limit resets;
- `usage_limited.all`, true when every live team is limited, with the earliest reset.

**My proposal: a limited team reads as resting, not as stuck or deaf, because it is neither.** Its bud stops
breathing and dims a step, as for a stall. In place of the stall's warm edge it carries a small unlit clock mark, and
its hover line says "LIMITED · RESETS 08:00".

**When everything is limited:**
- Show the reset as a time of day, never a countdown, since the SPEC keeps to one clock.
- When `all` is true, the watchman disc's line says "ALL TEAMS AT THEIR USAGE LIMIT · RESETS 08:00". That line takes
  the place of the crew-idle line, which would otherwise light up for the same quiet.
- With no reset known, the line drops "· RESETS …" rather than guess.
- No squall and no operator need. The limit clears by itself, or with a keypress in the windows Marshal can't reach
  (those still go to the inbox).

**Alternatives:** draw nothing new, and only let the crew-idle line say why; or dim the whole tree while `all` holds.
