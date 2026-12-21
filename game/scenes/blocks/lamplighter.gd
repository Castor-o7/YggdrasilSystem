extends Node2D
## The lamplighter's instrument (YGG-25; docs/rally-bridge/03-instruments.md).
## A child of its SigilBlock, drawn in the block's coordinates. Everything
## comes from the state line's `lamplighter` section (YGG-16): the report
## helper/lamplighter_health.py writes and yggrally passes through.
##
##   outer ring   one lamp per daemon, in the report's order from twelve
##                o'clock, drawn as part of the ring's own script (YGG-60):
##                hairline marks, not discs. Lit, a thin mark in `light`
##                with a soft glow of the same; out, the mark gone thin and
##                faintly caution-tinted, or a gap; a lamp lit again
##                breathes once. `style` picks the mark (see _lamp).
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
## The lamps' mark (YGG-60): "arcs", a short segment of the outer hairline,
## is Josh's pick "for now". _lamp matches on it, so another mark goes in
## as one case: the ticks and runes drawn for him are in commit 92d4b37
## (branch ygg/YGG-60-variants).
static var style := "arcs"
const BREATH := 1.6               # seconds a re-lit lamp breathes, once
const LAMP_ARC := deg_to_rad(9.0)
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
var _was_up: Dictionary = {}      # lamp name -> up, as last drawn
var _relit: Dictionary = {}       # lamp name -> msec it came back


## The ink of the centre's rows as last drawn, in the block's coordinates
## (YGG-59): what core_probe checks against the ring's centre.
var core_box := Rect2()

func _ready() -> void:
	Rally.changed.connect(_on_rally)
	Palette.changed.connect(queue_redraw)
	_on_rally.call_deferred()


func _process(_dt: float) -> void:
	# The report can cross into failing between lines: look for it here.
	if active() and quiet() != _ghost:
		_on_rally()
	# A re-lit lamp's one breath is drawn frame by frame, then it rests.
	if not _relit.is_empty():
		queue_redraw()


func _on_rally() -> void:
	_propose()
	_note_relit()
	var failing := active() and quiet()
	_ghost = failing
	if block != null:
		block.state = Rally.caretaker_state(OWNER) if active() else ""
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


## Lit lamps with something to say (YGG-85).
static func noted() -> Array:
	return lamps().filter(func(l): return bool(l.get("up", false)) and str(l.get("note", "")) != "")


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
	core_box = Rect2()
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
		_lamp(c, R - 1.0, a, bool(ls[i].get("up", false)), _breath_of(str(ls[i].get("name", ""))), fade)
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
	# Under the disc: its own status first (YGG-87), then the lamps.
	var y := block.size.y + 14.0
	if not Rally.failing("service"):
		y = WATCHMAN.draw_status(self, font, WATCHMAN.status_line(OWNER), Vector2(c.x - R + 8.0, y), 2.0 * R - 16.0)
	for line in lines(live):
		draw_string(font, Vector2(c.x - R + 8.0, y), _fit(font, line[0], 2.0 * R - 16.0, 9), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, line[1])
		y += 13.0


## A lamp that has come back since the last draw breathes once (YGG-60).
## The first report only learns which are lit: nothing breathes at start.
func _note_relit() -> void:
	var first := _was_up.is_empty()
	for l in lamps():
		var name := str(l.get("name", ""))
		var up := bool(l.get("up", false))
		if not first and up and _was_up.get(name, true) == false:
			_relit[name] = Time.get_ticks_msec()
		_was_up[name] = up


## 0 at rest; through one breath, rising to 1 and back.
func _breath_of(name: String) -> float:
	if not _relit.has(name):
		return 0.0
	var t := float(Time.get_ticks_msec() - int(_relit[name])) / 1000.0 / BREATH
	if t >= 1.0:
		_relit.erase(name)
		return 0.0
	return sin(PI * t)


## One lamp at angle `a` on the hairline of radius `r` about `c`. Lit: a
## thin mark in `light` over a soft, wider glow of the same, with round
## ends, swelling through a breath. Out: a gap held by two faint end ticks,
## tinted toward caution.
func _lamp(c: Vector2, r: float, a: float, up: bool, breath: float, fade: float) -> void:
	var light := Palette.color("light")
	var out := Palette.color("caution").lerp(Palette.hull_frame(), 0.45)
	var glow := Palette.dim(light, (0.10 + 0.22 * breath) * fade)
	var line := Palette.dim(light, (0.78 + 0.22 * breath) * fade)
	var halo_w := 3.5 + 3.0 * breath
	match style:
		_:   # "arcs"
			var h := LAMP_ARC * 0.5
			if up:
				draw_colored_polygon(_ribbon(c, r, a - h, a + h, halo_w * 0.5), glow)
				draw_arc(c, r, a - h, a + h, 12, line, 1.3, true)
			else:
				for e in [a - h, a + h]:
					var v := Vector2(cos(e), sin(e))
					draw_line(c + v * (r - 2.5), c + v * (r + 1.5), Palette.dim(out, 0.5 * fade), 0.8, true)


## An arc ribbon of half-width `w` about radius `r` from `a0` to `a1`, with
## round ends: the glow's outline, so it never ends square.
static func _ribbon(c: Vector2, r: float, a0: float, a1: float, w: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	const N := 10
	for k in N + 1:
		var a := lerpf(a0, a1, float(k) / N)
		pts.append(c + Vector2(cos(a), sin(a)) * (r + w))
	var e1 := c + Vector2(cos(a1), sin(a1)) * r
	for k in range(1, N):
		var t := a1 + PI * float(k) / N
		pts.append(e1 + Vector2(cos(t), sin(t)) * w)
	for k in N + 1:
		var a := lerpf(a1, a0, float(k) / N)
		pts.append(c + Vector2(cos(a), sin(a)) * (r - w))
	var e0 := c + Vector2(cos(a0), sin(a0)) * r
	for k in range(1, N):
		var t := a0 + PI + PI * float(k) / N
		pts.append(e0 + Vector2(cos(t), sin(t)) * w)
	return pts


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
		# YGG-85: a lit lamp with a note, such as the backups' proof left out on
		# purpose, says it in words, after the dark ones. Nothing is raised.
		for l in noted():
			out.append(["%s · %s" % [str(l.get("name", "?")).to_upper(), str(l["note"]).to_upper()], dim])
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


## Text with its ink centred on `at` (YGG-59), its box added to core_box.
func _centred(font: Font, text: String, at: Vector2, size: int, col: Color) -> void:
	var origin := Ink.centred(font, text, size, at)
	draw_string(font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
	var ink := Ink.bounds(font, text, size)
	if ink.has_area():
		var r := Rect2(origin + ink.position, ink.size)
		core_box = r if not core_box.has_area() else core_box.merge(r)


static func _fit(font: Font, text: String, width: float, size: int) -> String:
	return WATCHMAN._fit(font, text, width, size)


const WATCHMAN := preload("res://scenes/blocks/watchman.gd")
