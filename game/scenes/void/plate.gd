extends Node2D
## The destination plate (YGG-34, YGG-35; M6): when a rally opens, the
## movement that answers it names where we're going. That is the gate when
## under way, or the departure when berthed after yesterday's close (D9),
## which is the daily case. Eva's lettering on a sortie (NERViewer
## references/, "PROTECT NO. 666 / on MAGI-01 ORIGINAL"): a hairline plate
## with corner brackets, a small tag above, the name in the display face, a
## sub-line under it. Kept short (Josh's rule): "0xC Yggdrasil: the rally
## bridge" gives the tag DESTINATION · 0xC, the title YGGDRASIL and the
## sub-line THE RALLY BRIDGE.
##
## Timing follows the movement it names. It letters in over PLATE_IN from
## the movement's start and holds. Through a gate it goes out with the
## return. Through a departure it holds through the whole sequence and on
## into the first leg for HOLD_INTO, then goes out over OUT, the gate's
## return. Any other shift lets it go over OUT. From a berth the queue owes
## the gate as well, once clear of the port (YGG-15), so the departure's
## plate runs straight on into the gate's: one plate, lettered in once at
## the cast, out with the gate's return. Drawn at the vanishing point, over
## the set pieces and under the tree.

const TITLE := 34
const SMALL := 9
const PAD := Vector2(22.0, 14.0)
const CORNER := 10.0
const MAX_W := 560.0             # the title shrinks to keep within this
const PLATE_IN := 1.2
const HOLD_INTO := 6.0           # seconds into the first leg after a departure
const OUT := 5.0                 # the gate's return

var destination := ""
var sim := false                 # a scripted rally's plate says SIM, as the chrono does
var _gear := -1                  # the movement it names
var _alpha := 0.0
var _t := 0.0                    # seconds since it was shown
var _after := -1.0               # seconds since its movement ended; below 0, not yet
var _returned := false           # a gate it names reached its return, which fades it


## Name `name` over the movement `gear` that has just begun.
func show_for(name: String, gear: int, scripted: bool) -> void:
	if name != destination or _alpha <= 0.001:
		_t = 0.0   # a plate already up for this name carries on, unlettered
	destination = name
	sim = scripted
	_gear = gear
	_after = -1.0
	_returned = false


## A rally's name as the plate shows it: [tag, title, sub]. The number is
## the name's first word when it starts 0x; the title is what follows, up to
## a colon; the sub-line is the rest. All upper case, edges trimmed.
static func plate_lines(name: String) -> Array:
	var words := name.strip_edges().split(" ", false)
	var number := ""
	if not words.is_empty() and words[0].to_lower().begins_with("0x"):
		number = words[0]
		words.remove_at(0)
	var rest := " ".join(words)
	var title := rest
	var sub := ""
	var colon := rest.find(":")
	if colon >= 0:
		title = rest.left(colon)
		sub = rest.substr(colon + 1)
	var tag := "DESTINATION" if number.is_empty() else "DESTINATION · %s" % number
	return [tag, title.strip_edges().to_upper(), sub.strip_edges().to_upper()]


func _process(dt: float) -> void:
	if destination.is_empty():
		visible = false
		return
	var d = get_parent().drive
	_t += dt
	var a := smoothstep(0.0, PLATE_IN, _t)
	if _after < 0.0 and d.gear != _gear:
		_after = 0.0
	if _after >= 0.0 and _returned:
		a = 0.0   # the gate's return has faded it already
	elif _after >= 0.0:
		_after += dt
		var hold := HOLD_INTO if _gear == d.DEPART else 0.0
		a = minf(a, 1.0 - clampf((_after - hold) / OUT, 0.0, 1.0))
	elif _gear == d.GATE and d.phase == "return":
		_returned = true
		a = minf(a, 1.0 - clampf(d.phase_t / d.GATE_RETURN, 0.0, 1.0))
	_alpha = a
	if _after >= 0.0 and a <= 0.0:
		destination = ""
	visible = _alpha > 0.001
	if visible:
		queue_redraw()


func _draw() -> void:
	var c: Vector2 = get_parent().vp()
	var a := _alpha
	var lines := plate_lines(destination)
	if sim:
		lines[0] += " · SIM"
	var font: Font = Palette.FONT
	var display: Font = Palette.DISPLAY
	var light := Palette.color("light")
	var frame := Palette.color("frame")
	var size := TITLE
	var tw := display.get_string_size(lines[1], HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	while tw > MAX_W and size > 16:
		size -= 2
		tw = display.get_string_size(lines[1], HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var tag_w := font.get_string_size(lines[0], HORIZONTAL_ALIGNMENT_LEFT, -1, SMALL).x
	var sub_w := font.get_string_size(lines[2], HORIZONTAL_ALIGNMENT_LEFT, -1, SMALL).x
	var w := maxf(tw, maxf(tag_w, sub_w)) + PAD.x * 2.0
	var title_h := float(size)
	var h := PAD.y * 2.0 + SMALL + 8.0 + title_h + (SMALL + 8.0 if not lines[2].is_empty() else 0.0)
	var r := Rect2(c - Vector2(w, h) * 0.5, Vector2(w, h))
	# The ground under it, so no set piece's lines run through the letters.
	draw_rect(r, Palette.dim(Palette.color("ground"), 0.7 * a))
	draw_rect(r, Palette.dim(frame, 0.55 * a), false, 1.0, true)
	for k in 4:
		var p := Vector2(r.position.x if k % 2 == 0 else r.end.x, r.position.y if k < 2 else r.end.y)
		var sx := 1.0 if k % 2 == 0 else -1.0
		var sy := 1.0 if k < 2 else -1.0
		draw_line(p, p + Vector2(sx * CORNER, 0), Palette.dim(light, 0.8 * a), 1.0, true)
		draw_line(p, p + Vector2(0, sy * CORNER), Palette.dim(light, 0.8 * a), 1.0, true)
	var y := r.position.y + PAD.y + SMALL
	draw_string(font, Vector2(c.x - tag_w * 0.5, y), lines[0], HORIZONTAL_ALIGNMENT_LEFT, -1, SMALL, Palette.dim(light, 0.55 * a))
	y += 8.0 + title_h * 0.82
	draw_string(display, Vector2(c.x - tw * 0.5, y), lines[1], HORIZONTAL_ALIGNMENT_LEFT, -1, size, Palette.dim(light, 0.95 * a))
	if not lines[2].is_empty():
		y += 8.0 + SMALL + title_h * 0.18
		draw_string(font, Vector2(c.x - sub_w * 0.5, y), lines[2], HORIZONTAL_ALIGNMENT_LEFT, -1, SMALL, Palette.dim(light, 0.6 * a))
