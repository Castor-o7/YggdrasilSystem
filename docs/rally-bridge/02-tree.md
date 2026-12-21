# YGG-0 · 02 · The tree in rally mode

Design research for the rally bridge roadmap. No code has changed. Paths are
under `game/`. Mockup: https://claude.ai/artifact/Xy7mvK7fgkp4Nz7TimaZ4T

## The mapping

| Rally | Tree | Today's piece it rides on |
|---|---|---|
| Marshal | the root node above the rail | the OS node: `_os` (`scenes/void/tree.gd:119`), its halos (`tree.gd:417-422`) and its core, which does not breathe (`tree.gd:518`) |
| a team | a branch | `Branch` (`tree.gd:83-93`), keyed by id. The slot comes from a hash of the id (`tree.gd:132`, `tree.gd:242`), so a team grows on the same side every day. |
| an agent session | a twig | `Branch.twigs`, one growth value per twig, fanned at the tip (`tree.gd:180-187`, `tree.gd:446-468`) |
| an open claim | a gold bud | the frontmost bud: `app.active` (`tree.gd:470-474`, core at `tree.gd:519-525`, shader at `shaders/bough.gdshader:392`) |
| a team's job running | the sap bead | the bead is gated on heat ≥ 0.08 (`bough.gdshader:419`). The tree walks it, not the clock (`tree.gd:176`), so a change of pace never makes it jump. Since YGG-88 an active team (the helper's `state` working or job, YGG-87) is always warm (`ACTIVE_HEAT`) and its Swell sap always flows; idle is still. |
| a stalled team | a dimmed branch | `hidden` dims the bough, twigs and name to 0.55 (`bough.gdshader:391`, `tree.gd:437-438`, `tree.gd:488`) |
| a parked team | a ghost | `alive = false` withers the branch to `GHOST` (`tree.gd:189`, `tree.gd:211-227`) |
| `rally-session --succeeds` | regrows on the same branch | the revive path (`autoload/workspace.gd:259-265`) and life climbing back from a ghost (`tree.gd:178`) |
| how long the team has run | branch length | `_length` (`tree.gd:254-261`), from `launched` |

Almost every visual already exists. The rally needs a feed that hands the tree
records shaped like `Workspace.App` (`workspace.gd:26-46`), with these fields:

- `id` is the team's nickname. `name` is its label.
- `alive` is false once the team is parked.
- `active` means the team holds an open claim.
- `hidden` means the team has stalled.
- `cpu` stands in as heat, from the job state (see below).
- `windows` is the team's session count.
- `launched`, `seen` and `gone` record when the team joined, appeared and left.

## What's new

1. **A source seam.** `tree.gd` reads the `Workspace` autoload by name in nine
   places (`tree.gd:127, 157, 168, 195, 214, 224, 259, 311, 336`). They become
   a `source` the tree is handed, which needs four things: `apps`,
   `alive_apps()`, `source_name` and `clock`. Workspace stays as it is, because
   `frames.gd`, `cover.gd`, `nerviewer_dock.gd` and `drive.gd:249` need the
   real windows in rally mode too.
2. **A Rally source**, a second autoload or a feed node that fills App-shaped
   records. It belongs to the feed lane. The tree only needs it to keep the
   contract, and to set `source_name = "none"` while the rally service is
   down. Ghosts then keep their cap through the gap (`tree.gd:224`) and come
   back to life when the service returns (`workspace.gd:186-201`).
3. **Twigs keyed by session.** Twigs are anonymous counts today
   (`tree.gd:180`). With anonymous twigs, a `--succeeds` session shrinks the
   last twig and grows a new one, which may sit at another place in the fan.
   For a session to regrow in its predecessor's place, the twigs need a list
   keyed by session id. The successor takes over its predecessor's index: the
   old twig withers to 0 over `GROW` and the new one grows back in the same
   spot.
4. **Heat from the job, not the CPU.** The feed has no pids to measure. I
   propose this rule: heat is a fixed working level (about 0.35) while a job
   runs and 0 otherwise. The existing ease (`tree.gd:173`, `HEAT_TAU`) turns
   the jump into a swell. The bead, halo and warmth follow with no shader
   change.
5. **Parked teams stay as ghosts.** `_kept_ghosts` drops any app open under
   two minutes (`GHOST_STAY`) and keeps the latest five. In rally mode a
   parked team stays a ghost, however briefly it ran, until the rally ends.
   Teams are few, so the cap of five rarely matters.
6. **More than one gold bud.** In workspace mode exactly one app is frontmost.
   In rally mode every team with a claim gets a bud (four in the mockup). The
   crown and core code already loop over every branch, so this is a policy
   change, not new drawing.
7. **Labels.**
   - The root node, which has no name today, takes `MARSHAL`.
   - A branch's name gains a second, smaller line: the claim and how long
     it's been running (`DSM-125 p1 · 38m`), or `withered 13:02 · parked`.
     Today a name is one line (`tree.gd:481-489`).
   - The crown redraws only on change (`tree.gd:368-379`), so the elapsed
     time should step by the minute and be part of the signature.
8. **A scripted rally**, like the scripted day (`workspace.gd:310-349`), so
   the shots tool and the bench can photograph and measure the rally tree
   without a live rally.

## Coexisting with today's tree: one tree, a mode toggle

I recommend one tree whose source switches, not two trees:

- **Layout.** There is one trunk, rooted at the centre of the hull rail. Two
  crowns would fight over the middle, which the mockup keeps clear for the
  agents' terminals.
- **Cost at idle.** A second crown, with its boughs and redraws, roughly
  doubles the tree's share of the idle budget (SPEC, Cost at idle).
- **One register.** A single tree that means one thing at a time reads better
  than two diagrams of different kinds side by side.

How the switch runs: it reuses the T stow fade (`scenes/main.gd:733`,
`STOW` 0.8 s). The crown fades out, the tree swaps its source and calls
`clear()` (`tree.gd:232`), and it fades back in while the teams grow in over
`GROW`. One new key toggles the mode, saved with the prefs beside `tree`
(`main.gd:668`, `main.gd:709`) and listed on the key card. Workspace keeps
running underneath, so the window frames and NERViewer never notice.

## Holding the principles

- **Beautiful at idle.** A calm rally is a still tree: no bead when no job
  runs, and the stall dim is a dim, not motion.
- **Gold only for what is live.** A gold bud means an open claim, nothing
  else. A parked team's ghost and a stalled branch carry no gold.
- **One register.** Twigs stay unlabelled, because sessions are many and
  teams are few. Only branches and the root have names.

## Open questions for Josh

1. **The mockup's caution state paints the stalled branch orange and
   dashed.** SPEC says nothing is saturated and there is no orange anywhere.
   Should the tree only dim, leaving orange to the caution banner, or is
   orange a new rally-only colour?
2. **Does a stalled team keep its gold bud?** It still holds its claim, which
   is live, but it isn't moving.
3. **How does rally mode turn on?** By a key only, or by itself when a rally
   goes live (and back off when it ends)?
4. **Does the drive still open up with CPU in rally mode** (`drive.gd:249`
   reads Workspace), or should running jobs set the pace?
5. **What do the watchman and the lamplighter look like?** Do they appear on
   the tree as their own branches, or only in their instruments, as the mockup
   shows?
6. **Is "parked" final?** If a parked team can come back, its ghost revives
   on the same branch. Otherwise it fades out whole when the rally ends.

## Proposed stories

- **Tree source seam:** `tree.gd` reads a `source`, not the `Workspace`
  autoload, and today's behaviour is unchanged.
- **Rally records contract:** App-shaped team records from the feed, plus the
  `source_name` rules for an outage (works with the feed lane).
- **Rally mode toggle:** the key, the pref, the key card entry, and the swap
  on the stow fade.
- **Rally tree semantics:** claim → bud, job → heat, stall → dim, park →
  ghost, and the ghost rules for rally mode.
- **Session-keyed twigs:** a session that `--succeeds` regrows in its
  predecessor's place.
- **Rally labels:** `MARSHAL` at the root, the claim and elapsed line under
  each branch name, and the minute step in the crown's signature.
- **Scripted rally:** a fixture for the shots and the bench, with a re-bench
  of idle cost in rally mode.
