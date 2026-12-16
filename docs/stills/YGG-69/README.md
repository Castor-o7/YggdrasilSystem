# YGG-69: the voyage counter's percentage

Josh, 12-16: "It should be 0% on a fresh rally and 100% when it closes."

The rail's right end, top to bottom in strip.png:

| Still | Reads | When |
|---|---|---|
| closed_before | VOYAGE 0xB · 100% | berth: the last rally has arrived |
| fresh | VOYAGE 0xC · 0% | reopened, no stories yet |
| open | VOYAGE 0xC · 3 / 6 · 50% | under way; the % only rises unless a story is sent back |
| closed | VOYAGE 0xC · 100% | closed, whatever was left open |
| live | VOYAGE 0xE · 1 / 6 · 16% | the real ledger, 12-16 |

The first four are from the synthetic voyage and the last is from the live helper (read-only). They were made
off-display by `tools/voyage_probe.tscn` in a virtual KWin (`kwin_wayland --virtual`) under
`dbus-run-session` with its own XDG_RUNTIME_DIR.
