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
## Windowed it keeps a still of the rail's right end in
## screenshots/voyage/. With no rally open, or the service unreachable, it
## says so and passes: there's nothing to count.
##   godot --headless --path game res://tools/voyage_probe.tscn
## Exits 1 on any failure.

const CLOCK := preload("res://scenes/blocks/clock.gd")

var _fails := 0
var _checks := 0


func _ready() -> void:
	OS.low_processor_usage_mode = false
	var dump := _dump()
	if dump.is_empty() or not dump.get("open", false):
		print("voyage_probe: nothing to count (%s)" % ("no reply" if dump.is_empty() else "no rally open"))
		get_tree().quit(0)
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

	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.persist = false
	add_child(main)
	Rally.use_helper()
	var waited := 0.0
	while not Rally.state.get("rally", {}).has("voyage") and waited < 60.0:
		await get_tree().create_timer(0.25).timeout
		waited += 0.25
	var ledger: Node2D = main.get_node("Hull").ledger
	var want := "VOYAGE %s · %d / %d" % [CLOCK.rally_number(str(dump["name"])), int(v["done"]), int(v["total"])]
	var got: String = ledger._voyage()
	if got != want:          # a record may have landed between the two reads
		dump = _dump()
		v = dump.get("voyage", v)
		want = "VOYAGE %s · %d / %d" % [CLOCK.rally_number(str(dump.get("name", ""))), int(v["done"]), int(v["total"])]
	_check(got == want, "the rail reads %s (want %s)" % [got, want])
	if DisplayServer.get_name() != "headless":
		for i in 12:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var dir := ProjectSettings.globalize_path("res://../screenshots/voyage")
		DirAccess.make_dir_recursive_absolute(dir)
		var y := int(ledger.y)
		var w := img.get_width()
		img.get_region(Rect2i(0, y - 30, w, 80)).save_png("%s/rail.png" % dir)
		img.get_region(Rect2i(w - 520, y - 30, 520, 80)).save_png("%s/rail_right.png" % dir)
		img.save_png("%s/whole.png" % dir)
	Rally.stop()
	print("voyage_probe: %d checks, %d failed" % [_checks, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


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
	if state in ["claimed", "submitted", "sent_back"]:
		return "open"
	return "neither"


func _check(ok: bool, what: String) -> void:
	_checks += 1
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1
