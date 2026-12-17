# YGG-71: the watchman names the longest-stuck team

Left to right in strip.png: none stuck (no line, no filler), one stuck ("STUCK DEFT-PELICAN 7M"),
two stuck (the longest, "STUCK STEELY-RIDGE 42M"), and live on 12-16 (nobody stuck). The first three
are the calm synthetic, frozen, with `effort.stuck_since_ms` set on its teams. The last is the live
helper, read-only. They were made off-display by `tools/stuck_probe.tscn` in a virtual KWin
(`kwin_wayland --virtual`) under `dbus-run-session` with its own XDG_RUNTIME_DIR.

Stuck is one rule in the helper (`Feed._stuck`), shared with the sap's bud (YGG-66): a claim, no
activity for 5+ min, and CPU known and under 0.2 cores. The live still's orange outer ring is
the stall clock, which still follows the quietest claim against Rally's stall window. That is a
separate rule, and this story doesn't change it.
