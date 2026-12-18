extends Node
## A stale Marshal status (YGG-79). A team holding a claim whose status the
## daemon stamped more than STATUS_STALE_S ago gets a dim dot past its second
## line, and that line dims a step; a fresh status, or one the daemon gave no
## time for, gets neither. No new words on the crown: the status and its age
## are on the hover line only. On the synthetic stale_status rally (statuses:
## deft-pelican 2 h, steely-ridge 5 min, vibrant-gull undated).
## Windowed it keeps stills in screenshots/stale_status/: marked.png around
## deft-pelican's label, hover.png with its hover line.
##   godot --headless --path game res://tools/stale_status_probe.tscn
## Exits 1 on any failure.

const TREE := preload("res://scenes/void/tree.gd")

var _fails := 0
var _checks := 0
var _main: Node


func _ready() -> void:
	OS.low_processor_usage_mode = false
	var now := Time.get_unix_time_from_system()

	# The rule, on its own.
	var held := {"alive": true, "story": "DSM-1", "status": "reading", "status_at": now - 3600.0}
	_check(TREE.status_stale(held, now), "an hour-old status with a claim held is stale")
	_check(not TREE.status_stale(held.merged({"status_at": now - 600.0}, true), now), "a ten-minute-old one isn't")
	_check(not TREE.status_stale(held.merged({"status_at": 0.0}, true), now), "one with no daemon time isn't: unknown isn't old")
	_check(not TREE.status_stale(held.merged({"story": ""}, true), now), "nor without a claim")
	_check(not TREE.status_stale(held.merged({"status": " "}, true), now), "nor without a status")
	_check(not TREE.status_stale(held.merged({"alive": false}, true), now), "nor a parked team")
	_check(not TREE.status_stale({"alive": true}, now), "nor an app without the fields (out of rally mode)")

	# The hover line.
	var line: String = TREE.hover_text("How hard the rally works", "DSM-125: reading", 7200.0)
	_check(line == "How hard the rally works  ·  DSM-125: reading, 2H 00M", "hover: %s" % line)
	_check(TREE.hover_text("Title", "") == TREE.hover_line("Title"), "no status, the title alone")
	_check(TREE.hover_text("Title", "undated", -1.0) == "Title  ·  undated", "no daemon time, no age")
	var long_title := "x".repeat(200)
	var cut: String = TREE.hover_text(long_title, "s".repeat(90), 60.0)
	_check(cut.length() <= TREE.HOVER_CHARS + 2 and cut.ends_with("…, 1M"),
		"a long title and status are cut, the age kept (%d chars)" % cut.length())

	# On the synthetic rally.
	_main = load("res://scenes/main.tscn").instantiate()
	_main.persist = false
	add_child(_main)
	var tree: Node2D = _main.tree
	_main._rally_scenario = "stale_status"
	_main.set_rally(true)
	var waited := 0.0
	while not (tree._rally and _grown(tree, ["deft-pelican", "steely-ridge", "vibrant-gull"])) and waited < 60.0:
		await get_tree().create_timer(0.25).timeout
		waited += 0.25
	_check(tree._rally, "the tree is in rally mode")
	var pel = Rally.apps.get("deft-pelican")
	_check(pel != null and pel.status == "DSM-125: reading the drift log" and pel.status_at > 0.0,
		"deft-pelican's status and its time reach the team")
	var marks := {}
	for entry in tree._laid:
		var lab: Dictionary = tree._label(entry)
		marks[str(entry[2].id)] = lab.mark != Vector2.INF
	_check(marks.get("deft-pelican", false), "deft-pelican, two hours stale with its claim, is marked")
	_check(not marks.get("steely-ridge", true), "steely-ridge, five minutes, isn't")
	_check(not marks.get("vibrant-gull", true), "vibrant-gull, undated, isn't")
	_check(not marks.get("balmy-earwig", true), "balmy-earwig, no status, isn't")
	await get_tree().process_frame
	var dots: Array = tree._caption_ops.filter(func(op): return op[0] == "dot")
	_check(dots.size() == 1, "one dot on the crown (%d)" % dots.size())
	var texts := PackedStringArray()
	for op in tree._caption_ops:
		if op[0] == "text":
			texts.append(str(op[2]))
	_check(not " ".join(texts).contains("drift log"), "no status words on the crown")
	await _still(tree, "deft-pelican", "marked")

	# Its hover line carries the status and its age.
	for entry in tree._laid:
		if str(entry[2].id) == "deft-pelican":
			var pts: PackedVector2Array = entry[4]
			tree.pointer = pts[pts.size() * 2 / 3]
	await get_tree().create_timer(1.0).timeout
	_check(tree._hover_text.contains("DSM-125: reading the drift log, 2H"), "hover: %s" % tree._hover_text)
	await _still(tree, "deft-pelican", "hover")
	Rally.stop()
	print("stale_status_probe: %d checks, %d failed" % [_checks, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


func _grown(tree: Node2D, ids: Array) -> bool:
	var n := 0
	for entry in tree._laid:
		if str(entry[2].id) in ids and entry[1].growth >= 1.0 and entry[1].show >= 0.5:
			n += 1
	return n == ids.size()


func _still(tree: Node2D, id: String, name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	for i in 20:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var dir := ProjectSettings.globalize_path("res://../screenshots/stale_status")
	DirAccess.make_dir_recursive_absolute(dir)
	var at := Vector2(img.get_width() / 2.0, img.get_height() / 2.0)
	for entry in tree._laid:
		if str(entry[2].id) == id:
			var lab: Dictionary = tree._label(entry)
			at = tree.get_global_transform_with_canvas() * lab.rect.get_center()
	if name == "hover":
		at = tree.get_global_transform_with_canvas() * tree._hover_rect().get_center()
	var w := img.get_width()
	var h := img.get_height()
	var x0 := clampi(int(at.x) - 360, 0, w - 720)
	var y0 := clampi(int(at.y) - 170, 0, h - 340)
	img.get_region(Rect2i(x0, y0, 720, 340)).save_png("%s/%s.png" % [dir, name])
	img.save_png("%s/%s_wide.png" % [dir, name])


func _check(ok: bool, what: String) -> void:
	_checks += 1
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1
