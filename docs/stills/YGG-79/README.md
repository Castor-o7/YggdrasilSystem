# YGG-79: a stale Marshal status is marked

From the watchman, after Marshal MAR-118 put the daemon's `current_task_at` on the roster. A team holding a claim
whose status is over 30 min old gets a mark with no words: a dim dot past its second line's outer end, and that line
a step dimmer. The status and its age are on the hover line only. A status the daemon gave no time for (an old shim
or daemon) is never called stale.

They're on the synthetic `stale_status` rally, which is calm plus these statuses:
- deft-pelican: set two hours ago, with its claim held, so marked;
- steely-ridge: five minutes ago;
- vibrant-gull: no daemon time.

The stills:
- `marked.png`: around DEFT-PELICAN's label, with the dot left of `DSM-125 P1 · 38M`. STEELY-RIDGE and BALMY-EARWIG
  are unmarked.
- `hover.png`: its hover line, `Ledger compaction keeps ever…  ·  DSM-125: reading the drift log, 2H 00M`.
- `marked_wide.png`: the whole 1440×900 window.

`tools/stale_status_probe.tscn` made them off-display, in a virtual KWin (`kwin_wayland --virtual`) under
`dbus-run-session` with its own XDG_RUNTIME_DIR. Headless, it runs 20 checks:
- the rule: stale only with a claim, a status and a daemon time over 30 min;
- the hover text: cut and aged;
- on the rally: the time reaches the team, only deft-pelican is marked, one dot, and no status words on the crown.
