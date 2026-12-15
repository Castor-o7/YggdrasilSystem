extends Node2D
## The lamplighter's instrument (YGG-25; docs/rally-bridge/03-instruments.md).
## A child of its SigilBlock, drawn in the block's coordinates. Everything
## comes from the state line's `lamplighter` section (YGG-16): the report
## helper/lamplighter_health.py writes and yggrally passes through.
##
##   outer ring   one lamp per daemon, in the report's order from twelve
##                o'clock: gold while lit, a hollow frame-coloured ring when
##                dark. No amber: the dark itself is the tell (D1).
##   arcs ring    two gauges, /tmp on the left half and / on the right, each
##                a dim track filled in `light` to how full it is.
##   centre       LAMPLIGHTER, lit / N, and ALL LIT or how many are dark.
##   under        up to three lines: each dark lamp and why, the gauges,
##                who is on watch. With the report failing: why, and as of.
##
## It proposes to the Register what the lamplighter would raise: a dark
## lamp (but rally and marshal, which the watchman raises), /tmp past 70%
## (critical past 90%: Murph's /tmp is RAM, with no swap), the disk past
## 90%, and a report it has read gone quiet. Every proposal says why.
##
## A report never read (the reporter not running) is not a fault of the
## rally's: the disc says NO REPORT, ghosted, with no rabbits, and nothing
## is raised. A standing caution would light the band all rally and queue
## every real one behind it (the watchman's ruling, as issue 1.8).
##
## Drawn on change: when Rally or the palette changes. Never the network.

const OWNER := "lamplighter"
const LINES := 3
const LAMP_R := 3.5
const GAUGE_GAP := deg_to_rad(6.0)    # at twelve and six, between the halves
const GHOST := 0.35
## Lamps the watchman already raises (rally unreachable, marshal unreachable).
const WATCHMAN_RAISES := ["rally", "marshal"]
const TMP_CAUTION := 0.70
const TMP_CRITICAL := 0.90
const DISK_CAUTION := 0.90

var block: SigilBlock
var _ghost := false
var _proposed: Dictionary = {}


func _ready() -> void:
	Rally.changed.connect(_on_rally)
	Palette.changed.connect(queue_redraw)
	_on_rally.call_deferred()


func _process(_dt: float) -> void:
	# The report can cross into failing between lines: look for it here.
	if active() and quiet() != _ghost:
		_on_rally()


func _on_rally() -> void:
	_propose()
	var failing := active() and quiet()
	_ghost = failing
	if block != null and block.failing != failing:
		block.failing = failing
	queue_redraw()


static func active() -> bool:
	return Rally.source() != null


## No report has ever been read good: the reporter isn't running.
static func never_read() -> bool:
	return Rally.read_at("lamplighter") <= 0.0


## A report that was read has gone silent past its grace.
static func quiet() -> bool:
	return not never_read() and Rally.failing("lamplighter")


# --- What it says --------------------------------------------------------------

## The report as last read good ({} if never).
static func report() -> Dictionary:
	return Rally.state.get("lamplighter", {})


static func lamps() -> Array:
	return report().get("daemons", [])


static func dark() -> Array:
	return lamps().filter(func(l): return not bool(l.get("up", false)))


static func frac(which: String) -> float:
	var g: Dictionary = report().get(which, {})
	if g.has("used_frac"):
		return clampf(float(g["used_frac"]), 0.0, 1.0)
	if float(g.get("total", 0)) > 0.0:
		return clampf(float(g["used"]) / float(g["total"]), 0.0, 1.0)
	return -1.0


func _propose() -> void:
	var want := {}
	if active():
		if never_read():
			pass   # nothing to raise: see the header
		elif quiet():
			want["lamp:quiet"] = [Register.CAUTION, "lamplighter quiet", Rally.hull_reason("lamplighter")]
		elif Rally.up("lamplighter"):
			for l in dark():
				var name := str(l.get("name", ""))
				if name == "" or name in WATCHMAN_RAISES:
					continue
				want["lamp:%s" % name] = [Register.CAUTION, name, str(l.get("reason", "unit not active"))]
			var tmp := frac("tmp")
			if tmp >= TMP_CRITICAL:
				want["lamp:tmp"] = [Register.CRITICAL, "/tmp full", "%d%% used; /tmp is RAM" % int(tmp * 100.0)]
			elif tmp >= TMP_CAUTION:
				want["lamp:tmp"] = [Register.CAUTION, "/tmp filling", "%d%% used" % int(tmp * 100.0)]
			var disk := frac("disk")
			if disk >= DISK_CAUTION:
				want["lamp:disk"] = [Register.CAUTION, "disk filling", "%d%% used" % int(disk * 100.0)]
	for key in _proposed:
		if not want.has(key):
			Register.clear(key)
	for key in want:
		var w: Array = want[key]
		Register.propose(key, w[0], w[1], w[2], OWNER)
	_proposed = want


# --- Drawing --------------------------------------------------------------------

func _draw() -> void:
	if block == null or not active():
		return
	var c := block.size * 0.5
	var R := minf(block.size.x, block.size.y) * 0.5
	var light := Palette.color("light")
	var gold := Palette.color("core")
	var frame := Palette.hull_frame()
	var live := not quiet() and not never_read()
	var fade := 1.0 if live else GHOST
	# The lamps, on the outermost hairline.
	var ls := lamps()
	var n := ls.size()
	for i in n:
		var a := -PI / 2.0 + TAU * float(i) / float(n)
		var at := c + Vector2(cos(a), sin(a)) * (R - 1.0)
		if bool(ls[i].get("up", false)):
			draw_circle(at, LAMP_R, Palette.dim(gold, 0.9 * fade))
		else:
			draw_arc(at, LAMP_R, 0.0, TAU, 16, Palette.dim(frame, 0.9 * fade), 1.2, true)
	# The gauges, on the arcs ring: /tmp up the left half, / up the right.
	var r := block.ring_radius("arcs")
	for side in [["tmp", 1.0], ["disk", -1.0]]:
		var f := frac(side[0])
		var dir: float = side[1]
		var a0 := PI / 2.0 + dir * GAUGE_GAP * 0.5
		var span := (PI - GAUGE_GAP) * dir
		draw_arc(c, r, a0, a0 + span, 32, Palette.dim(frame, 0.35 * fade), 1.4, true)
		if f > 0.0:
			draw_arc(c, r, a0, a0 + span * f, maxi(4, int(32 * f)), Palette.dim(light, 0.8 * fade), 2.0, true)
	# The centre: three rows that never meet.
	var font := Palette.FONT
	var lit := n - dark().size()
	var count := "%d / %d" % [lit, n] if n > 0 else "–"
	var caps := "NO REPORT"
	if n > 0:
		caps = "ALL LIT" if lit == n else "%d DARK" % (n - lit)
	if never_read():
		caps = "NO REPORT"
	elif not live:
		caps = "REPORT QUIET"
	# While failing the rows rise, so the caps end above the rabbits' hop
	# (SigilBlock.text_floor, YGG-29), as the watchman's do.
	var rows_y := [-27.0, -2.0, 27.0]
	if block.failing:
		var caps_y := minf(27.0, block.text_floor() - 4.0)
		rows_y = [caps_y - 42.0, caps_y - 20.0, caps_y]
	_centred(font, "LAMPLIGHTER", c + Vector2(0, rows_y[0]), 8, Palette.dim(light, 0.5))
	_centred(Palette.DISPLAY, count, c + Vector2(0, rows_y[1]), 30, Palette.dim(light, 0.95 if live else 0.4))
	_centred(font, caps, c + Vector2(0, rows_y[2]), 8, Palette.dim(gold if live and lit == n else light, 0.7))
	# Under the disc.
	var y := block.size.y + 14.0
	for line in lines(live):
		draw_string(font, Vector2(c.x - R + 8.0, y), _fit(font, line[0], 2.0 * R - 16.0, 9), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, line[1])
		y += 13.0


## [text, colour] for each line under the disc, at most LINES.
func lines(live: bool) -> Array:
	var out := []
	var dim := Palette.dim(Palette.color("light"), 0.55)
	if not live:
		out.append([Rally.hull_reason("lamplighter").to_upper(), dim])
		out.append([WATCHMAN.as_of(Rally.read_at("lamplighter")), dim])
	else:
		for l in dark():
			out.append(["%s · %s" % [str(l.get("name", "?")).to_upper(), short_reason(l).to_upper()], dim])
		out.append([gauges(), dim])
	var who := str(report().get("on_watch", ""))
	if who != "":
		out.append(["ON WATCH %s" % who.to_upper(), Palette.dim(Palette.color("core"), 0.7)])
	if out.size() > LINES:
		# Keep the last line (gauges, or who is on watch) and as many dark lamps as fit.
		out = out.slice(0, LINES - 1) + [out[-1]]
	return out


## A dark lamp's reason without its unit's name, which the line already
## gives: "ci-local.service is failed/failed (exit-code)" is "failed/failed
## (exit-code)". The Register keeps the whole reason.
static func short_reason(lamp: Dictionary) -> String:
	var why := str(lamp.get("reason", "unit not active"))
	var re := RegEx.create_from_string("^\\S+\\.service is ")
	return re.sub(why, "")


## "/TMP 4.1 / 16 GB · DISK 52%".
static func gauges() -> String:
	var parts := []
	var tmp: Dictionary = report().get("tmp", {})
	if float(tmp.get("total", 0)) > 0.0:
		parts.append("/TMP %s / %s GB" % [_gb(float(tmp["used"])), _gb(float(tmp["total"]))])
	var disk := frac("disk")
	if disk >= 0.0:
		parts.append("DISK %d%%" % int(round(disk * 100.0)))
	return " · ".join(parts) if not parts.is_empty() else "NO GAUGES"


static func _gb(bytes: float) -> String:
	var gb := bytes / 1e9
	return "%.1f" % gb if gb < 10.0 else "%d" % int(round(gb))


func _centred(font: Font, text: String, at: Vector2, size: int, col: Color) -> void:
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	draw_string(font, at + Vector2(-w * 0.5, size * 0.35), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


static func _fit(font: Font, text: String, width: float, size: int) -> String:
	return WATCHMAN._fit(font, text, width, size)


const WATCHMAN := preload("res://scenes/blocks/watchman.gd")
