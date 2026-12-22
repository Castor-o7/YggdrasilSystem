extends Node2D
## The watchman's instrument (YGG-7; docs/rally-bridge/03-instruments.md (a)).
## A child of its SigilBlock, drawn in the block's coordinates.
##
##   arcs ring    one arc per submission waiting, oldest first from twelve
##                o'clock; `light` until the watchman has read it, then gold.
##                An unread arc older than OLD thickens; colour stays for read.
##   outer ring   the stall clock (YGG-71): how long the longest-stuck team
##                has been stuck (the helper's one rule, `stuck()`), against
##                the stall window (Rally's `stalls.window_ms`, which adapts,
##                roadmap answer 13); the sweep warms to caution at its end.
##                Calm, no sweep, while nobody is stuck: the ring and the line
##                under the disc read the same rule.
##   centre       the count waiting, and one caps line.
##   under        up to three lines: two waiting rows, then the longest-stuck
##                team (YGG-71) or nothing when none is, or, with the service
##                down, why and how long ago it was read.
##
## It also proposes to the Register what the band is for (Josh's ruling,
## YGG-61): operator action items and ship-level faults. The service or
## Marshal down (critical), every team waiting (critical), the operator
## needed (caution). A team's own stall row never goes on the band: it is
## the watchman's business, and the tree already says it beside the team.
## Every proposal says why.
##
## Drawn on change: when Rally changes, or the sweep moves a degree. Never
## the network: everything comes from the Rally autoload.

const OWNER := "watchman"
const OLD := 10.0 * 60.0          # an unread arc this old thickens (the digest's M)
const MAX_DISCRETE := 6           # past this the arcs share the circle
const GAP_DEG := 4.0
const LINES := 3
const SWEEP_STEP := deg_to_rad(1.0)

const STUCK_AFTER := 300.0       # s: the helper's STUCK_AFTER_MS, for the ring's start
var block: SigilBlock
var _ghost := false               # the service failing, as last drawn
var _sweep := -1.0                # 0..1 as last drawn; below 0, none
var _proposed: Dictionary = {}    # Register keys this instrument holds


## The ink of the centre's rows as last drawn, in the block's coordinates
## (YGG-59): what core_probe checks against the ring's centre.
var core_box := Rect2()

func _ready() -> void:
	Rally.changed.connect(_on_rally)
	Palette.changed.connect(queue_redraw)
	# Deferred: the block is still adding its children while this one readies.
	_on_rally.call_deferred()


func _process(_dt: float) -> void:
	# A source can cross into failing between lines (a helper that died
	# sends none): look for it here, not only on Rally.changed.
	if Rally.failing("service") != _ghost or (_proposed.has("rally:marshal") != Rally.failing("marshal")):
		_on_rally()
	# The sweep moves with the clock between reads: redraw a degree at a time.
	var s := _stall_sweep()
	if absf(s - _sweep) * TAU >= SWEEP_STEP or (s < 0.0) != (_sweep < 0.0):
		queue_redraw()


func _on_rally() -> void:
	_propose()
	# Failing only past two of the service's intervals: a blip shows nothing.
	var failing := active() and Rally.failing("service")
	_ghost = failing
	if block != null:
		block.state = Rally.caretaker_state(OWNER) if active() else ""
	if block != null and block.failing != failing:
		block.failing = failing
	queue_redraw()


## Whether there is a rally to watch: a source runs.
static func active() -> bool:
	return Rally.source() != null


# --- What it says -------------------------------------------------------------

## The longest-stuck team (YGG-71): [name, seconds since its last activity],
## or [] when none is. Stuck is the helper's one rule, shared with the sap's
## bud: `effort.stuck_since_ms`, present while a claim has had no activity
## for 5+ min and its CPU is known and under 0.2 cores.
static func stuck() -> Array:
	var best := []
	var now := Time.get_unix_time_from_system()
	for t in Rally.state.get("teams", []):
		if not t is Dictionary or not t.get("effort") is Dictionary:
			continue
		var since = t["effort"].get("stuck_since_ms")
		if since == null:
			continue
		var quiet := now - float(since) / 1000.0
		if best.is_empty() or quiet > best[1]:
			best = [str(t.get("name", "")), quiet]
	return best


## The urgent items' seqs, sorted, as one string; "" without items.
static func urgent_seqs() -> String:
	var seqs := []
	for it in Rally.state.get("inbox", {}).get("items", []):
		if it is Dictionary:
			seqs.append(int(it.get("seq", 0)))
	seqs.sort()
	return ",".join(seqs.map(func(x): return str(x)))


## Unix seconds of the oldest urgent inbox item the feed carries; 0 if none.
static func oldest_urgent() -> float:
	var at := 0.0
	for it in Rally.state.get("inbox", {}).get("items", []):
		if it is Dictionary and float(it.get("at_ms", 0)) > 0.0:
			var t := float(it["at_ms"]) / 1000.0
			at = t if at == 0.0 else minf(at, t)
	return at


func _stall_sweep() -> float:
	if not active() or Rally.failing("service"):
		return -1.0
	var s := stuck()
	if s.is_empty():
		return -1.0
	var window := float(Rally.state.get("stalls", {}).get("window_ms", 1800000)) / 1000.0
	# Stuck from 5 min after its last activity (the helper's STUCK_AFTER_MS).
	return clampf((s[1] - STUCK_AFTER) / maxf(window, 1.0), 0.0, 1.0)


func _rows() -> Array:
	return Rally.state.get("waiting", {}).get("rows", [])


func _propose() -> void:
	var want := {}
	if active():
		if Rally.failing("service"):
			want["rally:service"] = [Register.CRITICAL, "rally unreachable", Rally.hull_reason("service")]
		elif Rally.up("service"):
			var stalls: Dictionary = Rally.state.get("stalls", {})
			for row in stalls.get("rows", []):
				if str(row.get("row", "")) == "every_team_waiting":
					want["rally:all-waiting"] = [Register.CRITICAL, "every team waiting", "nothing moving in the stall window"]
			var urgent := int(Rally.state.get("inbox", {}).get("urgent", 0))
			if urgent > 0:
				# SINCE is the oldest urgent item's own time when the feed
				# carries the items (YGG-50): a restart must not make a long
				# wait look fresh. Without them, the band's first sight of it.
				# The tag is the urgent seqs: a new one brings a dismissed band back (YGG-62).
				want["rally:operator"] = [Register.CAUTION, "operator needed", "%d urgent in the inbox" % urgent,
					oldest_urgent(), urgent_seqs()]
		if Rally.failing("marshal"):
			if Rally.no_reader():
				# No reader runs here: we can't see Marshal, not Marshal down (YGG-42).
				want["rally:roster-reader"] = [Register.CAUTION, "no roster reader", Rally.hull_reason("marshal")]
			else:
				want["rally:marshal"] = [Register.CRITICAL, "marshal unreachable", Rally.hull_reason("marshal")]
	for key in _proposed:
		if not want.has(key):
			Register.clear(key)
	for key in want:
		var w: Array = want[key]
		Register.propose(key, w[0], w[1], w[2], OWNER, w[3] if w.size() > 3 else 0.0, w[4] if w.size() > 4 else "")
	_proposed = want


# --- Drawing -------------------------------------------------------------------

func _draw() -> void:
	core_box = Rect2()
	if block == null or not active():
		return
	var c := block.size * 0.5
	var R := minf(block.size.x, block.size.y) * 0.5
	var light := Palette.color("light")
	var gold := Palette.color("core")
	# Past two intervals down, the last known values go to the ghost register:
	# dimmed and dated, never blank, never guessed.
	var service := not Rally.failing("service")
	var rows := _rows()
	# The queue, on the arcs ring.
	var r := block.ring_radius("arcs")
	var n := rows.size()
	if n > 0:
		var span := TAU / float(maxi(n, MAX_DISCRETE))
		var gap := deg_to_rad(GAP_DEG) if n <= MAX_DISCRETE else 0.0
		for i in n:
			var row: Dictionary = rows[i]
			var read := row.has("read_commit")
			var old := float(row.get("age_ms", 0)) / 1000.0 >= OLD and not read
			var a0 := -PI / 2.0 + span * i + gap * 0.5
			var col := gold if read else light
			if not service:
				col = Palette.dim(col, 0.35)   # last known, dated by the lines below
			draw_arc(c, r, a0, a0 + span - gap, 24, Palette.dim(col, 0.85), 3.0 if old else 1.6, true)
	# The stall clock, on the outermost hairline.
	var s := _stall_sweep()
	_sweep = s
	if s > 0.0:
		var warm := s >= 1.0
		var col := Palette.color("caution") if warm else gold
		draw_arc(c, R - 1.0, -PI / 2.0, -PI / 2.0 + TAU * s, maxi(8, int(96 * s)), Palette.dim(col, 0.8), 1.4, true)
	# The centre (YGG-91, Josh 12-22: no numerals in the cores): the name, and
	# a caps word only when the rally is down. The queue is the arcs ring's
	# own: an arc per submission, light unread, gold once read.
	var font := Palette.FONT
	core_rows(self, font, "WATCHMAN", "" if service else "RALLY DOWN",
		Palette.dim(Palette.color("alarm"), 0.8), c, block)
	# Under the disc.
	var y := block.size.y + 14.0
	for line in _lines(rows, service):
		draw_string(font, Vector2(c.x - R + 8.0, y), _fit(font, line[0], 2.0 * R - 16.0, 9), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, line[1])
		y += 13.0


## The core's rows (YGG-91), shared with the lamplighter: the name, and
## under it `caps` when there is one, the pair's ink centred on `c`. While
## failing they rise so the last ends above the rabbits' hop (YGG-29).
static func core_rows(inst, font: Font, name: String, caps: String, caps_col: Color, c: Vector2, b: SigilBlock) -> void:
	var light := Palette.color("light")
	var ys := [-11.0, 11.0] if not caps.is_empty() else [0.0]
	if b.failing:
		var last := minf(ys[-1], b.text_floor() - 4.0)
		ys = [last - 22.0, last] if not caps.is_empty() else [last]
	inst._centred(font, name, c + Vector2(0, ys[0]), 8, Palette.dim(light, 0.5))
	if not caps.is_empty():
		inst._centred(font, caps, c + Vector2(0, ys[1]), 8, caps_col)


## [text, colour] for each line under the disc, at most LINES.
func _lines(rows: Array, service: bool) -> Array:
	var out := []
	var dim := Palette.dim(Palette.color("light"), 0.55)
	var gold := Palette.dim(Palette.color("core"), 0.8)
	if not service:
		out.append(["RALLY UNREACHABLE", Palette.dim(Palette.color("alarm"), 0.75)])
		out.append([Rally.hull_reason("service").to_upper(), Palette.dim(Palette.color("alarm"), 0.6)])
		out.append([as_of(Rally.read_at("waiting")), dim])
		return out
	for row in rows.slice(0, LINES - 1):
		var story := str(row.get("story", ""))
		if int(row.get("part", 0)) > 0:
			story += " P%d" % int(row["part"])
		if row.has("read_commit"):
			out.append(["%s · READ @%s" % [story, str(row["read_commit"]).left(7)], gold])
		else:
			out.append(["%s · WAITING %s" % [story, _dur(float(row.get("age_ms", 0)) / 1000.0)], dim])
	# The name only (YGG-73): the tree already gives this team an age on its
	# own line (since its last ledger record, or since its claim), another
	# clock than the activity one. One age on the screen; the ring sweeps it.
	var s := stuck()
	if not s.is_empty():
		out.append(["STUCK %s" % str(s[0]).to_upper(), Palette.dim(Palette.color("caution"), 0.8)])
	return out.slice(0, LINES)


## Text with its ink centred on `at` (YGG-59), its box added to core_box.
func _centred(font: Font, text: String, at: Vector2, size: int, col: Color) -> void:
	var origin := Ink.centred(font, text, size, at)
	draw_string(font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
	var ink := Ink.bounds(font, text, size)
	if ink.has_area():
		var r := Rect2(origin + ink.position, ink.size)
		core_box = r if not core_box.has_area() else core_box.merge(r)


## One line, never clipped mid-letter: cut with an ellipsis to fit.
static func _fit(font: Font, text: String, width: float, size: int) -> String:
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x <= width:
		return text
	while text.length() > 1 and font.get_string_size(text + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > width:
		text = text.left(-1)
	return text.strip_edges() + "…"


## "AS OF 14:33", local time; "NEVER READ" if it never was.
static func as_of(unix: float) -> String:
	if unix <= 0.0:
		return "NEVER READ"
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var t := Time.get_datetime_dict_from_unix_time(int(unix) + bias)
	return "AS OF %02d:%02d" % [t["hour"], t["minute"]]


static func _dur(s: float) -> String:
	return Rally.span(s)
