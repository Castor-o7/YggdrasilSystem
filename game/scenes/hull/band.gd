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
##
## A × at the right end dismisses the item (YGG-62; main.gd takes the
## click), and a click elsewhere on it opens its card. With nothing shown
## but a critical dismissed, a faint alarm tick stays at the band's left
## edge, no text: the ship never looks falsely calm.

const INSET := 0.23      # each side, fraction of frame width (the mockup's 330 of 1440)
const TOP := 22.0
const HEIGHT := 40.0
const STRIPE := 8.0      # hatching: stripe and gap
const HATCH := [0.0, 0.10, 0.18]      # stripe alpha by level
const LABEL_SIZE := 18
const LINE_SIZE := 15
const BLINK := 0.5       # seconds on, then off-ish, at critical
const BLINK_LOW := 0.35
const X_W := 34.0        # the dismiss ×'s square, at the right end
const MARK_ALPHA := 0.4  # the dismissed critical's tick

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


## The band's rect in the hull's coordinates. In desktop mode it joins the
## click area while it shows an item (YGG-45).
func rect() -> Rect2:
	var x := frame_size.x * INSET
	return Rect2(x, TOP, frame_size.x - 2.0 * x, HEIGHT)


## The dismiss ×'s square, in the hull's coordinates.
func close_rect() -> Rect2:
	var r := rect()
	return Rect2(r.end.x - X_W, r.position.y, X_W, r.size.y)


func _draw() -> void:
	var item := Register.shown()
	if frame_size == Vector2.ZERO:
		return
	if item.is_empty():
		if Register.dismissed_critical():
			var m := rect()
			draw_line(Vector2(m.position.x, m.position.y + 6.0), Vector2(m.position.x, m.end.y - 6.0),
				Palette.dim(Palette.color("alarm"), MARK_ALPHA), 2.0)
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
	# The ×, then the count and the line to its left.
	var cx := close_rect().get_center()
	var xs := 5.0
	var xc := Palette.dim(ink, 0.75)
	draw_line(cx - Vector2(xs, xs), cx + Vector2(xs, xs), xc, 1.0, true)
	draw_line(cx + Vector2(-xs, xs), cx + Vector2(xs, -xs), xc, 1.0, true)
	draw_line(Vector2(r.end.x - X_W, r.position.y + 8.0), Vector2(r.end.x - X_W, r.end.y - 8.0), Palette.dim(ink, 0.35), 1.0)
	var right := r.end.x - X_W - 12.0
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
