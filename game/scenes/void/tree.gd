extends Node2D
## Yggdrasil, live. The trunk is the machine. The one bright node above the
## rail is the operating system: a single node, because nobody wants to see
## the litany of services it runs. Each branch is an application you have
## open; each twig on it is one of that application's windows. The frontmost
## app carries a gold bud. Branches warm with the CPU they and their children
## burn. When an app quits its branch withers but stays, faint, so by evening
## the tree remembers the day: the last few apps that stayed a while. One
## that only passed through (a dialog, a launcher) fades out whole, and so
## does the oldest ghost when a newer one takes its place.
##
## The crown is a solid: branches leave the OS node in three dimensions,
## spread left to right and alternating in front of and behind the trunk,
## and are drawn through a simple perspective. Depth is one number per
## branch and every cue agrees with it: near branches are wider, brighter
## and crisp with larger names; far ones thin, dim and soft.
##
## Each branch is a Line2D of its own on one shared shader (bough.gdshader,
## 2026-09-15): the shader draws the hairline, its depth softness, the heat
## halo and the sap; the twigs, buds and names are drawn by hand on the
## crown above. Every branch is a node: addressable by name.
##
## The crown is drawn only when something moved (a tip by a third of a
## pixel, a twig grown, an app's heat, focus or life changed) and breathes
## by modulate; the two lights that do not breathe, the OS node's core and
## the frontmost bud's, sit on a node of their own. Redrawing it every
## frame, names shaped and all, cost a fifth of the cockpit's idle budget.

const OS_RISE := 96.0            # OS node this far above the bottom edge
const EL_MIN := deg_to_rad(18.0) # outermost branches lean this far above level
const EL_MAX := deg_to_rad(72.0) # the middle ones reach nearly straight up
const SPREAD := 0.92             # the crown's half-width across the screen, as a fraction of branch length
const BRANCH_MIN := 170.0
const BRANCH_MAX := 300.0
const BEND := 0.35               # how much a branch curves back toward up
const STEPS := 14
const TWIG_LEN := 46.0
const TWIG_FAN := deg_to_rad(84.0)
const TWIG_ROLL := deg_to_rad(35.0)  # the twig fan tilts this far out of the branch's plane
const MAX_TWIGS := 8
## Transitions (YGG-68), on multiples of Palette's 10 s breath, eased:
## a branch grows over GROW, then its bud, twigs and caption fade in over
## FADE; leaving, they fade first, then the stem draws back into the trunk.
## A state change (the second line, the bud, hiding, a plate) cross-fades
## over FADE. Slots glide on a critically damped spring (GLIDE, rad/s):
## settled in about 2 s, never past the mark.
const GROW := 2.5                # a quarter breath
const FADE := 1.25               # an eighth
const GLIDE := 3.3
const TURN := 1.2                # rad/s at most: a branch crossing the crown swings round, unhurried
const WITHER := 6.0              # seconds for a branch to fade after quit
const GHOST := 0.22              # how much of a withered branch remains
## Rally mode, the feed lost (YGG-30): the last known tree holds, still, at
## the ghost register's level once the outage is past its grace; a blip
## (Rally.failing false) holds it whole. FROZEN_BREATH is the breath it
## stops at.
const FROZEN := 0.45
const FROZEN_BREATH := 0.5
const MAX_GHOSTS := 5            # withered branches kept, the latest to quit; the rest fade out
const GHOST_STAY := 120.0        # seconds an app must have been open to leave a ghost
const LABEL_SIZE := 10
const ROOT_NAME := "MARSHAL"     # the root's name in rally mode; the OS node has none
## The trunk is the service, not a team (YGG-76): its name is said as a
## service, smaller and dimmer than any team's, so a team named the same
## can't be taken for it: "marshal service", lower case, right of the node
## (Josh's pick, plain over a tagged SERVICE · MARSHAL).
const ROOT_SIZE := 9

## Depth. The camera sits this far in front of the OS node (design px):
## a branch reaching toward it grows, one reaching away shrinks.
const CAM := 1100.0
const NEAR_WIDTH := 1.5
const FAR_WIDTH := 0.7
const UP := Vector3(0.0, 1.0, 0.0)

## What the tree draws: anything shaped like the Workspace autoload, with
## `apps` (id to an App-shaped record), `alive_apps()`, `source_name` and
## `clock`. The workspace unless told otherwise; set_source() swaps it.
var source: Node
## Rally mode (docs/rally-bridge/02-tree.md): the source is Rally and its
## records are teams. A bud is an open claim, the sap runs only while a job
## does, a stall dims, and a parked team stays a ghost until the close.
var _rally := false
## Below the bough shader's bead threshold (0.08): a team's warmth from
## recent records, with no job running, shows no sap.
const RALLY_REST_HEAT := 0.07
## The sap (YGG-66, voyage 0xE Leg 1): light rises root to tip in pulses.
## Their rate is the team's activity (active_frac: from PULSE_MIN to
## PULSE_MAX pulses a second at the tip), their light its process-tree
## CPU (CPU_FULL cores is full; a working team never below SAP_FLOOR). A
## team doing nothing is still. A claim with no activity for STUCK_AFTER
## seconds (the helper's rule, YGG-71) cools: its bud goes from gold
## toward the frame over COOL_OVER,
## and its sap thins with it. The trunk carries the sum of every branch.
## The pulse is a slow, wide swell (Josh's pick; the bead and the train
## drawn for him are on ygg/YGG-66-variants).
const PULSE_MIN := 0.08
const PULSE_MAX := 0.5
const CPU_FULL := 2.0
const SAP_FLOOR := 0.5
## An active team (YGG-88: the helper's state is working or job, its one
## rule, YGG-87) always carries the sap, at SAP_FLOOR's light and at least
## ACTIVE_PULSE pulses a second; its effort only lifts it. A thinking agent
## waits on the model at no CPU and between tool calls, so effort alone
## drew it dark. An idle team is still, whatever its effort.
const ACTIVE_PULSE := 0.2
## And its heat (the bough's warmth toward gold, its halo and glow) is at
## least ACTIVE_HEAT, a running job's heat before YGG-66 (YGG-10), so the
## golden flow is as present as it was then; an idle one's is held under
## the bead's threshold, as a team's with no job was.
const ACTIVE_HEAT := 0.8
## Variants for Josh (12-21, not for main): $YGG_SAP_VARIANT A, B or C.
## A: the flow in gold. B: the branch calm and thin, a gold crest carrying
## the light. C: a gold coil winding up the hairline. "" is the PR as is.
var _variant := OS.get_environment("YGG_SAP_VARIANT").to_upper()
## B and C keep an active branch calm and thin: the light is in the flow.
const VARIANT_HEAT := 0.25


## How a "needs input" branch is drawn, for Josh to pick (12-21, not for
## main): "" still and unlit as #5 has it; 1 the bud alone pulses slowly
## in caution amber; 2 a gold crest rises to the tip and is held there;
## 3 the whole hairline breathes slowly in caution amber.
var _ask_variant := OS.get_environment("YGG_ASK_VARIANT")
const ASK_RISE := 3.0       # 2: seconds for the crest to rise to the tip
const ASK_PULSE := 2.8      # 1: seconds a bud pulse takes
var _asks_layer: Node2D


func _asks(app) -> bool:
	return _rally and app != null and str(app.get("state")) == "needs input"


func _active_heat() -> float:
	return VARIANT_HEAT if _variant in ["B", "C"] else ACTIVE_HEAT
const STUCK_AFTER := 300.0
const COOL_OVER := 1200.0
const TRUNK_CPU_FULL := 4.0
var _trunk: Line2D
var _trunk_glow := 0.0
var _trunk_rate := 0.0
var _trunk_sap := 0.0
## Per-app drawing state, keyed by app id.
var _branches: Dictionary[String, Branch] = {}
var _font: Font
var _built_for := Vector2.ZERO
var _root := Vector2.ZERO
var _os := Vector2.ZERO
var _mat: ShaderMaterial
var _boughs: Dictionary[String, Line2D] = {}
var _laid: Array = []            # this frame's branches, far to near: [z, Branch, app, pts3, pts2, near, k, heat, bough]
var _crown: Node2D              # trunk, OS halos, twigs, bud halos, names; breathes by modulate
var _cores: Node2D              # the OS core and the frontmost bud's core; constant
## The captions, drawn above every bough, bud, glow and core (YGG-63), so a
## plated caption is never covered by another branch's bud. The crown fills
## _caption_ops as it draws; this node draws them.
var _captions: Node2D
var _caption_ops: Array = []
## The captions' places as _place_labels last gave them, [yielded, nudged,
## flipped, plated] (YGG-68): worked out only once the tree has settled, so
## no plate flickers mid-glide; each branch's caption eases to its place.
var _placed: Array = [{}, {}, {}, {}]
var _place_due := true
var _signature: Array = []      # what the crown was last drawn from
var _geom_key: Array = []       # what the boughs' geometry was last built from
const TIP_STEP := 0.3           # px a tip must move before the crown is redrawn
const BOUGH_SHADER := preload("res://shaders/bough.gdshader")
const BOUGH_PX := 14.0           # the Line2D's width: room for the halo
## Heat follows the app's CPU with inertia: the helper samples once a
## second and the raw samples are noisy; the halo and the sap must not.
const HEAT_TAU := 1.5
## Lifted light (Palette.lift, a plain screen): a soft round glow, baked
## once, laid under the OS node, the buds and the twig tips when the crown
## is drawn. No blur pass; the crown still redraws only on change.
var _bloom: Texture2D


## Azimuth turns about the trunk: 0 is right, PI/2 toward the viewer, PI
## left, negative behind. Elevation is above level.
class Branch:
	var az := PI / 2.0
	var az_target := PI / 2.0
	var el := 1.0
	var el_target := 1.0
	var growth := 0.0
	var life := 1.0
	var reach := 0.0               # length; frozen when the app quits
	var heat := 0.0                # CPU, eased
	var sap := 0.0                 # the bead's place along the branch, 0..1, integrated
	var twigs: Array[float] = []   # growth per twig
	var twig_names: Array[String] = []  # rally mode: the session on each twig, "" for one unnamed
	var origin := ""               # the id it first grew for; its slot follows this
	# YGG-68: the glide's velocities, and the fades.
	var az_v := 0.0
	var el_v := 0.0
	var reach_v := 0.0
	var reach_target := 0.0
	var show := 0.0                # bud, twigs and caption, in after the stem
	var bud_k := 0.0               # the bud, cross-faded on and off
	var dim_k := 0.0               # hidden, cross-faded
	var plate_k := 0.0             # its caption's plate, cross-faded
	var sub_now := ""              # the second line, and the one it replaces
	var sub_old := ""
	var sub_mix := 1.0             # 0 the old line, 1 the new
	var caution := false           # the second line in caution (no session), now and before
	var caution_old := false
	var cap_k := 0.0               # the caption, faded out to change sides or give way
	# YGG-66, the sap: its light and pulse rate (pulses a second at the
	# tip), eased; and how far a stuck claim's bud has cooled, 0..1.
	var glow := 0.0
	var rate := 0.0
	var cool := 0.0
	var ask_k := 0.0               # needs input, eased in over ASK_RISE (the variants)
	var flip_shown := false        # the side it stands on now
	var nudge := Vector2.ZERO      # its nudge, eased

	## Moving: on its way to its slot or its reach, or still growing or
	## drawing back. The captions wait for all of it.
	func gliding() -> bool:
		return az_v != 0.0 or el_v != 0.0 or reach_v != 0.0 \
			or az != az_target or el != el_target \
			or (reach_target > 0.0 and reach != reach_target) \
			or (growth > 0.0 and growth < 1.0)


func _ready() -> void:
	if source == null:
		source = Workspace
	_font = ThemeDB.fallback_font
	_bloom = _bloom_texture()
	_mat = ShaderMaterial.new()
	_mat.shader = BOUGH_SHADER
	_mat.set_shader_parameter("frame_color", Palette.color("frame"))
	_mat.set_shader_parameter("light_color", Palette.color("light"))
	_mat.set_shader_parameter("gold_color", Palette.color("core"))
	_mat.set_shader_parameter("sap_style", {"A": 1, "B": 2, "C": 3}.get(_variant, 0))
	add_to_group("hud_quiet")
	_trunk = Line2D.new()
	_trunk.name = "Trunk"
	_trunk.material = _mat
	_trunk.texture_mode = Line2D.LINE_TEXTURE_STRETCH
	_trunk.width = BOUGH_PX
	_trunk.set_instance_shader_parameter("bare", 1.0)
	_trunk.set_instance_shader_parameter("sap_glow", 0.0)
	add_child(_trunk)
	_crown = Node2D.new()
	_crown.name = "Crown"
	_crown.draw.connect(_draw_crown)
	add_child(_crown)
	_cores = Node2D.new()
	_cores.name = "Cores"
	_cores.draw.connect(_draw_cores)
	add_child(_cores)
	_asks_layer = Node2D.new()
	_asks_layer.name = "Asks"
	_asks_layer.draw.connect(_draw_asks)
	add_child(_asks_layer)
	_mat.set_shader_parameter("ask_style", int(_ask_variant) if _ask_variant.is_valid_int() else 0)
	_mat.set_shader_parameter("ask_color", Palette.color("caution"))
	_captions = Node2D.new()
	_captions.name = "Captions"
	_captions.draw.connect(_draw_captions)
	add_child(_captions)


func _process(dt: float) -> void:
	var s := get_viewport_rect().size
	if s != _built_for:
		_built_for = s
		_root = Vector2(s.x * 0.5, s.y)
		_os = Vector2(s.x * 0.5, s.y - OS_RISE)
	_sync(dt)
	_lay_out()
	_crown.modulate.a = 0.85 + 0.15 * _breath()
	if _ask_variant == "1":
		_asks_layer.queue_redraw()
	_hover(dt)


## Rally mode with the feed lost: the last known picture holds (Rally.frozen).
func _frozen() -> bool:
	return _rally and source.get("frozen") == true


## A team the frozen picture keeps as it was: alive when the feed was lost.
func _held(app) -> bool:
	return app != null and _frozen() and app.get("held") == true


## Alive, or held as alive by the frozen picture.
func _shown_alive(app) -> bool:
	return app != null and (app.alive or _held(app))


## The breath, stopped while the picture is frozen: stillness is the tell.
func _breath() -> float:
	return FROZEN_BREATH if _frozen() else Palette.breath()


## The frozen picture: nothing moves, grows, turns or flows. A held branch
## keeps its life through the grace, then dims to FROZEN; a branch that was
## already a ghost stays one.
func _sync_frozen(dt: float) -> void:
	var dim: bool = source.failing("service") if source.has_method("failing") else true
	for id in _branches:
		var b: Branch = _branches[id]
		var app = source.apps.get(id)
		if _held(app):
			b.life = move_toward(b.life, FROZEN if dim else 1.0, dt / FADE_FROZEN)


## Fold the workspace into drawing state: assign slots, grow, wither.
func _sync(dt: float) -> void:
	if _frozen():
		_sync_frozen(dt)
		return
	var alive: Array = source.alive_apps()
	if _rally:
		_succeed(alive)
	# Slots: spread evenly left to right as the old flat fan was, every
	# other one leaning behind the trunk and the rest toward the viewer, as
	# far as the leftover length allows. Order comes from a hash of the app
	# id, so Terminal grows on the same side of the tree every day; in rally
	# mode, of the id its branch first grew for, so a restarted session keeps
	# its predecessor's place.
	alive.sort_custom(func(a, b): return _slot_key(_origin(a.id)) < _slot_key(_origin(b.id)))
	var n := alive.size()
	for i in n:
		var app = alive[i]
		var t := 0.5 if n == 1 else float(i) / float(n - 1)
		var x := (t - 0.5) * 2.0 * SPREAD
		var y := sin(lerpf(EL_MIN, EL_MAX, 1.0 - absf(1.0 - 2.0 * t)))
		var z := sqrt(maxf(0.0, 1.0 - x * x - y * y)) * (-1.0 if i % 2 == 1 else 1.0)
		var az := atan2(z, x)
		var el := asin(clampf(y / Vector3(x, y, z).length(), -1.0, 1.0))
		var b: Branch = _branches.get(app.id)
		if b == null:
			b = Branch.new()
			b.az = az
			b.el = el
			b.sap = _slot_key(app.id)   # out of step with its neighbours
			b.origin = app.id
			b.reach = _length(app)
			_branches[app.id] = b
		b.az_target = az
		b.el_target = el
		b.reach_target = _length(app)
	var kept := _kept_ghosts()
	# A ghost left on a slot a live app now holds steps to the far side of
	# the trunk: the same place across the crown, the other depth. Slots
	# alternate front and back, so no live branch is there.
	for id in _branches:
		var app = source.apps.get(id)
		if app != null and app.alive:
			continue
		var g: Branch = _branches[id]
		for a in alive:
			var lb: Branch = _branches[a.id]
			if absf(angle_difference(g.az_target, lb.az_target)) < deg_to_rad(4.0) and absf(g.el_target - lb.el_target) < deg_to_rad(4.0):
				g.az_target = -g.az_target
				break
	for id in _branches:
		var b: Branch = _branches[id]
		var app = source.apps.get(id)
		var alive_now: bool = app != null and app.alive
		_glide(b, dt)
		_fade(b, id, app, alive_now, dt)
		var want_heat := _heat_of(app) if alive_now else 0.0
		b.heat = lerpf(b.heat, want_heat, 1.0 - exp(-dt / HEAT_TAU))
		# The bead advances by its speed each frame, so a change of pace
		# never moves it; it only walks faster.
		if (_effort(app) or _active(app)) and alive_now:
			var e := _sap_of(app)
			var ease := 1.0 - exp(-dt / HEAT_TAU)
			b.glow = lerpf(b.glow, e.x, ease)
			b.rate = lerpf(b.rate, e.y, ease)
			b.cool = lerpf(b.cool, _cool_of(app), ease)
			b.sap = fmod(b.sap + b.rate * dt, 1.0)
		else:
			b.glow = move_toward(b.glow, 0.0, dt / HEAT_TAU)
			b.cool = move_toward(b.cool, 0.0, dt / HEAT_TAU)
			b.sap = fmod(b.sap + (0.06 + 0.22 * b.heat) * dt, 1.0)
		if alive_now:
			b.life = minf(1.0, b.life + dt / (WITHER * 0.5))
			b.growth = minf(1.0, b.growth + dt / GROW)
			if b.growth >= 1.0:
				b.show = minf(1.0, b.show + dt / FADE)
			if _rally and not app.session_names.is_empty():
				_grow_named_twigs(b, app, dt)
				continue
			var want: int = mini(app.windows, MAX_TWIGS)
			while b.twigs.size() < want:
				b.twigs.append(0.0)
			for k in b.twigs.size():
				var g: float = b.twigs[k]
				b.twigs[k] = minf(1.0, g + dt / GROW) if k < want else maxf(0.0, g - dt / GROW)
			while b.twigs.size() > want and b.twigs[-1] <= 0.0:
				b.twigs.pop_back()
		else:
			b.life = maxf(GHOST if kept.has(id) else 0.0, b.life - dt / WITHER)
			for k in b.twigs.size():
				b.twigs[k] = maxf(0.0, b.twigs[k] - dt / GROW)
			# Leaving for good: the caption and bud fade, then the stem
			# draws back into the trunk. A ghost keeps its stem and name.
			if not kept.has(id):
				b.show = maxf(0.0, b.show - dt / FADE)
				if b.show <= 0.0:
					b.growth = maxf(0.0, b.growth - dt / GROW)
	# A branch drawn back to nothing is gone, bough and all; its app grows
	# a new one if it comes back.
	for id in _branches.keys():
		var app = source.apps.get(id)
		var gone: Branch = _branches[id]
		if (gone.growth > 0.0 and gone.life > 0.0) or (app != null and app.alive):
			continue
		_branches.erase(id)
		var bough: Line2D = _boughs.get(id)
		if bough != null:
			_boughs.erase(id)
			bough.queue_free()


## Rally mode: a session restarted with `rally-session --succeeds` comes
## back as a new team naming the one it succeeds. It takes over that
## team's branch, bough and slot; its own twig takes the predecessor's
## place in the fan and grows back from nothing there.
func _succeed(alive: Array) -> void:
	for app in alive:
		var old := str(app.succeeds)
		if old.is_empty() or old == app.id or not _branches.has(old):
			continue
		# `succeeds` can come a read after the session first appears, by
		# which time it has grown a young branch of its own: that one goes,
		# and the session takes its predecessor's as if it had come at once.
		if _branches.has(app.id):
			_drop_branch(app.id)
		var b: Branch = _branches[old]
		_branches.erase(old)
		_branches[app.id] = b
		var bough: Line2D = _boughs.get(old)
		if bough != null:
			_boughs.erase(old)
			_boughs[app.id] = bough
			bough.name = str(app.id).validate_node_name()
		var k := b.twig_names.find(old)
		if k >= 0:
			b.twig_names[k] = str(app.id)
			b.twigs[k] = 0.0


## Forget one branch, bough and all.
func _drop_branch(id: String) -> void:
	_branches.erase(id)
	var bough: Line2D = _boughs.get(id)
	if bough != null:
		_boughs.erase(id)
		bough.queue_free()
	_geom_key = []


## The id a branch first grew for, or the app's own.
func _origin(id: String) -> String:
	var b: Branch = _branches.get(id)
	return b.origin if b != null and not b.origin.is_empty() else id


## Rally mode with the roster read: one twig per session, keyed by name,
## so each keeps its place in the fan while it lives. A new session takes
## a withered place if there is one, else the next; sessions counted but
## not named fill unnamed twigs after them. A gone session's twig withers
## where it is; only withered twigs at the end are dropped.
func _grow_named_twigs(b: Branch, app, dt: float) -> void:
	var names: Array = []
	for n in app.session_names:
		if not str(n).is_empty() and not names.has(str(n)) and names.size() < MAX_TWIGS:
			names.append(str(n))
	var unnamed: int = clampi(app.windows - names.size(), 0, MAX_TWIGS - names.size())
	while b.twig_names.size() < b.twigs.size():
		b.twig_names.append("")
	var live := {}
	for n in names:
		var k := b.twig_names.find(n)
		if k < 0:
			k = _free_twig(b, names, live)
			if k < 0:
				continue
			b.twig_names[k] = n
		live[k] = true
	for k in b.twig_names.size():
		if unnamed <= 0:
			break
		if b.twig_names[k].is_empty() and not live.has(k):
			live[k] = true
			unnamed -= 1
	while unnamed > 0:
		var k := _free_twig(b, names, live)
		if k < 0:
			break
		b.twig_names[k] = ""
		live[k] = true
		unnamed -= 1
	for k in b.twigs.size():
		var g: float = b.twigs[k]
		b.twigs[k] = minf(1.0, g + dt / GROW) if live.has(k) else maxf(0.0, g - dt / GROW)
		if not live.has(k) and b.twigs[k] <= 0.0:
			b.twig_names[k] = ""
	while not b.twigs.is_empty() and b.twigs[-1] <= 0.0 and not live.has(b.twigs.size() - 1):
		b.twigs.pop_back()
		b.twig_names.pop_back()


## A place for a new session's twig: an unnamed one (grown while the
## roster went unread), else a withered one no living session holds, else a
## new one at the end while there are fewer than MAX_TWIGS, else the most
## withered of those still fading out (it starts over); -1 if every place is
## a living session's.
func _free_twig(b: Branch, names: Array, live: Dictionary) -> int:
	for k in b.twigs.size():
		if b.twig_names[k].is_empty() and not live.has(k):
			return k
	for k in b.twigs.size():
		if b.twigs[k] <= 0.0 and not live.has(k) and not names.has(b.twig_names[k]):
			return k
	if b.twigs.size() < MAX_TWIGS:
		b.twigs.append(0.0)
		b.twig_names.append("")
		return b.twigs.size() - 1
	var best := -1
	for k in b.twigs.size():
		if not live.has(k) and not names.has(b.twig_names[k]) and (best < 0 or b.twigs[k] < b.twigs[best]):
			best = k
	if best >= 0:
		b.twigs[best] = 0.0
	return best


## The ghosts that stay: of the quit apps that were open a while, the
## latest MAX_GHOSTS to go. Without a bound every dialog and launcher of
## the day left one, and by afternoon the crown was mostly ghosts. While
## the feed is lost (a helper respawning) every app has withered at once
## and would outrank the day's ghosts, which fade faster than the respawn
## comes back: the cap waits for the next sample instead.
func _kept_ghosts() -> Dictionary:
	if _rally:
		return _rally_ghosts()
	var dead: Array = []
	for id in _branches:
		var app = source.apps.get(id)
		if app == null or app.alive:
			continue
		var stay: float = app.gone - app.seen
		if app.launched <= 0.0:
			stay *= 60.0  # scripted day: a minute is an hour
		if stay >= GHOST_STAY:
			dead.append(app)
	dead.sort_custom(func(a, b): return a.gone > b.gone if a.gone != b.gone else a.id < b.id)
	var out := {}
	var cap := dead.size() if source.source_name == "none" else MAX_GHOSTS
	for i in mini(dead.size(), cap):
		out[dead[i].id] = true
	return out


## In rally mode a parked team stays a ghost however briefly it ran, and
## can revive on its branch, until the rally closes; then every ghost
## fades out whole (D11). While nothing reads the rally (source "none")
## the state is old, so the ghosts hold.
func _rally_ghosts() -> Dictionary:
	var out := {}
	var open := true
	if source.source_name != "none":
		var r = source.state.get("rally", {})
		open = r is Dictionary and bool(r.get("open", true))
	if not open:
		return out
	for id in _branches:
		var app = source.apps.get(id)
		if app != null and not app.alive:
			out[id] = true
	return out


const FADE_FROZEN := 1.5         # seconds to the frozen level


## Forget every branch, boughs and all (the shots tool, between the live
## frame and the scripted day).
func clear() -> void:
	_branches.clear()
	for bough in _boughs.values():
		bough.queue_free()
	_boughs.clear()
	_laid.clear()
	_geom_key = []
	_signature = []
	_placed = [{}, {}, {}, {}]
	_place_due = true


## Draw another source's records. Every branch is forgotten first: ids
## from one source mean nothing in another, and none may grow on as a ghost.
func set_source(s: Node, rally := false) -> void:
	if s == source and rally == _rally:
		return
	source = s
	_rally = rally
	clear()


## The gold bud: the frontmost app, or in rally mode a team's open claim.
func _bud(app) -> bool:
	if _rally:
		return _shown_alive(app) and not str(app.story).is_empty() and not _sessionless(app)
	return app.active


## Dimmed: a hidden app, or in rally mode a stalled or resting team, or
## one whose claim has no session on the roster.
func _dim(app) -> bool:
	if not _shown_alive(app):
		return false
	if _rally:
		return not str(app.stall).is_empty() or app.resting or _sessionless(app)
	return app.hidden


## Rally mode: a team holding a claim with no session on a fresh roster
## (YGG-46). It gets no bud, is dimmed, and says so in caution.
func _sessionless(app) -> bool:
	return _rally and app.get("sessionless") == true


## Rally mode with the helper's effort for this team (YGG-66).
func _effort(app) -> bool:
	return _rally and app != null and app.get("has_effort") == true


## Rally mode: the team is active by the helper's state (YGG-87, YGG-88):
## working, or its own job running.
func _active(app) -> bool:
	return _rally and app != null and str(app.get("state")) in ["working", "job"]


## A team's sap: x its light, y its pulse rate (pulses a second); zero
## when it does nothing. With the helper's state, an active team always
## flows and any other is still (YGG-88); a feed from before it has no
## state, and the effort alone decides, as it did.
func _sap_of(app) -> Vector2:
	var cpu: float = clampf(app.effort_cpu / CPU_FULL, 0.0, 1.0)
	var act: float = app.active_frac
	var on := _active(app)
	if not on and (not str(app.get("state")).is_empty() or (act <= 0.0 and cpu < 0.05)):
		return Vector2.ZERO
	var light := lerpf(SAP_FLOOR, 1.0, cpu) * (1.0 - 0.8 * _cool_of(app))
	var rate := lerpf(PULSE_MIN, PULSE_MAX, act)
	if on:
		rate = maxf(rate, ACTIVE_PULSE)
	return Vector2(light, rate)


## How far a stuck claim has cooled: 0 unless the helper calls it stuck
## (effort.stuck_since_ms, its one rule, shared with the watchman disc:
## a claim, quiet STUCK_AFTER seconds, CPU known and low, not resting),
## then from 0 to 1 over COOL_OVER after it became stuck.
func _cool_of(app) -> float:
	if not _effort(app) or app.stuck_since <= 0.0:
		return 0.0
	var since: float = Time.get_unix_time_from_system() - app.stuck_since - STUCK_AFTER
	return clampf(since / COOL_OVER, 0.0, 1.0)


## The heat the halo and the sap follow: the app's CPU, or in rally mode
## the team's, held under the bead's threshold unless a job runs. With
## the helper's effort, the team's process-tree CPU.
func _heat_of(app) -> float:
	if _active(app):
		return maxf(_active_heat(), clampf(app.effort_cpu / CPU_FULL, 0.0, 1.0))
	if _rally and app != null and not str(app.get("state")).is_empty():
		return minf(RALLY_REST_HEAT, clampf(app.effort_cpu / CPU_FULL, 0.0, 1.0) if _effort(app) else app.cpu)
	if _effort(app):
		return clampf(app.effort_cpu / CPU_FULL, 0.0, 1.0)
	var h := clampf(app.cpu, 0.0, 1.0)
	if _rally and not app.running:
		h = minf(h, RALLY_REST_HEAT)
	return h


static func _slot_key(id: String) -> float:
	return float(hash(id) % 100000) / 100000.0


## One step of a critically damped spring toward 0 (YGG-68): [x, v] for
## an offset `x` moving at `v`, after `dt`. Exact for any dt, so a slow
## frame never overshoots; it eases in and out, and never passes 0. Below
## `eps` both snap to 0, so a settled tree costs nothing.
static func _spring(x: float, v: float, dt: float, eps: float, vmax := INF) -> Array:
	var e := exp(-GLIDE * dt)
	var t := (v + GLIDE * x) * dt
	var v2 := (v - GLIDE * t) * e
	var x2 := (x + t) * e
	# A long way to go: at most vmax, still toward the mark, never past it.
	if absf(v2) > vmax:
		v2 = signf(v2) * vmax
		x2 = move_toward(x, 0.0, vmax * dt)
	if absf(x2) < eps and absf(v2) < eps * GLIDE:
		return [0.0, 0.0]
	return [x2, v2]


## Slots glide: angle, elevation and reach each on the spring.
func _glide(b: Branch, dt: float) -> void:
	var s := _spring(angle_difference(b.az_target, b.az), b.az_v, dt, 0.0005, TURN)
	b.az = b.az_target + s[0]
	b.az_v = s[1]
	s = _spring(b.el - b.el_target, b.el_v, dt, 0.0005, TURN)
	b.el = b.el_target + s[0]
	b.el_v = s[1]
	if b.reach_target > 0.0:
		s = _spring(b.reach - b.reach_target, b.reach_v, dt, 0.05)
		b.reach = b.reach_target + s[0]
		b.reach_v = s[1]


## State changes cross-fade over FADE (YGG-68): the bud, hiding, the
## plate, and the second line, old out as new comes in.
func _fade(b: Branch, id: String, app, alive_now: bool, dt: float) -> void:
	var step := dt / FADE
	b.ask_k = move_toward(b.ask_k, 1.0 if alive_now and _asks(app) and not _ask_variant.is_empty() else 0.0, dt / ASK_RISE)
	b.bud_k = move_toward(b.bud_k, 1.0 if alive_now and _bud(app) else 0.0, step)
	b.dim_k = move_toward(b.dim_k, 1.0 if app != null and _dim(app) else 0.0, step)
	# The caption's place, as last settled (_placed): it changes sides or
	# gives way by fading out and back, and a nudge eases. A plate fades.
	b.plate_k = move_toward(b.plate_k, 1.0 if _placed[3].has(id) else 0.0, step)
	var flip: bool = _placed[2].has(id)
	if _placed[0].has(id) or flip != b.flip_shown:
		b.cap_k = maxf(0.0, b.cap_k - step)
		if b.cap_k <= 0.0:
			b.flip_shown = flip
			b.nudge = _placed[1].get(id, Vector2.ZERO)
	else:
		b.cap_k = minf(1.0, b.cap_k + step)
	var want: Vector2 = _placed[1].get(id, Vector2.ZERO)
	b.nudge = want if b.nudge.distance_to(want) < 0.25 else b.nudge.lerp(want, 1.0 - exp(-GLIDE * dt))
	if app == null:
		return
	var line := _subline(app)
	var caution := _sessionless(app)
	if line != b.sub_now or caution != b.caution:
		b.sub_old = b.sub_now
		b.caution_old = b.caution
		b.sub_now = line
		b.caution = caution
		b.sub_mix = 0.0 if b.show > 0.0 else 1.0
	b.sub_mix = minf(1.0, b.sub_mix + step)


## Branch length grows with how long the app has been open: an hour is
## already most of the way, a working day is the full reach. A withered
## branch keeps the reach it had when its app quit (Branch.reach).
func _length(app) -> float:
	var hours := 0.0
	if app.launched > 0.0:
		hours = maxf(0.0, (Time.get_unix_time_from_system() - app.launched) / 3600.0)
	else:
		hours = source.clock / 60.0  # scripted day: a minute is an hour
	var k := clampf(log(1.0 + hours) / log(9.0), 0.0, 1.0)
	return lerpf(BRANCH_MIN, BRANCH_MAX, k)


static func _dir(az: float, el: float) -> Vector3:
	return Vector3(cos(el) * cos(az), sin(el), cos(el) * sin(az))


## Points along a branch, relative to the OS node, y up and z toward the
## viewer: leaves along `d0` and bends toward up as it goes.
static func _curve(d0: Vector3, length: float, growth: float) -> Array[Vector3]:
	var pts: Array[Vector3] = [Vector3.ZERO]
	var p := Vector3.ZERO
	var steps := maxi(1, int(ceil(STEPS * growth)))
	var seg := length / float(STEPS)
	for i in steps:
		var t := float(i + 1) / float(STEPS)
		var d := d0.lerp(UP, BEND * t).normalized()
		var part := seg if i < steps - 1 or growth >= 1.0 else seg * (STEPS * growth - float(steps - 1))
		p += d * part
		pts.append(p)
	return pts


## Perspective scale at a point: 1 in the plane of the OS node.
func _scale(p: Vector3) -> float:
	return CAM / (CAM - p.z)


func _project(p: Vector3) -> Vector2:
	return _os + Vector2(p.x, -p.y) * _scale(p)


## Lay every branch out and hand each its Line2D: points, width, and the
## per-instance values the shader lights it by. Far to near in the tree
## order so near ones cross over.
func _lay_out() -> void:
	var frame := Palette.color("frame")
	var light := Palette.color("light")
	var gold := Palette.color("core")
	var breathe := 0.85 + 0.15 * _breath()
	_mat.set_shader_parameter("breath", _breath())
	_mat.set_shader_parameter("headroom", Palette.headroom)
	_mat.set_shader_parameter("hair", Palette.hair)
	_mat.set_shader_parameter("lift", Palette.lift)
	# The geometry (curves, projection, order) is rebuilt only when a
	# branch has moved: its angles, growth or length. Heat, sap and the
	# breath are set every frame and cost nothing.
	var key: Array = [_os, Palette.hair, Palette.lift]
	for id in _branches:
		var b: Branch = _branches[id]
		var app = source.apps.get(id)
		if app == null:
			continue
		key.append([id, snappedf(b.az, 0.001), snappedf(b.el, 0.001), snappedf(b.growth, 0.005), snappedf(b.reach, 0.25)])
	if key != _geom_key:
		_geom_key = key
		_build_geometry()
	for entry in _laid:
		var b: Branch = entry[1]
		var app = entry[2]
		var bough: Line2D = entry[8]
		var heat := b.heat
		entry[7] = heat
		bough.set_instance_shader_parameter("heat", heat)
		bough.set_instance_shader_parameter("life", b.life)
		bough.set_instance_shader_parameter("active", b.bud_k)
		bough.set_instance_shader_parameter("hidden", b.dim_k)
		bough.set_instance_shader_parameter("sap", b.sap)
		bough.set_instance_shader_parameter("ask", b.ask_k)
		bough.set_instance_shader_parameter("sap_glow", b.glow if _effort(app) or _active(app) or b.glow > 0.0 else -1.0)
	_lay_trunk(get_process_delta_time())
	_redraw_crown_if_changed()
	# Captions are placed on the settled tree: never mid-glide.
	if _place_due and not _gliding():
		_place_due = false
		_placed = _place_labels()


## The trunk's sap: the sum of every branch's (YGG-66), rising from the
## root to the OS node. Still when the crew is.
func _lay_trunk(dt: float) -> void:
	var glow := 0.0
	var rate := 0.0
	var cpu := 0.0
	for entry in _laid:
		var b: Branch = entry[1]
		var app = entry[2]
		if not (_effort(app) or _active(app)) or not app.alive:
			continue
		cpu += app.effort_cpu
		rate += b.rate
		glow = maxf(glow, b.glow)
	if glow > 0.0:
		glow = lerpf(SAP_FLOOR, 1.0, clampf(cpu / TRUNK_CPU_FULL, 0.0, 1.0))
	var ease := 1.0 - exp(-dt / HEAT_TAU)
	_trunk_glow = lerpf(_trunk_glow, glow, ease)
	_trunk_rate = lerpf(_trunk_rate, clampf(rate, 0.0, 1.0), ease)
	if _trunk_glow < 0.005 and glow == 0.0:
		_trunk_glow = 0.0
	_trunk_sap = fmod(_trunk_sap + _trunk_rate * dt, 1.0)
	_trunk.visible = _trunk_glow > 0.0
	if _trunk.visible:
		_trunk.points = PackedVector2Array([_root, _os])
		_trunk.set_instance_shader_parameter("sap", _trunk_sap)
		_trunk.set_instance_shader_parameter("sap_glow", _trunk_glow)
		_trunk.set_instance_shader_parameter("near", 0.6)
		_trunk.set_instance_shader_parameter("px_width", _trunk.width)


## Any branch on its way to its slot.
func _gliding() -> bool:
	for id in _branches:
		if _branches[id].gliding():
			return true
	return false


func _build_geometry() -> void:
	_laid.clear()
	for id in _branches:
		var b: Branch = _branches[id]
		var app = source.apps.get(id)
		var bough := _bough(id)
		if app == null or b.growth <= 0.0:
			bough.visible = false
			continue
		var pts3 := _curve(_dir(b.az, b.el), b.reach, smoothstep(0.0, 1.0, b.growth) if b.growth < 1.0 else 1.0)
		var tip3: Vector3 = pts3[-1]
		var near := clampf(0.5 + 0.5 * tip3.z / BRANCH_MAX, 0.0, 1.0)
		var k := _scale(tip3)
		var pts := PackedVector2Array()
		for p in pts3:
			pts.append(_project(p))
		bough.visible = true
		bough.points = pts
		bough.width = BOUGH_PX * lerpf(0.8, 1.2, near) * (1.0 + Palette.lift)
		# Lifted, the glow fills the strip, and a round cap would fan it
		# out past the ends: they are square, and the shader fades them. A
		# faint lift keeps the round caps; its glow is too slight to fan.
		var cap := Line2D.LINE_CAP_NONE if Palette.lift >= 0.5 else Line2D.LINE_CAP_ROUND
		bough.begin_cap_mode = cap
		bough.end_cap_mode = cap
		bough.set_instance_shader_parameter("near", near)
		bough.set_instance_shader_parameter("px_width", bough.width)
		_laid.append([tip3.z, b, app, pts3, pts, near, k, b.heat, bough])
	_laid.sort_custom(func(p, q): return p[0] < q[0])
	for i in _laid.size():
		move_child(_laid[i][8], i)
	move_child(_crown, get_child_count() - 3)
	move_child(_cores, get_child_count() - 2)
	move_child(_captions, get_child_count() - 1)


## Redraw the crown only when what it shows has changed.
func _redraw_crown_if_changed() -> void:
	var sig: Array = [_os, _root, Palette.hair, Palette.lift]
	for entry in _laid:
		var b: Branch = entry[1]
		var app = entry[2]
		var pts: PackedVector2Array = entry[4]
		sig.append([app.id, app.name, (pts[-1] / TIP_STEP).round(), b.growth >= 1.0, b.twigs.duplicate(),
			snappedf(entry[7], 0.02), snappedf(b.life, 0.02), _bud(app), _dim(app), snappedf(entry[5], 0.02), _subline(app),
			snappedf(b.show, 0.02), snappedf(b.bud_k, 0.02), snappedf(b.ask_k, 0.02), snappedf(b.dim_k, 0.02), snappedf(b.plate_k, 0.02),
			snappedf(b.sub_mix, 0.02), snappedf(b.cap_k, 0.02), b.flip_shown, b.nudge.round(), snappedf(b.cool, 0.02)])
	if sig != _signature:
		_signature = sig
		_place_due = true
		_crown.queue_redraw()
		_cores.queue_redraw()
		_captions.queue_redraw()


## The warp's surge: a bead of light at `u` (0 root .. 1 bud) on every
## bough at once; below 0 there is none.
func set_surge(u: float) -> void:
	_mat.set_shader_parameter("surge", u)


func _bough(id: String) -> Line2D:
	var bough: Line2D = _boughs.get(id)
	if bough == null:
		bough = Line2D.new()
		bough.name = str(id).validate_node_name()
		bough.material = _mat
		bough.texture_mode = Line2D.LINE_TEXTURE_STRETCH
		bough.joint_mode = Line2D.LINE_JOINT_ROUND
		bough.begin_cap_mode = Line2D.LINE_CAP_ROUND
		bough.end_cap_mode = Line2D.LINE_CAP_ROUND
		bough.antialiased = false
		bough.set_instance_shader_parameter("sap", _slot_key(id))
		add_child(bough)
		move_child(_crown, get_child_count() - 3)
		move_child(_cores, get_child_count() - 2)
		move_child(_captions, get_child_count() - 1)
		_boughs[id] = bough
	return bough


## The trunk's name, as a service's (YGG-76): see ROOT_SIZE.
func _draw_root_label(c: CanvasItem, col: Color) -> void:
	c.draw_string(_font, _os + Vector2(16.0, 11.0), root_text(), HORIZONTAL_ALIGNMENT_LEFT, -1, ROOT_SIZE, col)


## What the trunk says in rally mode (YGG-76).
static func root_text() -> String:
	return ROOT_NAME.to_lower() + " service"


## Over the boughs: the trunk and OS halos, twigs, bud halos and names.
## Everything here breathes, by the crown's modulate.
func _draw_crown() -> void:
	var frame := Palette.color("frame")
	var light := Palette.color("light")
	var gold := Palette.color("core")
	var hair := Palette.hair
	var lift := Palette.lift
	var up := 1.0 + 1.2 * lift
	var c := _crown
	c.draw_line(_root, _os, Palette.dim(frame, 0.35 + 0.15 * lift), hair, true)
	c.draw_circle(_os, 18.0, Palette.dim(light, 0.05))
	c.draw_circle(_os, 9.0, Palette.dim(light, 0.14))
	if lift > 0.0:
		_glow(_os, 56.0, Palette.dim(light, 0.1 * lift))
		_glow(_os, 16.0, Palette.dim(light, 0.4 * lift))
	if _rally:
		_draw_root_label(c, Palette.dim(light, minf(1.0, 0.32 * up)))
	_quiet.clear()
	_caption_ops.clear()
	for entry in _laid:
		var b: Branch = entry[1]
		var app = entry[2]
		var pts3: Array[Vector3] = entry[3]
		var pts: PackedVector2Array = entry[4]
		var near: float = entry[5]
		var k: float = entry[6]
		if b.growth < 1.0 or b.show <= 0.0:
			continue
		var show := smoothstep(0.0, 1.0, b.show)
		# The twigs take this frame's heat, life, focus and hiding (all in
		# the signature), not the geometry's; the alpha is before the breath.
		var heat: float = entry[7]
		var col := frame.lerp(light, 0.4 * heat).lerp(gold, 0.5 * heat * heat)
		var alpha := lerpf(lerpf(0.16, 0.3, lift), 0.5, heat) * b.life
		var bud := b.bud_k
		var dim := b.dim_k
		alpha *= lerpf(1.0, 0.55, dim)
		alpha = maxf(alpha, 0.42 * bud)
		alpha = minf(1.0, alpha * lerpf(lerpf(0.5, 0.65, lift), 1.1, near))
		var tip3: Vector3 = pts3[-1]
		var tip := pts[-1]
		var d3 := (pts3[-1] - pts3[-2]).normalized()
		var dir := (pts[-1] - pts[-2]).angle()
		# Twigs: the app's windows, fanned about the tip in a tilted plane.
		var side := d3.cross(UP)
		side = Vector3.RIGHT if side.length() < 0.001 else side.normalized()
		var side2 := side.cross(d3).normalized()
		var fan_axis := (side2 * cos(TWIG_ROLL) + side * sin(TWIG_ROLL)).normalized()
		var count := b.twigs.size()
		# Lifted, the front app's fan of windows keeps up with its bough.
		var fan := 1.0 + 0.3 * lift * bud
		alpha *= show
		for j in count:
			var g: float = b.twigs[j]
			if g <= 0.0:
				continue
			var t := 0.5 if count == 1 else float(j) / float(count - 1)
			var a := (t - 0.5) * TWIG_FAN
			var end3 := tip3 + (d3 * cos(a) + fan_axis * sin(a)).normalized() * TWIG_LEN * g
			var end := _project(end3)
			c.draw_line(tip, end, Palette.dim(col, minf(1.0, alpha * (0.8 + 0.5 * lift) * fan)), lerpf(FAR_WIDTH, 1.0, near) * hair * fan, true)
			if g >= 1.0:
				var ke := _scale(end3)
				c.draw_circle(end, 2.6 * ke, Palette.dim(light, 0.07 * b.life * show))
				if lift > 0.0:
					_glow(end, 8.0 * ke, Palette.dim(light, 0.5 * lift * b.life * show))
				c.draw_circle(end, 1.0 * ke * (1.0 + 0.2 * lift), Palette.dim(light, (0.55 + 0.3 * lift) * b.life * show))
		# The tip: a bud, gold and haloed when the app is frontmost (in
		# rally mode, when the team holds a claim). A stalled claim's halo
		# is drawn with the cores instead: it keeps its bud, but not its
		# breath (D3), and the stillness is the tell.
		# The bud and the plain tip cross-fade (YGG-68).
		# A stuck claim's bud cools toward the frame, its halo thinning
		# (YGG-66): a stall read without words.
		var lit := bud * (1.0 - dim) * show
		if _ask_variant == "1":
			lit *= 1.0 - b.ask_k   # its gold bud gives way to the amber one (_draw_asks)
		if lit > 0.0:
			var warm := gold.lerp(frame, b.cool)
			var halo := lit * (1.0 - 0.6 * b.cool)
			c.draw_circle(tip, 9.0 * k, Palette.dim(warm, 0.10 * halo))
			if lift > 0.0:
				_glow(tip, (36.0 + 8.0 * lift) * k, Palette.dim(warm, (0.5 + 0.05 * lift) * lift * halo))
			c.draw_circle(tip, 4.5 * k, Palette.dim(Palette.emit(warm, 0.5), 0.22 * halo))
		var plain := (1.0 - bud) * show
		if plain > 0.0:
			if lift > 0.0:
				_glow(tip, 11.0 * k, Palette.dim(light, 0.5 * lift * b.life * plain))
			c.draw_circle(tip, 1.4 * k * (1.0 + 0.2 * lift), Palette.dim(light, 0.6 * b.life * plain))
		# The name, thin and uppercase, set off the tip on the branch's side;
		# nearer names are a little larger; lifted, brighter.
		var cap := b.cap_k * show if _rally else show
		if cap <= 0.0:
			continue
		var lab: Dictionary = _label(entry, b.flip_shown and _rally)
		if _rally:
			lab.at += b.nudge
			lab.sub_at += b.nudge
			lab.rect.position += b.nudge
		_quiet.append(lab.rect)
		# Nowhere clear of the branches (YGG-53): the caption stands on a
		# dark plate, so a line behind it doesn't run through the words.
		if b.plate_k > 0.0:
			_caption_ops.append(["rect", lab.rect.grow(PLATE_PAD), Palette.dim(Palette.color("ground"), PLATE_ALPHA * b.life * b.plate_k * cap)])
		var label_alpha := lerpf(0.3, 0.7, bud) * b.life * lerpf(0.6, 1.0, near)
		# A claim with no session is a warning, never too faint to read
		# (YGG-48): far or near, it reads alike.
		if _sessionless(app):
			label_alpha = maxf(label_alpha, 0.62 * b.life)
		# A hidden app's name is lifted less: it stays a step below.
		label_alpha = minf(1.0, label_alpha * lerpf(up, 1.0 + 0.5 * lift, dim)) * cap
		_caption_ops.append(["text", lab.at, lab.text, lab.px, Palette.dim(light, label_alpha)])
		# Rally mode: a second line, smaller and a step below, saying what
		# the team holds, or why it holds nothing. A new line cross-fades
		# with the one it replaces (YGG-68).
		var caution := Palette.color("caution")
		# A stale status (YGG-79) dims the second line a step and marks it with
		# a dot; a claim with no session says more, and keeps its caution.
		var stale: bool = lab.mark != Vector2.INF and not b.caution
		var sub_alpha := label_alpha * 0.75 * (STALE_DIM if stale else 1.0)
		if not lab.sub.is_empty() and b.sub_mix > 0.0:
			var sub_col := caution if b.caution else light
			_caption_ops.append(["text", lab.sub_at, lab.sub, lab.sub_px, Palette.dim(sub_col, sub_alpha * b.sub_mix)])
		if stale:
			var mark: Vector2 = lab.mark + b.nudge
			_caption_ops.append(["dot", mark, MARK_R, Palette.dim(light, sub_alpha)])
		if not b.sub_old.is_empty() and b.sub_mix < 1.0:
			var ow := _font.get_string_size(b.sub_old, HORIZONTAL_ALIGNMENT_LEFT, -1, lab.sub_px).x
			var at := Vector2(lab.x if lab.right else lab.x - ow, lab.sub_at.y)
			var old_col := caution if b.caution_old else light
			_caption_ops.append(["text", at, b.sub_old, lab.sub_px, Palette.dim(old_col, label_alpha * 0.75 * (1.0 - b.sub_mix))])
	_captions.queue_redraw()


## A branch's twig ends on screen, as the crown draws them: the app's
## windows (in rally mode its sessions) fanned about the tip.
func _twig_ends(entry: Array) -> PackedVector2Array:
	var b: Branch = entry[1]
	var pts3: Array[Vector3] = entry[3]
	var out := PackedVector2Array()
	var tip3: Vector3 = pts3[-1]
	var d3 := (pts3[-1] - pts3[-2]).normalized()
	var side := d3.cross(UP)
	side = Vector3.RIGHT if side.length() < 0.001 else side.normalized()
	var fan_axis := (side.cross(d3).normalized() * cos(TWIG_ROLL) + side * sin(TWIG_ROLL)).normalized()
	var count := b.twigs.size()
	for j in count:
		var g: float = b.twigs[j]
		if g <= 0.0:
			continue
		var t := 0.5 if count == 1 else float(j) / float(count - 1)
		var a := (t - 0.5) * TWIG_FAN
		out.append(_project(tip3 + (d3 * cos(a) + fan_axis * sin(a)).normalized() * TWIG_LEN * g))
	return out


## Every visible line of the crown, as [a, b] pairs: each grown branch's
## bough and its twigs (YGG-53: a caption keeps off them).
func _crown_segments() -> Array:
	var out := []
	for entry in _laid:
		if entry[1].growth < 1.0:
			continue
		var pts: PackedVector2Array = entry[4]
		for i in range(pts.size() - 1):
			out.append([pts[i], pts[i + 1]])
		for e in _twig_ends(entry):
			out.append([pts[-1], e])
	return out


static func _seg_hits_rect(a: Vector2, b: Vector2, r: Rect2) -> bool:
	if maxf(a.x, b.x) < r.position.x or minf(a.x, b.x) > r.end.x \
			or maxf(a.y, b.y) < r.position.y or minf(a.y, b.y) > r.end.y:
		return false
	if r.has_point(a) or r.has_point(b):
		return true
	var c := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	for i in 4:
		if Geometry2D.segment_intersects_segment(a, b, c[i], c[(i + 1) % 4]) != null:
			return true
	return false


static func _crosses(rect: Rect2, segs: Array) -> bool:
	for s in segs:
		if _seg_hits_rect(s[0], s[1], rect):
			return true
	return false


## How far a branch's twigs reach, 0..1 (0 with none).
static func _reach(b: Branch) -> float:
	var reach := 0.0
	for g in b.twigs:
		reach = maxf(reach, g)
	return reach


## The point a branch's caption stands beside: its twigs' tip, or its own.
func _label_end(entry: Array) -> Vector2:
	var pts: PackedVector2Array = entry[4]
	return pts[-1] + (pts[-1] - pts[-2]).normalized() * TWIG_LEN * float(entry[6]) * _reach(entry[1])


## Whether no other branch's end is nearer `rect` than its own (YGG-56):
## a caption nearer another's end reads as that one's.
static func _own_nearest(rect: Rect2, id: String, ends: Dictionary) -> bool:
	var mine := _rect_dist(rect, ends[id])
	for other in ends:
		if other != id and _rect_dist(rect, ends[other]) < mine:
			return false
	return true


static func _rect_dist(r: Rect2, p: Vector2) -> float:
	return Vector2(maxf(maxf(r.position.x - p.x, p.x - r.end.x), 0.0),
		maxf(maxf(r.position.y - p.y, p.y - r.end.y), 0.0)).length()


## The captions as last drawn, in the crown's coordinates (YGG-51).
var _quiet: Array[Rect2] = []


## Where the ether keeps quiet (YGG-51): each caption the crown last drew,
## in canvas coordinates. None while the tree isn't shown.
func quiet_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	if not is_visible_in_tree() or modulate.a <= 0.01:
		return out
	var xf := _crown.get_global_transform_with_canvas()
	for r in _quiet:
		out.append(xf * r)
	return out


## Where a branch's name goes, and in rally mode its second line: the
## text, its size and place, and the rect both take.
##
## One rule for every branch (YGG-48): the name stands beside the branch's
## end, on the side it leans (right when upright), a small gap out; the
## end is the tip of its twigs, or the branch's own tip when it has none,
## so a team with no session sits as tight to its node as any other. The
## name sits just above the end's line, the second line just below it, and
## both align on the side facing the node.
const LABEL_GAP := 7.0
func _label(entry: Array, flip := false) -> Dictionary:
	var b: Branch = entry[1]
	var app = entry[2]
	var pts: PackedVector2Array = entry[4]
	var k: float = entry[6]
	var tip := pts[-1]
	var d2 := (pts[-1] - pts[-2]).normalized()
	var text: String = str(app.name).to_upper()
	var px := clampi(roundi(LABEL_SIZE * k), 8, 12)
	var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var sub := _subline(app)
	var sub_px := maxi(7, px - 2)
	var sub_w := _font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, sub_px).x if not sub.is_empty() else 0.0
	var reach := _reach(b)
	var end := _label_end(entry)
	# A fan of twigs spreads sideways: the name clears its outer twig.
	var spread := TWIG_LEN * k * reach * sin(TWIG_FAN * 0.5) if b.twigs.size() > 1 else 0.0
	var right := (d2.x >= 0.0) != flip
	var x := end.x + (LABEL_GAP + spread) * (1.0 if right else -1.0)
	var at := Vector2(x if right else x - w, end.y - 2.0)
	var sub_at := Vector2(x if right else x - sub_w, end.y + sub_px + 2.0)
	var rect := Rect2(at - Vector2(0.0, px), Vector2(w, px + 3.0))
	if not sub.is_empty():
		rect = rect.merge(Rect2(sub_at - Vector2(0.0, sub_px), Vector2(sub_w, sub_px + 3.0)))
	# A status gone stale while the claim is held (YGG-79): a dot past the
	# second line's outer end, inside the caption's rect so placement sees it.
	var mark := Vector2.INF
	if not sub.is_empty() and _rally and status_stale(app, Time.get_unix_time_from_system()):
		var gap := MARK_GAP + MARK_R
		mark = Vector2(sub_at.x + sub_w + gap if right else sub_at.x - gap, sub_at.y - sub_px * 0.35)
		rect = rect.merge(Rect2(mark - Vector2(MARK_R, MARK_R), Vector2(MARK_R, MARK_R) * 2.0))
	return {"text": text, "at": at, "px": px, "sub": sub, "sub_at": sub_at, "sub_px": sub_px, "rect": rect,
		"x": x + (b.nudge.x if _rally else 0.0), "right": right, "mark": mark}


## Rally mode: names that would sit over another's give way. A ghost yields
## to a live team, and of two alike the farther yields. Out of rally mode
## names are left as they always were.
func _yielded_labels() -> Dictionary:
	return _place_labels()[0]


## Where each name goes in rally mode: [hidden, nudged, flipped, plated],
## ids to true (nudged: ids to an offset). Names are placed nearest and live
## first. A live name tries its own side first, then moved up or down by its
## own height, up to NUDGES steps either way, then the same on the other
## side of its end (YGG-53). It takes the first place clear of the names
## already placed and of every line of the crown; if none is clear of the
## lines, the first clear of the names, on a dark plate. Every place it
## takes stays within a step of its end and nearer its own end than any
## other branch's (YGG-56): a caption carried off reads as another's. A live team's name
## is never hidden for want of room, since nothing on screen goes
## unexplained. A ghost's name only gives way: it is a memory, and moving
## it would put it beside a branch not its own; crossed, it gets a plate.
const NUDGES := 1
const PLATE_PAD := 3.0
const PLATE_ALPHA := 0.85
func _place_labels() -> Array:
	var out := {}
	var nudged := {}
	var flipped := {}
	var plated := {}
	if not _rally:
		return [out, nudged, flipped, plated]
	var segs := _crown_segments()
	var ends := {}
	for entry in _laid:
		if entry[1].growth >= 1.0:
			ends[entry[2].id] = _label_end(entry)
	var shown: Array = []   # [rank, rect, id], drawn ones
	var ranked: Array = []
	for entry in _laid:
		var b: Branch = entry[1]
		if b.growth < 1.0:
			continue
		var app = entry[2]
		ranked.append([(2.0 if _shown_alive(app) else 0.0) + float(entry[5]), entry, app.id])
	ranked.sort_custom(func(p, q): return p[0] > q[0])
	for r in ranked:
		var app = source.apps.get(r[2])
		var live := _shown_alive(app)
		var steps: Array = [0.0]
		if live:
			for i in range(1, NUDGES + 1):
				steps.append(-float(i))
				steps.append(float(i))
		var sides := [false, true] if live else [false]
		var fallback := []   # [rect, offset, flip]: clear of names, not of lines
		var placed := false
		for flip in sides:
			var base: Rect2 = _label(r[1], flip).rect
			for st in steps:
				var off := Vector2(0.0, st * base.size.y)
				var rect := Rect2(base.position + off, base.size)
				if _overlaps(rect.grow(2.0), shown) or not _own_nearest(rect, r[2], ends):
					continue
				if _crosses(rect.grow(1.0), segs):
					if fallback.is_empty():
						fallback = [rect, off, flip]
					continue
				_settle_label(r, rect, off, flip, shown, nudged, flipped)
				placed = true
				break
			if placed:
				break
		if not placed and not fallback.is_empty():
			_settle_label(r, fallback[0], fallback[1], fallback[2], shown, nudged, flipped)
			plated[r[2]] = true
			placed = true
		# Crowded: at its own place, on a plate, so long as no name is there.
		if not placed:
			var home: Rect2 = _label(r[1]).rect
			if not _overlaps(home.grow(2.0), shown):
				_settle_label(r, home, Vector2.ZERO, false, shown, nudged, flipped)
				plated[r[2]] = true
				placed = true
		if not placed:
			out[r[2]] = true
	return [out, nudged, flipped, plated]


func _settle_label(r: Array, rect: Rect2, off: Vector2, flip: bool, shown: Array, nudged: Dictionary, flipped: Dictionary) -> void:
	shown.append([r[0], rect.grow(2.0), r[2]])
	if off != Vector2.ZERO:
		nudged[r[2]] = off
	if flip:
		flipped[r[2]] = true


static func _overlaps(rect: Rect2, shown: Array) -> bool:
	for s in shown:
		if rect.intersects(s[1]):
			return true
	return false


## A team's second line, uppercase as its name: the claim and how long it
## has held it; or the stall and how long since its last record; resting;
## parked, and when; running a job with no claim; or idle (YGG-44). A
## claim with no session on a fresh roster reads NO SESSION · the story; a
## claim held while resting, RESTING · the story (YGG-46).
## Minutes step once a minute (the crown's signature carries the line).
## Out of rally mode, or while nothing reads the rally, there is none.
func _subline(app) -> String:
	if not _rally or source.source_name == "none":
		return ""
	var now := Time.get_unix_time_from_system()
	if not app.alive:
		var at: float = now - (source.clock - app.gone)
		return "PARKED %s" % _clock_time(at)
	var story := str(app.story).to_upper()
	if not story.is_empty() and app.part > 0:
		story += " P%d" % app.part
	if _asks(app) and not _ask_variant.is_empty():
		return "NEEDS INPUT" if story.is_empty() else "NEEDS INPUT · %s" % story
	if _sessionless(app):
		return "NO SESSION · %s" % story
	if not str(app.stall).is_empty():
		var why := Rally.stall_words(str(app.stall))
		return why if app.last_record <= 0.0 else "%s · %s" % [why, _span(now - app.last_record)]
	if not story.is_empty():
		if app.resting:
			return "RESTING · %s" % story
		var held := " · %s" % _span(now - app.claim_since) if app.claim_since > 0.0 else ""
		return "%s%s" % [story, held]
	if app.resting:
		return "RESTING"
	return "RUNNING" if app.running else "IDLE"


## Whole minutes, as 7M or 2H 05M; past two days 28D 22H (Rally.span).
static func _span(seconds: float) -> String:
	return "0M" if seconds < 60.0 else Rally.span(seconds)


## The local wall clock at a unix time, as 13:02.
static func _clock_time(unix: float) -> String:
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var t := Time.get_datetime_dict_from_unix_time(int(unix) + bias)
	return "%02d:%02d" % [t.hour, t.minute]


## A soft round light of `radius` on the crown, `color` its centre.
func _glow(at: Vector2, radius: float, color: Color) -> void:
	_crown.draw_texture_rect(_bloom, Rect2(at - Vector2(radius, radius), Vector2(radius, radius) * 2.0), false, color)


## The bloom: white at the centre, falling off about as a Gaussian does
## (a third of the radius is its width), to nothing at the edge.
static func _bloom_texture() -> Texture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.12, 0.25, 0.4, 0.55, 0.75, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 1.0), Color(1, 1, 1, 0.78), Color(1, 1, 1, 0.45),
		Color(1, 1, 1, 0.2), Color(1, 1, 1, 0.08), Color(1, 1, 1, 0.02), Color(1, 1, 1, 0.0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 64
	t.height = 64
	return t


## A stalled claim's bud halo, as the crown draws a bud's, but still: on
## the cores, at the crown's mean breath.
func _stilled_halo(tip: Vector2, k: float, on := 1.0) -> void:
	var gold := Palette.color("core")
	var lift := Palette.lift
	var still := 0.925 * on
	_cores.draw_circle(tip, 9.0 * k, Palette.dim(gold, 0.10 * still))
	if lift > 0.0:
		var r := (36.0 + 8.0 * lift) * k
		_cores.draw_texture_rect(_bloom, Rect2(tip - Vector2(r, r), Vector2(r, r) * 2.0), false,
			Palette.dim(gold, (0.5 + 0.05 * lift) * lift * still))
	_cores.draw_circle(tip, 4.5 * k, Palette.dim(Palette.emit(gold, 0.5), 0.22 * still))


## The lights that do not breathe: the OS node's core and the frontmost bud's.
## The captions as the crown laid them out, plates first under their text.
func _draw_captions() -> void:
	for op in _caption_ops:
		if op[0] == "rect":
			_captions.draw_rect(op[1], op[2])
		elif op[0] == "dot":
			_captions.draw_circle(op[1], op[2], op[3])
		else:
			_captions.draw_string(_font, op[1], op[2], HORIZONTAL_ALIGNMENT_LEFT, -1, op[3], op[4])
	if _hover_k > 0.0 and not _hover_text.is_empty():
		var k := smoothstep(0.0, 1.0, _hover_k)
		_captions.draw_rect(_hover_rect().grow(PLATE_PAD), Palette.dim(Palette.color("ground"), PLATE_ALPHA * k))
		_captions.draw_string(_font, _hover_at, _hover_text, HORIZONTAL_ALIGNMENT_LEFT, -1, HOVER_SIZE,
			Palette.dim(Palette.color("light"), 0.85 * k))


## Rally mode, on demand (voyage 0xE, YGG-72): a pointer near a branch shows
## one line, the title of the story its team holds, beside the pointer; it
## fades in, follows, and fades out when the pointer leaves. Nothing else
## is said, and nothing is said unasked. It takes no input.
const HOVER_PX := 12.0           # how near a bough, twig or tip the pointer must be
const HOVER_FADE := 0.18         # seconds to fade in or out
const HOVER_SIZE := 11
const HOVER_CHARS := 72          # a longer title is cut, with an ellipsis
const STATUS_CHARS := 40         # a status on the hover line is cut to this (YGG-79)
const TITLE_MIN_CHARS := 24      # the title keeps at least this beside a status
const STATUS_STALE_S := 1800.0   # a status older than this, with a claim held, is marked
const MARK_R := 1.6              # the stale mark's dot
const MARK_GAP := 4.0            # between the second line and the dot
const STALE_DIM := 0.6           # the second line's alpha, a step down, while marked
const HOVER_OFFSET := Vector2(14.0, -10.0)
var _hover_id := ""
var _hover_k := 0.0
var _hover_text := ""
var _hover_at := Vector2.ZERO
## Where the pointer is, for probes and stills: a Vector2 in the crown's
## coordinates stands in for the pointer; null reads the real one.
var pointer = null


func _hover(dt: float) -> void:
	var id := ""
	var text := ""
	var m: Vector2 = pointer if pointer is Vector2 else _captions.get_local_mouse_position()
	var in_view := pointer is Vector2 \
			or get_viewport().get_visible_rect().has_point(get_viewport().get_mouse_position())
	if _rally and is_visible_in_tree() and in_view:
		var hit := hover_at(m)
		if not hit.is_empty():
			id = hit[0]
			text = hit[1]
	var was_k := _hover_k
	var was_at := _hover_at
	var was_text := _hover_text
	if not id.is_empty():
		_hover_id = id
		_hover_text = text
		_hover_k = minf(1.0, _hover_k + dt / HOVER_FADE)
	else:
		_hover_k = maxf(0.0, _hover_k - dt / HOVER_FADE)
		if _hover_k == 0.0:
			_hover_id = ""
			_hover_text = ""
	if _hover_k > 0.0 and not id.is_empty():
		_hover_at = _hover_place(m)
	if _hover_k != was_k or _hover_at != was_at or _hover_text != was_text:
		_captions.queue_redraw()


## The branch under `p` (crown coordinates) with a titled story, nearest
## first, as [id, its hover line]; [] for none. Grown, shown branches only.
func hover_at(p: Vector2) -> Array:
	var best := HOVER_PX
	var out := []
	for entry in _laid:
		var b: Branch = entry[1]
		var app = entry[2]
		if b.growth < 1.0 or b.show < 0.5 or not _rally:
			continue
		var title := str(app.get("story_title")) if "story_title" in app else ""
		if title.is_empty():
			continue
		var pts: PackedVector2Array = entry[4]
		var d := INF
		for i in range(pts.size() - 1):
			d = minf(d, p.distance_to(Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1])))
		for e in _twig_ends(entry):
			d = minf(d, p.distance_to(Geometry2D.get_closest_point_to_segment(p, pts[-1], e)))
		if d <= best:
			best = d
			var status := str(app.get("status")) if "status" in app else ""
			var at := float(app.get("status_at")) if "status_at" in app else 0.0
			var age := Time.get_unix_time_from_system() - at if at > 0.0 else -1.0
			out = [str(app.id), hover_text(title, status, age)]
	return out


## The hover line with the team's Marshal status after the title (YGG-79):
## TITLE  ·  STATUS, ITS AGE. No age when the daemon gave no time. The status
## is cut to STATUS_CHARS and the title to what's left of HOVER_CHARS.
static func hover_text(title: String, status := "", age_s := -1.0) -> String:
	var st := _one_line(status)
	if st.is_empty():
		return hover_line(title)
	var tail := "  ·  " + _cut(st, STATUS_CHARS) + ("" if age_s < 0.0 else ", " + _span(age_s))
	return _cut(_one_line(title), maxi(TITLE_MIN_CHARS, HOVER_CHARS - tail.length())) + tail


## Whether a team's status has gone stale (YGG-79): it holds a claim, and its
## Marshal status, dated by the daemon, is older than STATUS_STALE_S. A status
## the daemon gave no time for is never called stale: unknown isn't old.
static func status_stale(app, now: float) -> bool:
	if not ("status_at" in app and "story" in app):
		return false
	var at := float(app.get("status_at"))
	return bool(app.get("alive")) and not str(app.get("story")).is_empty() \
			and not str(app.get("status")).strip_edges().is_empty() \
			and at > 0.0 and now - at > STATUS_STALE_S


static func _one_line(text: String) -> String:
	return " ".join(text.strip_edges().split("\n", false)).strip_edges()


static func _cut(text: String, chars: int) -> String:
	return text if text.length() <= chars else text.substr(0, chars - 1).strip_edges() + "…"


## A title as the hover shows it: one line, cut to HOVER_CHARS.
static func hover_line(title: String) -> String:
	return _cut(_one_line(title), HOVER_CHARS)


## Where the line stands, beside the pointer: above right, above left, below
## right or below left, the first on screen and clear of every caption the
## crown drew (it is never over a name); failing all, the first on screen.
func _hover_place(m: Vector2) -> Vector2:
	var w := _font.get_string_size(_hover_text, HORIZONTAL_ALIGNMENT_LEFT, -1, HOVER_SIZE).x
	var view := get_viewport_rect().grow(-6.0)
	var dx := HOVER_OFFSET.x
	var up := HOVER_OFFSET.y
	var down := -HOVER_OFFSET.y + HOVER_SIZE + 6.0
	var spots := [m + Vector2(dx, up), m + Vector2(-dx - w, up), m + Vector2(dx, down), m + Vector2(-dx - w, down)]
	var fallback = null
	for at in spots:
		var r := Rect2(at - Vector2(0.0, HOVER_SIZE), Vector2(w, HOVER_SIZE + 3.0)).grow(PLATE_PAD)
		if not view.encloses(r):
			continue
		if fallback == null:
			fallback = at
		var clear := true
		for q in _quiet:
			if q.grow(PLATE_PAD).intersects(r):
				clear = false
				break
		if clear:
			return at
	if fallback != null:
		return fallback
	var at: Vector2 = spots[0]
	return Vector2(clampf(at.x, view.position.x, view.end.x - w), clampf(at.y, view.position.y + HOVER_SIZE, view.end.y))


func _hover_rect() -> Rect2:
	var w := _font.get_string_size(_hover_text, HORIZONTAL_ALIGNMENT_LEFT, -1, HOVER_SIZE).x
	return Rect2(_hover_at - Vector2(0.0, HOVER_SIZE), Vector2(w, HOVER_SIZE + 3.0))


func _draw_cores() -> void:
	var light := Palette.color("light")
	var gold := Palette.color("core")
	_cores.draw_circle(_os, 3.0, Palette.dim(Palette.emit(light, 1.0), 0.95))
	for entry in _laid:
		var b: Branch = entry[1]
		var app = entry[2]
		if b.growth < 1.0 or b.bud_k <= 0.0 or b.show <= 0.0:
			continue
		var pts: PackedVector2Array = entry[4]
		var on := b.bud_k * smoothstep(0.0, 1.0, b.show)
		if b.dim_k > 0.0:
			_stilled_halo(pts[-1], entry[6], on * b.dim_k)
		# A held bud (the frozen picture) dims with its branch: last known, not lit.
		var k := b.life if _held(app) else 1.0
		var warm := gold.lerp(Palette.color("frame"), b.cool)
		_cores.draw_circle(pts[-1], 1.8 * entry[6], Palette.dim(Palette.emit(warm, 1.0 - 0.5 * b.cool), 0.95 * k * on))


## Variant 1: over a "needs input" branch's tip, a bud in caution amber
## pulsing slowly; the branch stays calm. Redrawn every frame only while
## the variant is on; a handful of circles.
func _draw_asks() -> void:
	if _ask_variant != "1":
		return
	var amber := Palette.color("caution")
	var p := 0.5 - 0.5 * cos(TAU * fmod(Time.get_ticks_msec() / 1000.0, ASK_PULSE) / ASK_PULSE)
	var lift := Palette.lift
	for entry in _laid:
		var b: Branch = entry[1]
		if b.ask_k <= 0.0 or b.growth < 1.0:
			continue
		var pts: PackedVector2Array = entry[4]
		var k: float = entry[6]
		var tip := pts[-1]
		var a := smoothstep(0.0, 1.0, b.ask_k) * b.life
		_asks_layer.draw_circle(tip, (9.0 + 6.0 * p) * k, Palette.dim(amber, (0.08 + 0.16 * p) * a))
		if lift > 0.0:
			var r := (30.0 + 14.0 * p) * k
			_asks_layer.draw_texture_rect(_bloom, Rect2(tip - Vector2(r, r), Vector2(r, r) * 2.0), false, Palette.dim(amber, (0.3 + 0.6 * p) * lift * a))
		_asks_layer.draw_circle(tip, 3.6 * k, Palette.dim(Palette.emit(amber, 0.6), (0.7 + 0.3 * p) * a))
