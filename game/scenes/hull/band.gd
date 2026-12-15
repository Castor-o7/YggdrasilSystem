extends Node2D
## The register's band (YGG-4): Eva's ledger device (12.20.33), the one
## place the register speaks. Top centre between the columns, a hairline
## border, hatching at 135°, and one line of caps: the level, then
## WHAT · WHY · SINCE, then "+n" when more wait behind it.
##
## Calm draws nothing. Caution is the `caution` amber; critical is `alarm`,
## hatched denser, and blinks: the only thing in the cockpit that does.
## Drawn when the register changes or the frame is laid out; the blink is
## a modulate.

const INSET := 0.23      # each side, fraction of frame width (the mockup's 330 of 1440)
const TOP := 22.0
const HEIGHT := 40.0
const STRIPE := 8.0      # hatching: stripe and gap
const HATCH := [0.0, 0.10, 0.18]      # stripe alpha by level
const LABEL_SIZE := 18
const LINE_SIZE := 15
const BLINK := 0.5       # seconds on, then off-ish, at critical
const BLINK_LOW := 0.35

var frame_size := Vector2.ZERO:
	set(v):
		if v != frame_size:
			frame_size = v
			queue_redraw()
var _t := 0.0


func _ready() -> void:
	Register.changed.connect(queue_redraw)


func _process(dt: float) -> void:
	if Register.level() == Register.CRITICAL and not Register.shown().is_empty():
		_t += dt
		modulate.a = 1.0 if fmod(_t, BLINK * 2.0) < BLINK else BLINK_LOW
	else:
		_t = 0.0
		modulate.a = 1.0


## The band's rect in the hull's coordinates (for probes and the click area,
## which it never joins: the band is read, not clicked).
func rect() -> Rect2:
	var x := frame_size.x * INSET
	return Rect2(x, TOP, frame_size.x - 2.0 * x, HEIGHT)


func _draw() -> void:
	var item := Register.shown()
	if item.is_empty() or frame_size == Vector2.ZERO:
		return
	var level: int = item["level"]
	var ink := Palette.color("caution" if level == Register.CAUTION else "alarm")
	var r := rect()
	# Ground, so the words hold over a bright desktop.
	draw_rect(r, Palette.dim(Palette.color("ground"), 0.55))
	_hatch(r, Palette.dim(ink, HATCH[level]))
	draw_rect(r, Palette.dim(ink, 0.9), false, 1.0)
	var font: Font = Palette.FONT
	var base := r.position.y + r.size.y * 0.5
	var x := r.position.x + 16.0
	var label := "CAUTION" if level == Register.CAUTION else "CRITICAL"
	draw_string(font, Vector2(x, base + LABEL_SIZE * 0.35), label, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE, ink)
	x += font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE).x + 18.0
	var right := r.end.x - 16.0
	var more := Register.waiting()
	if more > 0:
		var tag := "+%d" % more
		var w := font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, LINE_SIZE).x
		draw_string(font, Vector2(right - w, base + LINE_SIZE * 0.35), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, LINE_SIZE, Palette.dim(ink, 0.8))
		right -= w + 14.0
	# One line, never two: cut with an ellipsis if it will not fit.
	var text := _fit(font, Register.line(item), right - x)
	draw_string(font, Vector2(x, base + LINE_SIZE * 0.35), text, HORIZONTAL_ALIGNMENT_LEFT, -1, LINE_SIZE,
		Palette.color("light").lerp(ink, 0.35))


func _fit(font: Font, text: String, width: float) -> String:
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, LINE_SIZE).x <= width:
		return text
	while text.length() > 1 and font.get_string_size(text + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, LINE_SIZE).x > width:
		text = text.left(-1)
	return text.strip_edges() + "…"


## Stripes at 135°, clipped to the band.
func _hatch(r: Rect2, col: Color) -> void:
	var box := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	var h := r.size.y
	var x := r.position.x - h
	while x < r.end.x:
		var stripe := PackedVector2Array([
			Vector2(x, r.end.y), Vector2(x + STRIPE, r.end.y),
			Vector2(x + STRIPE + h, r.position.y), Vector2(x + h, r.position.y)])
		for poly in Geometry2D.intersect_polygons(stripe, box):
			draw_colored_polygon(poly, col)
		x += STRIPE * 2.0
