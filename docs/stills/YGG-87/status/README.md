# YGG-87: each caretaker's own status, one line under its disc

The other half of YGG-87 that doesn't wait on Josh's motion pick. Under the WATCHMAN and LAMPLIGHTER discs, the first
caption line is that caretaker's own Marshal status, from the feed's `caretakers.{watchman,lamplighter}.status`
(helper `_caretakers`, main b202c320). The instrument's own lines follow it.
- **Style.** Caps, one line, the captions' 9 px. It's cut with an ellipsis to the disc's width and never wrapped. A
  leading "Watchman:" or "Lamplighter:" is dropped, since the disc already says it.
- **Stale.** A status is stale as a team's is (YGG-79): dated by the daemon and older than the tree's 30 min
  `STATUS_STALE_S`. It shows a step dimmer (`STALE_DIM`), with the tree's dot past its end. A status with no daemon
  time is never stale. A caretaker holds no claim to judge it by, so on watch its status is its work.
- **No line.** There is none while nobody is on watch (`state: none`), when the status is empty, or while Rally is
  unreachable: then the watchman's lines say why, and words from a lost read aren't shown.
- **Caption area.** `SigilBlock.CAPTION_DEPTH` grows from 58 to 71, so the ether stays out of the extra line.

The stills are on the synthetic calm rally. The watchman's status, "Watchman: reading #351 at 49c22391", is five
minutes old. The lamplighter's, "Lamplighter: Marshal roll to 84545be3 done, watching the pin check", is two hours
old.
- `discs.png`: the two discs with their lines, side by side. The lamplighter's line is cut and dotted.
- `wide.png`: the whole 1440×900 window.

`tools/caretaker_status_probe.tscn` made them off-display, in a virtual KWin (`kwin_wayland --virtual`) under
`dbus-run-session`, with its own XDG_RUNTIME_DIR and a scratch XDG_DATA_HOME. It passed its 12 checks, with 0 SCRIPT
ERRORs. Headless it runs 11: the rule (caps, own name dropped, fresh, stale and dimmer, none, empty, undated, one
line, cut to the disc) and the quiet rect's depth.
