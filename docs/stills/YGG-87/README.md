# YGG-87: the caretakers' state as the glyph cores' motion

Josh, 12-21 11:12: "lets use the animations on the glyph cores to indicate the state/work of the Lamplighter and
watchman. a very very slow ring indicates idle etc". The watchman's and the lamplighter's discs turn by their own
session's state (the feed's `caretakers`, PR #4). There's no new mark and no new words. Outside the warp only: as the
warp rises each state's pace eases to 1, so the warp's spin is exactly what it was.

**Josh picked tide (12-21, 17:50)**, and wants state shown visually, not as text: no state words on the
discs. "needs input" (YGG-89: a caretaker blocked on Josh) beckons in tide: 0.9x in one short step every 2.4 s, still
between, unlike job's swell. `picked-tide.mp4` / `picked-tide.png` show the pick across all five states. The other two
mappings stay in `SigilBlock.MOTIONS` for the record.

The pace multiplies every ring's speed. Today's rings take about 67 s, 2 min and 3 min a turn.

| Mapping | working | job (its own job runs) | idle | none / can't be woken |
|---|---|---|---|---|
| **tide** | 1.6×, steady | 0.9×, swelling and ebbing over 7 s | 0.12×, steady (arcs ~9 min a turn) | still |
| **tick** | 1.6×, steady | 0.9× in one short step every 2.4 s, still between | 0.12× | still |
| **inner** | 1.6×, all rings | the arcs ring alone at 1.6×, the outer two at idle's pace | 0.12× | still |

- `motion-all.mp4`: 14 s, all three side by side, one row per mapping, a disc per state.
- `motion-tide.mp4`, `motion-tick.mp4`, `motion-inner.mp4`: one row each.
- `still-*.png`: four seconds of frames averaged, so speed shows as blur: working smears, tick's job leaves
  stepped ghosts, inner's job blurs only the inner ring. Idle and none are both sharp in a still, but in motion idle
  is a slow drift and none is still.

Made off-display by `tools/motion_probe.tscn` with `--write-movie` in a virtual KWin (`kwin_wayland --virtual`)
under `dbus-run-session`, with its own XDG_RUNTIME_DIR and a scratch XDG_DATA_HOME. Headless, the probe checks:
- no state keeps the rings' own pace;
- idle is under an eighth of working;
- none and unreachable are still;
- every state at full warp is the warp's own spin;
- job's rate swings (rhythm, not speed alone).
