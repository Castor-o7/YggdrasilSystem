# YGG-59: sigil cores on their ring's centre

Josh, 12-16: "the centering of some of the glyph cores is a little off center (chrono specifically)".

Each still is cropped about the drawn rings' centre, with a red cross through it. They were made
off-display by `tools/core_probe.tscn`, running in a virtual KWin (`kwin_wayland --virtual`) under
`dbus-run-session` with its own XDG_RUNTIME_DIR. `before-*` is main at f51a195; `after-*` is this
story.

Off-centre is the drawn core's box minus the drawn rings' box, from the pixels:

| Block | Before | After |
|---|---|---|
| chrono, rally mode | 17.0 px right, 3.5 px low | 0.0, 0.5 px high |
| chrono, plain | 1.0 px right, 3.5 px low | 0.0, 0.5 px high |
| watchman, lamplighter | numeral baseline at 0.35 × size, about 1 px low | rows centred by their glyphs |

The chrono's rally line ("RALLY 0xC · T+02:41 · SIM") is wider than the 81 px content square, and
the container grew rightward from its left edge. Its line boxes also carry the descender's room, so
the ink sat low.
