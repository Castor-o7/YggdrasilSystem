# How a "needs input" branch could be drawn: variants for Josh (12-21, not for main)

"Needs input" (YGG-89) is a session blocked until the operator acts. Today (#5) it draws still and
unlit, the same as idle. These are three ways to draw it, all on the live line of 12-21 14:58, where
glacial-serval is really in that state (YGG-87, claim held).

Each is shown on the B base, the calm thin branch with a travelling gold crest when active. There's
a still and a 10 s clip of each, plus one frame each on the C base (gold coil). `side-by-side.png`
shows all of them; for 1 and 3 it uses the frame where the pulse peaks.

| | What it does | How it differs from active (a crest travelling up) and idle (still) |
|---|---|---|
| today | still, unlit | the same as idle |
| 1 | The bud alone, amber (the caution tone), pulses slowly, once every 2.8 s; the branch stays calm. A claim's gold bud gives way to it. | Its colour sets it apart in a still, and it moves only at the tip. |
| 2 | A gold crest rises once, over 3 s, as the state comes in, then waits just under the tip, held. | In motion it never travels. In a still it looks like a moving crest stopped, so it's the weakest at a glance. |
| 3 | The whole hairline breathes together in amber, slowly, once every 4 s. | The branch changes colour, and it brightens and dims everywhere at once rather than travelling. |

Text: the existing second line reads `NEEDS INPUT · YGG-87` (or `NEEDS INPUT` without a claim) where
it would read the story. There are no other new words.

Rendered off-display (a nested virtual KWin, scratch XDG dirs) by
`YGG_SAP_VARIANT=B|C YGG_ASK_VARIANT=1|2|3 YGG_ENERGY_LINE=<line> godot res://tools/energy_probe.tscn`.
