# YGG-88 variants: what the active flow looks like (for Josh to pick)

All four sit on top of YGG-88's gating (#5), which is unchanged: working or job flows, idle is still. They show
the same live line (12-21 11:24: seafaring-springbok idle, four teams working, glacial-serval running a job).
They were made off-display by `tools/energy_probe.tscn`, in a virtual KWin with its own XDG_RUNTIME_DIR and a
scratch XDG_DATA_HOME. Each passed 13 checks, with 0 SCRIPT or SHADER ERRORs.

- **PR as is** (`pr-*`): heat 0.8 (as before YGG-66), with the Swell in light_color (silver).
- **A, gold flow** (`A-*`): the same, but the Swell mixes toward gold. This is the smallest change.
- **B, gold crest** (`B-*`): an active branch stays calm and thin (heat 0.25). A narrow, full gold crest, about
  a sixth of the branch, travels root to tip, so the motion is the signal.
- **C, gold coil** (`C-*`): calm and thin as in B, with a fine thread in full gold_color winding round the hairline (10 turns
  per branch). Its turns run up the branch with the sap, brightest at the swell.

`side-by-side.png` shows four frames of each, 0.6 s apart. Each clip is 10 s at 5 fps.

Chosen with `YGG_SAP_VARIANT=A|B|C` (`tree.gd`'s `_variant` and the shader's `sap_style`). That switch is for
this comparison only. The pick goes into #5 as the default, and the switch comes out.
