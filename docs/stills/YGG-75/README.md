# YGG-75: the voyage hairline

The watchman passed this on from the lamplighter's 22:48 watch. The thin bracket over the ledger rail grew right
to left from the counter. At 70% it reached x≈603, under the trunk's MARSHAL label and across the ticker, so it
read as a frame, not as progress.

The bracket is gone. In its place is a hairline under the counter, the counter's own width, 6 px under its
baseline, that fills from left to right, so the words fill as the voyage goes:
- done over total as it stands, the counter's own figures;
- empty on a fresh rally;
- full in berth.

It stays inside the counter's reserved run at the right end, clear of the trunk and the ticker. Josh picked under
over beside (a fixed 72 px run left of the counter); beside and its switch are gone.

`strip.png` is the rail's right end, and `live_wide.png` the whole bottom of a 1440×900 window, with the trunk.

The strip runs top to bottom:
1. berth (the last rally at 100%);
2. fresh (0%);
3. under way (3 / 6 · 50%);
4. closed (100%);
5. live (0xF · 36 / 38 · 94%, the real ledger, 12-17).

The first four come from the synthetic voyage, and the last from the live helper, read-only.
`tools/voyage_probe.tscn` made them off-display, in a virtual KWin (`kwin_wayland --virtual`) under
`dbus-run-session` with its own XDG_RUNTIME_DIR. The probe also checks that the hairline's fill is done / total in
every reading.
