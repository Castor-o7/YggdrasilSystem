# YGG-76: the trunk's service label

The watchman, from the 0xF triage (D): the trunk's MARSHAL label read like a team's. It had the same caps and
size as the marshal team's own node, MARSHAL · NO SESSION · MAR-10, in the same tree. The trunk is the service,
not a team, so it's now named as a service: `marshal service`, in lower case, right of the node, at 9 px against a
team's 10, dimmer, and never a team's bare name.

Josh picked this, plain, over a tagged `SERVICE · MARSHAL` left of the node. The tag and its switch are gone.

`plain.png` is around the node; `plain_wide.png` is the bottom of a 1440×900 window. They're on the live helper,
read-only, on 12-17.

`tools/trunk_label_probe.tscn` made them off-display, in a virtual KWin (`kwin_wayland --virtual`) under
`dbus-run-session` with its own XDG_RUNTIME_DIR. Headless, it checks four things:
- the service's size is under a team's;
- the tree is in rally mode;
- the trunk says `marshal service`;
- that's no team's name.
