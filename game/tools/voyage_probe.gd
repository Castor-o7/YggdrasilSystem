extends Node
## The hull's voyage counter on today's real records (YGG-65). Josh: the
## bottom-right count must show the rally honestly, not every story ever.
## Read-only: it runs the helper as the cockpit does, with its pairing.
##  1. `yggrally --voyage`: the helper's tally of the open rally's stories
##     beside the service's own state of each (/v1/stories). Each must agree
##     on done (verified) / open (claimed, submitted, sent back) / neither,
##     and the counts must be those of the service's states.
##  2. The cockpit on the live helper: the rail must read
##     "VOYAGE <n> · done / total", the same counts, and no ROADMAP.
##  0. First, on the synthetic voyage (YGG-69): closed (berth: the last
##     rally at 100%), reopened fresh ("· 0%"), open ("done / total ·
##     pct%", the pct floor(100·done/total) as it stands), and closed
##     again at 100%.
## Windowed it keeps a still of the rail's right end for each, in
## screenshots/voyage/. With no rally open, or the service unreachable, the
## live part says so and passes: there's nothing to count.
##   godot --headless --path game res://tools/voyage_probe.tscn
## Exits 1 on any failure.

const CLOCK := preload("res://scenes/blocks/clock.gd")

var _fails := 0
var _checks := 0


var _main: Node


func _ready() -> void:
	OS.low_processor_usage_mode = false
	_main = load("res://scenes/main.tscn").instantiate()
	_main.persist = false
	add_child(_main)
	await _cases()
	var dump := _dump()
	if dump.is_empty() or not dump.get("open", false):
		print("  live: nothing to count (%s)" % ("no reply" if dump.is_empty() else "no rally open"))
		_finish()
		return
	var v: Dictionary = dump["voyage"]
	var done := 0
	var total := 0
	for story in dump["stories"]:
		var row: Dictionary = dump["stories"][story]
		var ours := _class(row["helper"])
		var theirs := _class(row["service"])
		_check(ours == theirs, "%s: the helper's %s (%s) is the service's %s (%s)" % [story, ours, row["helper"], theirs, row["service"]])
		if theirs != "neither":
			total += 1
		if theirs == "done":
			done += 1
	_check(int(v["done"]) == done and int(v["total"]) == total,
		"the tally %d / %d is the service's states' %d / %d" % [v["done"], v["total"], done, total])
	_check(v.get("complete", false), "the tally read to the ledger's head")
	print("  %s: %d stories since record %d, %d done, %d open" % [dump["name"], total, v["since_seq"], done, int(v["open"])])

	# The live rail needs the built helper (helper/build.sh): without it the
	# source fails and Rally.state keeps the synthetic rally above, so say
	# that, rather than compare the rail with a leftover (YGG-78).
	var path := HelperRallySource.helper_path()
	if not FileAccess.file_exists(path):
		_check(false, "the rally helper is at %s (run helper/build.sh first)" % path)
		_finish()
		return
	Rally.use_helper()
	# Wait for the helper's own state, the dump's open rally by name with its
	# voyage: the synthetic cases leave a rally in Rally.state, and a source
	# swap doesn't clear it (YGG-78).
	var waited := 0.0
	while not _helpers(dump) and waited < 60.0:
		await get_tree().create_timer(0.25).timeout
		waited += 0.25
	_check(_helpers(dump), "the helper's state came within 60 s (%.2f s)" % waited)
	var ledger: Node2D = _main.get_node("Hull").ledger
	var want := _want(dump)
	var got: String = ledger._voyage()
	if got != want:          # a record may have landed between the two reads
		dump = _dump()
		want = _want(dump)
		got = ledger._voyage()
	_check(got == want, "the rail reads %s (want %s)" % [got, want])
	await _still("live")
	_finish()


func _finish() -> void:
	Rally.stop()
	print("voyage_probe: %d checks, %d failed" % [_checks, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


## Whether Rally.state holds the helper's own reading of the dump's rally:
## open, under the dump's name, with its voyage (YGG-78).
func _helpers(dump: Dictionary) -> bool:
	var r: Dictionary = Rally.state.get("rally", {})
	return r.get("open", false) and str(r.get("name", "")) == str(dump.get("name", "")) \
		and r.get("voyage") is Dictionary


## The rail's text for a --voyage dump.
static func _want(dump: Dictionary) -> String:
	var v: Dictionary = dump.get("voyage", {})
	var num := CLOCK.rally_number(str(dump.get("name", "")))
	if int(v.get("total", 0)) <= 0:
		return "VOYAGE %s · 0%%" % num
	return "VOYAGE %s · %d / %d · %d%%" % [num, int(v["done"]), int(v["total"]), int(v.get("pct", 0))]


## Fresh, open, closed and reopened, on the synthetic voyage (YGG-69).
func _cases() -> void:
	var ledger: Node2D = _main.get_node("Hull").ledger
	var src := Rally.use_synthetic("voyage")
	var before := CLOCK.rally_number(src.LAST_NAME)
	var ours := CLOCK.rally_number(src.NAME)
	src.seek(2.0)
	await _frames(4)
	_check(ledger._voyage() == "VOYAGE %s · 100%%" % before, "closed: the last rally has arrived (%s)" % ledger._voyage())
	_check(is_equal_approx(ledger._voyage_frac(), 1.0), "closed: the hairline is full (%.2f)" % ledger._voyage_frac())
	await _still("closed_before")
	src.seek(6.0)
	await _frames(4)
	_check(ledger._voyage() == "VOYAGE %s · 0%%" % ours, "reopened, fresh: 0%%, no n/0 (%s)" % ledger._voyage())
	_check(ledger._voyage_frac() == 0.0, "fresh: the hairline is empty (%.2f)" % ledger._voyage_frac())
	await _still("fresh")
	var honest := true
	var samples := 0
	for k in range(12, 80, 3):
		src.seek(float(k))
		await _frames(2)
		var text: String = ledger._voyage()
		if text.count("·") != 2:
			continue
		var frac := text.get_slice("·", 1).strip_edges()
		var done := int(frac.get_slice("/", 0))
		var total := int(frac.get_slice("/", 1))
		var pct := int(text.get_slice("·", 2).strip_edges().trim_suffix("%"))
		honest = honest and total > 0 and pct == (100 * done) / total \
			and is_equal_approx(ledger._voyage_frac(), float(done) / float(total))
		samples += 1
	_check(honest and samples > 5, "open: the pct is floor(100·done/total) as it stands, and the hairline done/total (%d readings)" % samples)
	src.seek(50.0)
	await _frames(4)
	var open: String = ledger._voyage()
	_check(open.begins_with("VOYAGE %s · " % ours) and open.count("·") == 2 and open.ends_with("%"),
		"open: reads done / total · pct%% (%s)" % open)
	await _still("open")
	src.seek(85.0)
	await _frames(4)
	_check(ledger._voyage() == "VOYAGE %s · 100%%" % ours, "closed: 100%%, whatever was left open (%s)" % ledger._voyage())
	_check(is_equal_approx(ledger._voyage_frac(), 1.0), "closed: the hairline is full (%.2f)" % ledger._voyage_frac())
	await _still("closed")
	Rally.stop()


## Windowed: the rail's right end, as screenshots/voyage/<name>.png, then
## the whole width of the bottom, <name>_wide.png, for where the hairline
## sits against the trunk.
func _still(name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var ledger: Node2D = _main.get_node("Hull").ledger
	await _frames(12)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var dir := ProjectSettings.globalize_path("res://../screenshots/voyage")
	DirAccess.make_dir_recursive_absolute(dir)
	var y := int(ledger.y)
	var w := img.get_width()
	img.get_region(Rect2i(w - 520, y - 30, 520, 80)).save_png("%s/%s.png" % [dir, name])
	img.get_region(Rect2i(0, y - 120, w, 170)).save_png("%s/%s_wide.png" % [dir, name])


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## What the helper prints for --voyage, run from this checkout's helper.
func _dump() -> Dictionary:
	var out := []
	var helper := ProjectSettings.globalize_path("res://../helper/yggrally.py")
	OS.execute("python3", [helper, "--voyage"], out)
	var d = JSON.parse_string(out[0] if not out.is_empty() else "")
	return d if d is Dictionary and d.get("kind", "") == "voyage" else {}


static func _class(state: String) -> String:
	if state == "verified":
		return "done"
	if state in ["claimed", "submitted", "in_review", "sent_back"]:   # the service says in_review for submitted
		return "open"
	return "neither"


func _check(ok: bool, what: String) -> void:
	_checks += 1
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1
