# YGG-73: a team waiting on someone isn't stuck; one age on the screen

The lamplighter's 19:18 watch, 12-16: the disc said "STUCK RUGGED-GULL 12M" while the tree said
"NO CHECK-IN · 36M" for the same team. rugged-gull was parked in a Marshal wait for Josh's pick.

Left to right in strip.png:
- none stuck: no line, calm ring
- one stuck: "STUCK DEFT-PELICAN", the name only
- two stuck: the longest, "STUCK STEELY-RIDGE", ring full past the window
- live, 19:2x: nobody stuck. rugged-gull, jade-blenny, chipper-chipmunk and sparkling-pronghorn are
  parked in a Marshal wait, so none of them is called stuck.

The ages were two clocks. The tree's line gives a claimed team an age: with a stall reason, the
time since its last ledger record (Rally's rule); without one, how long its claim is held. The
disc's age was the time since the team's last tool use (Marshal). These can't share a source,
since a ledger record and a tool call are different events. So the disc now names the team
without an age, and the tree keeps the only age on the screen. The ring still sweeps how long
the team has been stuck.

Made off-display by `tools/stuck_probe.tscn` in a virtual KWin under `dbus-run-session` with its
own XDG_RUNTIME_DIR. The live part is read-only.
