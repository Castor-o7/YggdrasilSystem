# YGG-71: the watchman names the longest-stuck team

Left to right in strip.png:
- none stuck: no line and a calm ring (no sweep)
- one stuck, "STUCK DEFT-PELICAN 7M": the ring sweeps its 2 min stuck over the 30 min stall window
- two stuck: the longest, "STUCK STEELY-RIDGE 42M", past the window, so the ring is full and caution
- live on 12-16: jade-blenny really stuck, "STUCK JADE-BLENNY 7M", with its sweep begun

The first three are the calm synthetic, frozen, with `effort.stuck_since_ms` set on its teams. The
last is the live helper, read-only. They were made off-display by `tools/stuck_probe.tscn` in a
virtual KWin (`kwin_wayland --virtual`) under `dbus-run-session` with its own XDG_RUNTIME_DIR.

Stuck is one rule in the helper (`Feed._stuck`), shared with the sap's bud (YGG-66): a claim, no
activity for 5+ min, and CPU known and under 0.2 cores. The disc's ring and its line both read it.
The ring used to follow the quietest claim, so it could warn while the line said nobody was stuck
(sent back, 12-16).
