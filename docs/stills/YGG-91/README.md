# YGG-91: no numerals in the watchman's and lamplighter's cores

Josh, 12-22 ~11:05: "Let's remove the numbers from the Watchman and Lamplighter Glyph cores, the HUD is already
feeling very text heavy when it is supposed to be a visual design communication based UI."

- **Watchman:** the waiting count and "WAITING · N READ" are gone. The core is the name, plus "RALLY DOWN" only while
  the rally is unreachable. The queue was already the arcs ring's: one arc per submission, light while it waits for a
  read, gold once read, thicker past 10 min unread. So nothing that waits loses its signal, and nothing new was added.
- **Lamplighter:** "lit / N" and "N DARK" are gone. The core is the name, and under it "ALL LIT" in gold while every
  lamp is lit, or "NO REPORT" / "REPORT QUIET". With a lamp dark the core says nothing: the dark lamp is on the outer
  ring, and its why is under the disc.
- **Left alone:** the lines under the discs: the watchman's story rows and STUCK line, and the lamplighter's dark-lamp
  rows, the "/TMP 2.2 / 17 GB · DISK 55%" gauge line and ON WATCH. They sit under the disc, not in the core.

`before-after.png`, left to right: watchman before and after, then lamplighter before and after. Each is from the live
helper (read-only), taken 12-22 by `tools/cores_shot.tscn` in a virtual KWin (`kwin_wayland --virtual`) under
`dbus-run-session`, with its own XDG_RUNTIME_DIR. "Before" is main at 4d66993 in a scratch worktree. `before/` and
`after/` hold the single shots. The headless watchman, lamplighter, core (14 checks, the core's ink centred within
1 px) and motion probes pass; none asserted on the removed strings.
