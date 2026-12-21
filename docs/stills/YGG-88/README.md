# YGG-88: an active team's branch carries the golden flow again

Josh, 12-21 11:16: "The active agents should have a glowing flowing energy coil that runs up the branch.
Currently, active branches are dark and boring." It's a regression. YGG-10 (12-15) ran a team's sap whenever
its job ran, at heat 0.8. YGG-66 (12-16) made both the sap and the heat follow the team's effort: its process
CPU (heat = CPU / 2 cores) and whether its tool-call clock moved. An agent thinking on the model uses no CPU
and makes no tool calls, so a working team drew dark and still.

Now the helper's one state rule (YGG-87, `Feed._state`) decides:
- **Active** (working or job): heat is at least 0.8 (`ACTIVE_HEAT`, a running job's heat before YGG-66).
  YGG-66's Swell sap always flows, at `SAP_FLOOR`'s light and at least 0.2 pulses a second
  (`ACTIVE_PULSE`). Effort only lifts it above that floor.
- **Idle** (or unreachable): still and unlit, with heat held under the bead's threshold.
- **A line without `state`** (a helper from before YGG-87): unchanged, the effort decides as before.

The Swell look, the bud (still the open claim), the ARCS lamps, the cores' warp spin and the discs are
untouched.

The stills all show the same live line (`yggrally --once`, 12-21 11:24, read-only): seafaring-springbok idle;
alpine-polecat, magenta-wrasse, petite-alder and sapphire-cove working; glacial-serval running a job.
- `main-a92f7cd9.png`: today's main. Every branch is dark (heat 0.00).
- `before-21c6d03.png`: the tree before YGG-66, for reference.
- `after.png`: this story. Active branches are as warm as before YGG-66, the idle one is calm.
- `clip.mp4`: 10 s of `after`, with the swell rising root to tip on the active branches.

Made off-display by `tools/energy_probe.tscn` in a virtual KWin (`kwin_wayland --virtual`) under
`dbus-run-session`, with its own XDG_RUNTIME_DIR and a scratch XDG_DATA_HOME. There were 0 SCRIPT ERRORs, and
the probe passed its 13 checks on the live line. Headless, on its built-in line, it runs 7 checks.
