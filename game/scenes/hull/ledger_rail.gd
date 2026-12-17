extends Node2D
## The rail as the ledger (YGG-8; docs/rally-bridge/03-instruments.md (c),
## the roadmap's D2). While Rally has a source, the rail's ruler ticks give
## way to the ledger's records: one tick per record, the newest at the right,
## older ones walking left as records arrive.
##
##   a record      a short `frame` tick (a record not seen, older than this
##                 session's history, is the same tick: the ledger had it)
##   a verify      taller, in `cool`
##   the newest    landing (a merge): taller still, in gold, until the next
##                 one; gold is for what is live, so only one
##   the voyage    the open rally's done / total and percent at the right
##                 end, with a hairline under it that fills left to right as it
##                 goes (YGG-75; it was a bracket over the rally's ticks,
##                 which read as a frame, not progress)
##   under it      the ledger head, the last records' verbs (never their
##                 notes), the roadmap's percent; with the service down, how
##                 long ago it was read
##
## Drawn once per change of what it shows (the head, a record, the roadmap,
## the service), never per frame; the hull's rail modulate breathes it.

signal redrawn

const WATCHMAN := preload("res://scenes/blocks/watchman.gd")
const CLOCK := preload("res://scenes/blocks/clock.gd")

const PITCH := 14.0
const MARGIN := 40.0        # ticks stop this far from each edge
const TICK := [5.0, 9.0, 12.0]    # record, verify, the newest landing (all end well above the ticker)
const LAST := 4             # records named under the rail
## The ticker's verbs (roadmap answer 12): these and no others, no note text.
const VERBS := {
	"open_rally": "OPEN", "close_rally": "CLOSE", "claim": "CLAIM", "submit": "SUBMIT",
	"verify": "VERIFY", "send_back": "SEND BACK", "merge": "MERGE",
	"operator_item": "OPERATOR", "close_item": "CLOSED",
}

var frame_size := Vector2.ZERO:
	set(v):
		if v != frame_size:
			frame_size = v
			queue_redraw()
var y := 0.0                # the rail's hairline, in the hull's coordinates
var _seen: Dictionary = {}  # seq -> {change, at_ms, story}
var _sig := ""
var _ghost := false


func _ready() -> void:
	Rally.records_added.connect(_on_records)
	Rally.changed.connect(_on_changed)
	Palette.changed.connect(queue_redraw)


static func active() -> bool:
	return Rally.source() != null


func _on_records(list: Array) -> void:
	for r in list:
		_seen[int(r.get("seq", 0))] = {"change": str(r.get("change", "")), "at_ms": float(r.get("at_ms", 0)), "story": str(r.get("story", ""))}
	# Keep what the rail can show, and a little more.
	var keep := int(_capacity()) + 8
	if _seen.size() > keep:
		var seqs := _seen.keys()
		seqs.sort()
		for k in seqs.slice(0, seqs.size() - keep):
			_seen.erase(k)
	_on_changed()


func _process(_dt: float) -> void:
	# Failing can begin between lines (a dead helper sends none).
	if active() and Rally.failing("service") != _ghost:
		_on_changed()


func _on_changed() -> void:
	_ghost = Rally.failing("service")
	var sig := "%s|%d|%s|%s|%d" % [active(), head(), _ghost, Rally.state.get("rally", {}).get("voyage"), _seen.size()]
	if sig != _sig:
		_sig = sig
		queue_redraw()
		redrawn.emit()


func head() -> int:
	return int(Rally.state.get("ledger", {}).get("head", 0))


func _capacity() -> float:
	return maxf(0.0, floor((frame_size.x - 2.0 * MARGIN) / PITCH))


## x of the record `seq` (the head at the right end).
func x_of(seq: int) -> float:
	return frame_size.x - MARGIN - float(head() - seq) * PITCH


## The newest landing this session has seen: its seq, or -1.
func newest_landing() -> int:
	var best := -1
	for seq in _seen:
		if _seen[seq]["change"] == "merge" and seq > best:
			best = seq
	return best


func _draw() -> void:
	if not active() or frame_size == Vector2.ZERO or head() <= 0:
		return
	# Past two intervals down: the ghost register, dimmed and dated.
	var service := not Rally.failing("service")
	var frame := Palette.hull_frame()
	var cool := Palette.color("cool")
	var gold := Palette.color("core")
	var light := Palette.color("light")
	var dim := 1.0 if service else 0.45   # last known: dated, not gone
	var top := y + 3.0
	var landing := newest_landing()
	var n := int(_capacity())
	for i in n:
		var seq := head() - i
		if seq <= 0:
			break
		var x := x_of(seq)
		var kind: String = _seen.get(seq, {}).get("change", "")
		if seq == landing:
			draw_line(Vector2(x, y - 4.0), Vector2(x, top + TICK[2]), Palette.dim(gold, 0.9 * dim), 1.4, true)
		elif kind == "verify":
			draw_line(Vector2(x, top), Vector2(x, top + TICK[1]), Palette.dim(cool, 0.7 * dim), 1.0, true)
		else:
			draw_line(Vector2(x, top), Vector2(x, top + TICK[0]), Palette.dim(frame, (0.4 if kind != "" else 0.22) * dim), 1.0, true)
	_draw_ticker(service, light, gold)


func _draw_ticker(service: bool, light: Color, gold: Color) -> void:
	var font := Palette.FONT
	var base := y + 40.0      # the ticker's caps start 25 px under the longest tick
	var left := MARGIN
	var head_text := "LEDGER %s" % _thousands(head())
	if not service:
		head_text += " · " + WATCHMAN.as_of(Rally.read_at("ledger"))
	draw_string(font, Vector2(left, base), head_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Palette.dim(light, 0.6 if service else 0.4))
	left += font.get_string_size(head_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 24.0
	var right := frame_size.x - MARGIN
	var pct := _voyage()
	if pct != "":
		var w := font.get_string_size(pct, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		draw_string(font, Vector2(right - w, base), pct, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Palette.dim(light, 0.6))
		right -= w
		# Under the counter, its own width: the words fill as it goes (Josh's
		# pick, YGG-75).
		_draw_hairline(Vector2(right, base + 6.0), w, _voyage_frac(), light)
		right -= 24.0
	var seqs := _seen.keys()
	seqs.sort()
	var parts := PackedStringArray()
	for seq in seqs.slice(maxi(0, seqs.size() - LAST)):
		var r: Dictionary = _seen[seq]
		if not VERBS.has(r["change"]):
			continue
		parts.insert(0, "%s %s %s" % [_hhmm(r["at_ms"]), VERBS[r["change"]], r["story"]])
	var text := " · ".join(parts)
	while text != "" and font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x > right - left:
		parts.remove_at(parts.size() - 1)
		text = " · ".join(parts)
	draw_string(font, Vector2(left, base), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Palette.dim(light, 0.45))


## The voyage hairline (YGG-75): a dim track of `w` px from `at`, lit from
## its left end to `frac` of it. Clear of the trunk and the ticker: it sits
## on the counter's own line, inside the counter's reserved run.
func _draw_hairline(at: Vector2, w: float, frac: float, light: Color) -> void:
	draw_line(at, at + Vector2(w, 0.0), Palette.dim(light, 0.18), 1.0, true)
	if frac > 0.0:
		draw_line(at, at + Vector2(w * clampf(frac, 0.0, 1.0), 0.0), Palette.dim(light, 0.6), 1.0, true)


## How far the voyage has come, 0..1, as the counter reads it: done over
## total as it stands, 0 for a fresh rally, 1 in berth (the last arrived).
func _voyage_frac() -> float:
	var r: Dictionary = Rally.state.get("rally", {})
	if not r.get("open", false):
		return 1.0
	var v = r.get("voyage")
	if not v is Dictionary or int(v.get("total", 0)) <= 0:
		return 0.0
	return clampf(float(v.get("done", 0)) / float(v.get("total", 1)), 0.0, 1.0)


## The open rally's own stories (YGG-65), as the helper counts them from
## the ledger since its open-rally record: "VOYAGE 0xE · 24 / 26 · 92%".
## A fresh rally with none yet reads "VOYAGE 0xE · 0%"; in berth the last
## rally has arrived, "VOYAGE 0xD · 100%", whatever it left open (YGG-69).
## The percentage is the helper's, done over total as it stands. The
## lifetime roadmap count is the dashboard's, not the hull's.
func _voyage() -> String:
	var r: Dictionary = Rally.state.get("rally", {})
	if not r.get("open", false):
		var last = r.get("last")
		if last is Dictionary:
			return "VOYAGE %s · 100%%" % CLOCK.rally_number(str(last.get("name", "")))
		return ""
	var v = r.get("voyage")
	if not v is Dictionary:
		return ""
	var num := CLOCK.rally_number(str(r.get("name", "")))
	var total := int(v.get("total", 0))
	var text := "VOYAGE %s · 0%%" % num if total <= 0 else \
		"VOYAGE %s · %d / %d · %d%%" % [num, int(v.get("done", 0)), total, int(v.get("pct", 0))]
	if not v.get("complete", true):
		text += " …"
	return text


static func _hhmm(at_ms: float) -> String:
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var t := Time.get_datetime_dict_from_unix_time(int(at_ms / 1000.0) + bias)
	return "%02d:%02d" % [t["hour"], t["minute"]]


static func _thousands(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(-3)
	return s + out
