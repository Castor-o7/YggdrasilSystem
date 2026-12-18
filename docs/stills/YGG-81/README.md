# YGG-81: a lamp for the Marshal pin check

From the watchman. jade-blenny's pin check (Rally RAL-241, `scripts/murph/marshal_pin_check.py`) checks every 15
minutes that the running Marshal is the deployed build. It writes `~/.local/state/marshal-pin-check/status.json`.
The lamplighter's health report (`helper/lamplighter_health.py`) reads that file and adds an eighth lamp, `pin-check`:
- **lit**: the file is fresh and `problems` is empty. Sessions on an older shim ("behind") don't darken it. The
  check's own `ok` is false for them, so the lamp goes by `problems`, not `ok`.
- **dark**: the reason is the first problem.
- **dark, stale**: the file is missing ("stale: no status file") or older than 30 minutes ("stale: last ran N min ago").

`behind`, `behind_overdue` and `notes` go into the report for the lamplighter alone, never to the cockpit. A dark
pin-check is the lamplighter's to raise: a caution with the problem, as any lamp of theirs.

The stills, from the synthetic rally:
- `calm_disc.png`: 8 / 8, all lit.
- `pin_check_disc.png`: 7 / 8, 1 dark, with `PIN-CHECK · THE RUNNING DAEMON IS…` under the disc.
- `pin_check_wide.png`: the whole 1440×900 window, with the full problem on the caution banner.

`tools/lamplighter_probe.tscn` made them off-display, in a virtual KWin (`kwin_wayland --virtual`) under
`dbus-run-session` with its own XDG_RUNTIME_DIR: "lamplighter_probe: PASS (0 failed)", with 0 SCRIPT ERROR.
