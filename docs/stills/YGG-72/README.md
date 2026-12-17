# YGG-72: a branch says its story on hover

Voyage 0xE, Leg 2 ("why"): words only when asked, one line at a time. The crown is unchanged
unasked (top). With the pointer on steely-ridge's bough (bottom), one line gives the title of the
story the team holds: "The scheduler names what it waits on". The line stands beside the pointer,
on the captions' plate, at the first spot (above right, above left, below right, below left) on
screen and clear of every name. Here that is above left, since above right would cover
VIBRANT-GULL. It fades in and out over 0.18 s and takes no input.

The titles and legs come from the helper: each claimed team's `story_title` from its story's
`new_story` record, its `leg` from RAL-212's `story_leg`, and the open rally's `legs`. The stars
and threads that use the legs are chipper-chipmunk's, once Josh picks a form.

Made off-display by `tools/hover_shot.gd` on the synthetic calm rally, in a virtual KWin with its own
XDG_RUNTIME_DIR and a scratch XDG_DATA_HOME. The pointer is set, not moved, because Wayland won't
warp it, so no cursor shows. Live, the helper read every claimed story's title from the service
(read-only); the service has no legs until RAL-212 is deployed.
