class_name SigilBlock
extends Control
## One instrument on the hull: a magic circle. Concentric rings of glyphs
## turn around whatever lives in `Content`, each ring at its own speed and
## every other ring the other way. Hairlines, pale light, real alpha: the
## same register as the void, so the instruments belong to it.
##
## Drawn once, moved every frame (2026-09-15): each ring is a Node2D of
## its own that draws its hairlines when the block is laid out and then
## only turns, by its `rotation`; the breath is the rings' modulate. The
## cockpit used to rebuild every antialiased stroke thirty times a second,
## and that, not the void's shader, was most of its idle cost.

const GLYPH_COUNT := 28
## The middle ring carries the Ring verse in Tengwar (fonts/the_one_ring.ttf,
## see Inscription), this tall. It replaced a ring of the title and
## "yggdrasil" as text on 2026-09-09.
const INSCRIPTION_HEIGHT := 9.0

## Rings, outermost first: radius inset from the edge, angular speed
## (radians per second; sign is chirality), and what the ring carries.
## Speeds are two thirds of the first cut (Josh, 2026-09-10: a third
## slower).
const RINGS := [
	{"inset": 6.0, "speed": 0.0333, "kind": "glyphs"},
	{"inset": 24.0, "speed": -0.0533, "kind": "inscription"},
	{"inset": 38.0, "speed": 0.0933, "kind": "arcs"},
]
const INNER_INSET := 46.0
## The inscription's strips come from the font atlas, whose placement
## could move if the text server repacked it; redraw that ring this often.
const INSCRIPTION_REFRESH := 2.0

## The instrument's name. Not drawn (the disc stays bare); kept for the
## dock and for tools that need to tell blocks apart.
@export var title := ""
## Bare: nothing is painted inside the inner ring. For a block whose guest
## is another window (NERViewer), so the cockpit never smokes it over,
## whichever of the two floating windows the system has put on top.
var bare := false:
	set(v):
		if v != bare:
			bare = v
			queue_redraw()
@export var seed := 1
## The arcs ring without its three gold arcs (its ticks stay): for an
## instrument that draws its own data on that ring (the watchman's queue).
var quiet_arcs := false:
	set(v):
		if v != quiet_arcs:
			quiet_arcs = v
			_redraw_rings()
## Failing: the instrument's source is gone (NERViewer not running after
## its launch grace, say). Bugs appear: rabbits on the disc's floor.
var failing := false:
	set(v):
		failing = v
		if _rabbits == null:
			_rabbits = RABBITS.new()
			_rabbits.name = "Rabbits"
			add_child(_rabbits)
		_rabbits.disc = inner_rect()
		_rabbits.failing = v
## The warp: 0 at rest; the rings spin up to WARP_SPIN times their pace
## and the inscription warms toward gold as it rises.
var warp := 0.0
const WARP_SPIN := 6.0
## The caretaker's state as the rings' motion (YGG-87, Josh 12-21: "a very
## very slow ring indicates idle"): "" leaves the rings at their own pace,
## as every other instrument; otherwise one of MOTIONS[motion]'s states.
## The watchman's and the lamplighter's discs set it from the feed's
## caretakers. Outside the warp only: as warp rises the state's pace eases
## to 1, so the warp's spin is exactly what it was.
var state := ""
## Which mapping of state to motion (Josh picks one; the others stay for
## the record, as the lamps' styles do). Each state is [pace, rhythm]:
## pace multiplies every ring's speed; the rhythm shapes it in time.
##   steady  the pace, evenly
##   tide    the pace swelling and ebbing over TIDE seconds
##   tick    the pace in one short step every TICK seconds, still between
##   inner   the arcs ring at the pace, the outer rings at IDLE's
static var motion := "tide"
## This block's mapping instead of `motion`, for tools that lay several out.
var motion_here := ""
## Josh picked "tide" (12-21). "needs input" (YGG-89, blocked on Josh)
## beckons: one short step every TICK, still between.
const MOTIONS := {
	"tide": {"working": [1.6, "steady"], "job": [0.9, "tide"], "needs input": [0.9, "tick"],
		"idle": [0.12, "steady"], "unreachable": [0.0, "steady"], "none": [0.0, "steady"]},
	"tick": {"working": [1.6, "steady"], "job": [0.9, "tick"], "needs input": [0.9, "tide"],
		"idle": [0.12, "steady"], "unreachable": [0.0, "steady"], "none": [0.0, "steady"]},
	"inner": {"working": [1.6, "steady"], "job": [1.6, "inner"], "needs input": [0.9, "tick"],
		"idle": [0.12, "steady"], "unreachable": [0.0, "steady"], "none": [0.0, "steady"]},
}
const IDLE_PACE := 0.12
const TIDE := 7.0
const TIDE_DEPTH := 0.85
const TICK := 2.4
const TICK_STEP := 0.5           # seconds of each tick's movement
const PACE_EASE := 2.5           # seconds to settle into a new state's pace
var _pace := 1.0                 # eased toward the state's pace
var _rt := 0.0                   # the rhythm's own clock
var _ts := [0.0, 0.0, 0.0]       # each ring's clock (the ticks share the arcs')

## The register's level for this instrument (YGG-4): CAUTION when it is the
## one at fault, its frame warms toward the caution amber; CRITICAL toward
## alarm, past the mood every frame already has. Set by the hull.
var fault := 0:
	set(v):
		if v != fault:
			fault = v
			_redraw_rings()
const FAULT_WARM := 0.65
const RABBITS := preload("res://scenes/hull/rabbits.gd")
var _rabbits: Node2D

@onready var content: MarginContainer = $Content

var _glyphs: Array = []   # per glyph: Array of strokes; a stroke is [kind, a, b]
var _inscription: Inscription
var _t := 0.0
var _rings: Node2D                 # breathes by modulate; sits under Content
var _ring_nodes: Array[Node2D] = []   # RINGS in order, then the ticks, then the inner ring
var _inscription_guard := 0.0
## How far the content is moved so its core's ink sits on the ring's centre
## (YGG-59): a line box isn't the ink, and a core wider than its square
## would otherwise grow to one side.
var core_offset := Vector2.ZERO
var _labels: Array = []          # the content's Labels, looked up every LABELS_EVERY
var _labels_due := 0.0
const LABELS_EVERY := 2.0


## The void's scenery fades under what the hull says (YGG-48): each block
## and the caption lines under it are a quiet rect the ether keeps out of.
const QUIET_GROUP := "hud_quiet"
const CAPTION_DEPTH := 58.0   # the lines an instrument draws under its disc


## Where the void should keep quiet, in canvas coordinates; none while the
## block isn't shown.
func quiet_rects() -> Array[Rect2]:
	if not is_visible_in_tree() or modulate.a <= 0.01:
		return []
	return [get_global_transform_with_canvas() * Rect2(Vector2.ZERO, size + Vector2(0.0, CAPTION_DEPTH))]


func _ready() -> void:
	add_to_group(QUIET_GROUP)
	_inscription = Inscription.new()
	_build_glyphs()
	_rings = Node2D.new()
	_rings.name = "Rings"
	add_child(_rings)
	move_child(_rings, 0)
	for spec in RINGS:
		var ring := Node2D.new()
		ring.name = str(spec["kind"]).capitalize()
		ring.draw.connect(_draw_ring.bind(ring, spec))
		_rings.add_child(ring)
		_ring_nodes.append(ring)
	var ticks := Node2D.new()   # the arcs ring's ticks turn the other way
	ticks.name = "Ticks"
	ticks.draw.connect(_draw_ticks.bind(ticks, RINGS[2]))
	_rings.add_child(ticks)
	_ring_nodes.append(ticks)
	var inner := Node2D.new()
	inner.name = "Inner"
	inner.draw.connect(_draw_inner.bind(inner))
	_rings.add_child(inner)
	_ring_nodes.append(inner)
	resized.connect(_fit_content)
	content.minimum_size_changed.connect(_fit_content)
	_fit_content()
	# The critical mood changes the frame color; the rings are drawn once.
	Palette.changed.connect(_redraw_rings)


func _redraw_rings() -> void:
	if _ring_nodes.is_empty():
		return
	for ring in _ring_nodes:
		ring.queue_redraw()


## The frame's color: the hull's (which carries the critical mood),
## warmed if this is the instrument at fault.
func _frame() -> Color:
	var frame := Palette.hull_frame()
	match fault:
		1: return frame.lerp(Palette.color("caution"), FAULT_WARM)
		2: return frame.lerp(Palette.color("alarm"), FAULT_WARM)
	return frame


func _fit_content() -> void:
	_rings.position = size * 0.5
	_redraw_rings()
	queue_redraw()
	var r := _outer_radius() - INNER_INSET
	if _rabbits != null:
		_rabbits.disc = inner_rect()
	var side := r * 1.5
	# A core wider or taller than its square grows about the centre, never to one side.
	var want := Vector2(side, side).max(content.get_combined_minimum_size())
	content.size = want
	content.position = size * 0.5 - want * 0.5 + core_offset


## The core's ink, in this block's coordinates (YGG-59): the Labels in the
## content, else what the dial says it drew (its `core_box`). Empty if none.
func core_ink() -> Rect2:
	_labels = content.find_children("*", "Label", true, false)
	var ink := _content_ink()
	if ink.has_area():
		return ink
	for child in get_children():
		if child is Node2D and "core_box" in child:
			return child.core_box
	return Rect2()


func _content_ink() -> Rect2:
	var out := Rect2()
	var first := true
	for label in _labels:
		if not is_instance_valid(label):
			continue
		var r := Ink.label_box(label, self)
		if r.has_area():
			out = r if first else out.merge(r)
			first = false
	return out


## Moves the content so its core's ink sits on the ring's centre, within a
## quarter pixel. Runs each frame while shown, so a new time or line keeps
## it there; the measurements are cached by text.
func _centre_core(dt: float) -> void:
	_labels_due -= dt
	if _labels_due <= 0.0:
		_labels_due = LABELS_EVERY
		_labels = content.find_children("*", "Label", true, false)
	if _labels.is_empty():
		return
	var ink := _content_ink()
	if not ink.has_area():
		return
	var d := size * 0.5 - ink.get_center()
	if absf(d.x) > 0.25 or absf(d.y) > 0.25:
		core_offset += d
		_fit_content()


## While failing, text inside the disc stays above this, measured from the
## centre (YGG-29): the top of a rabbit at the height of its hop, with room.
## An instrument with words in its disc raises them while it fails.
func text_floor() -> float:
	var r := _outer_radius() - INNER_INSET
	return r * RABBITS.FLOOR - RABBITS.TALL * RABBITS.SIZE - RABBITS.HOP_HEIGHT - 3.0


## The radius of a ring of RINGS by its kind ("glyphs", "inscription",
## "arcs"), in this block's coordinates about its centre.
func ring_radius(kind: String) -> float:
	for ring in RINGS:
		if ring["kind"] == kind:
			return _outer_radius() - ring["inset"]
	return _outer_radius()


func _outer_radius() -> float:
	return minf(size.x, size.y) * 0.5


## The square inside the innermost ring, in this block's coordinates:
## where a guest window would sit.
func inner_rect() -> Rect2:
	var r := _outer_radius() - INNER_INSET
	return Rect2(size * 0.5 - Vector2(r, r), Vector2(r, r) * 2.0)


## A glyph is two to four strokes from a small grammar, chosen once from
## the seed so the circle reads the same every day.
func _build_glyphs() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 7919
	_glyphs.clear()
	for i in GLYPH_COUNT:
		var strokes := []
		var n := rng.randi_range(2, 4)
		for k in n:
			match rng.randi_range(0, 6):
				0: strokes.append(["line", Vector2(0, -4), Vector2(0, 4)])
				1: strokes.append(["line", Vector2(-2.5, -4), Vector2(2.5, 4)])
				2: strokes.append(["line", Vector2(-2.5, rng.randf_range(-3, 3)), Vector2(2.5, rng.randf_range(-3, 3))])
				3: strokes.append(["dot", Vector2(rng.randf_range(-2, 2), rng.randf_range(-3.5, 3.5)), Vector2.ZERO])
				4: strokes.append(["ring", Vector2(0, rng.randf_range(-2, 2)), Vector2(1.8, 0)])
				5: strokes.append(["line", Vector2(-2.5, -4), Vector2(2.5, -4)])
				6: strokes.append(["arc", Vector2(0, rng.randf_range(-1.5, 1.5)), Vector2(2.6, rng.randf_range(0, TAU))])
		_glyphs.append(strokes)


func _process(dt: float) -> void:
	_centre_core(dt)
	var spin := 1.0 + (WARP_SPIN - 1.0) * warp
	_t += dt * spin
	var rates := _rates(dt)
	for i in RINGS.size():
		_ts[i] += dt * spin * lerpf(rates[i], 1.0, clampf(warp, 0.0, 1.0))
	# Turn and breathe; nothing is redrawn.
	for i in RINGS.size():
		_ring_nodes[i].rotation = _ts[i] * RINGS[i]["speed"]
	_ring_nodes[RINGS.size()].rotation = -_ts[2] * RINGS[2]["speed"]
	_rings.modulate.a = 0.85 + 0.15 * Palette.breath()
	_ring_nodes[1].modulate = Color.WHITE.lerp(Palette.color("core"), 0.8 * warp)
	_inscription_guard -= dt
	if _inscription_guard <= 0.0:
		_inscription_guard = INSCRIPTION_REFRESH
		_ring_nodes[1].queue_redraw()


## The state's [pace, rhythm] under this block's mapping (YGG-87).
func _want() -> Array:
	if state.is_empty():
		return [1.0, "steady"]
	var map := motion_here if not motion_here.is_empty() else motion
	return MOTIONS.get(map, MOTIONS["tide"]).get(state, [1.0, "steady"])


## Into the state's pace at once, without the ease: for tools.
func settle() -> void:
	_pace = float(_want()[0])


## Each ring's rate this frame, from the state (YGG-87): 1 with no state.
func _rates(dt: float) -> Array:
	var want := _want()
	var pace: float = want[0]
	_pace = lerpf(_pace, pace, 1.0 - exp(-dt * 3.0 / PACE_EASE)) if absf(_pace - pace) > 0.0005 else pace
	_rt += dt
	var r := _pace
	match str(want[1]):
		"tide":
			r = _pace * (1.0 + TIDE_DEPTH * sin(TAU * _rt / TIDE))
		"tick":
			# A sin² step: the same mean as the pace, all of it in TICK_STEP.
			var u := fmod(_rt, TICK)
			r = _pace * (TICK / TICK_STEP) * 2.0 * pow(sin(PI * u / TICK_STEP), 2.0) if u < TICK_STEP else 0.0
		"inner":
			return [IDLE_PACE, IDLE_PACE, _pace]
	return [r, r, r]


## The disc: a faint fill so the instrument has a floor over the desktop.
## It does not breathe; drawn when the block is laid out or `bare` changes.
func _draw() -> void:
	var c := size * 0.5
	var R := _outer_radius()
	var ri := R - INNER_INSET
	if bare:
		draw_arc(c, (R + ri) * 0.5, 0.0, TAU, 128, Palette.dim(Palette.color("ground"), 0.18), R - ri, false)
	else:
		draw_circle(c, ri, Palette.dim(Palette.color("ground"), 0.35))
		draw_circle(c, R, Palette.dim(Palette.color("ground"), 0.18))


func _draw_inner(ci: CanvasItem) -> void:
	ci.draw_arc(Vector2.ZERO, _outer_radius() - INNER_INSET, 0.0, TAU, 96, Palette.dim(Palette.color("light"), 0.28), 1.0, true)


## One ring about its own origin, unturned: the node's rotation turns it.
func _draw_ring(ci: CanvasItem, ring: Dictionary) -> void:
	var r: float = _outer_radius() - ring["inset"]
	var frame := _frame()
	var light := Palette.color("light")
	var gold := Palette.color("core")
	var c := Vector2.ZERO
	match ring["kind"]:
		"glyphs":
			ci.draw_arc(c, r + 6.0, 0.0, TAU, 128, Palette.dim(frame, 0.38), 1.0, true)
			ci.draw_arc(c, r - 7.0, 0.0, TAU, 128, Palette.dim(frame, 0.18), 1.0, true)
			for i in GLYPH_COUNT:
				var a := TAU * float(i) / float(GLYPH_COUNT)
				_draw_glyph(ci, Vector2.from_angle(a) * r, a + PI / 2.0, _glyphs[i], Palette.dim(light, 0.55))
		"inscription":
			ci.draw_arc(c, r + 7.0, 0.0, TAU, 128, Palette.dim(frame, 0.16), 1.0, true)
			_inscription.draw(ci, c, r, 0.0, INSCRIPTION_HEIGHT, Palette.dim(light, 0.7))
			ci.draw_arc(c, r - 7.0, 0.0, TAU, 128, Palette.dim(frame, 0.16), 1.0, true)
		"arcs":
			if quiet_arcs:
				return
			for k in 3:
				var a0 := TAU * float(k) / 3.0
				ci.draw_arc(c, r, a0, a0 + deg_to_rad(74.0), 32, Palette.dim(gold, 0.5), 1.2, true)
				ci.draw_circle(Vector2.from_angle(a0) * r, 1.4, Palette.dim(gold, 0.85))


func _draw_ticks(ci: CanvasItem, ring: Dictionary) -> void:
	var r: float = _outer_radius() - ring["inset"]
	var frame := _frame()
	for k in 24:
		var d := Vector2.from_angle(TAU * float(k) / 24.0)
		var long := k % 6 == 0
		ci.draw_line(d * (r - 3.0), d * (r - (7.0 if long else 5.0)), Palette.dim(frame, 0.45), 1.0, true)


func _draw_glyph(ci: CanvasItem, at: Vector2, angle: float, strokes: Array, col: Color) -> void:
	ci.draw_set_transform(at, angle, Vector2.ONE)
	for s in strokes:
		match s[0]:
			"line": ci.draw_line(s[1], s[2], col, 1.0, true)
			"dot": ci.draw_circle(s[1], 0.9, col)
			"ring": ci.draw_arc(s[1], s[2].x, 0.0, TAU, 12, col, 1.0, true)
			"arc": ci.draw_arc(s[1], s[2].x, s[2].y, s[2].y + PI, 10, col, 1.0, true)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
