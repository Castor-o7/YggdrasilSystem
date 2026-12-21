extends Node
## The caretakers' own status lines (YGG-87): one short line under the
## watchman's and the lamplighter's discs, from the feed's
## caretakers.<role>.status. Caps, one line, cut and never wrapped; stale as a
## team's is (YGG-79), a step dimmer with a dot past its end. Headless it
## checks the rule; windowed, on the synthetic calm rally with the watchman's
## status fresh and the lamplighter's two hours old, it keeps stills in
## screenshots/caretaker_status/: discs.png around the two discs, wide.png.
##   godot --headless --path game res://tools/caretaker_status_probe.tscn
## Exits 1 on any failure.

const WATCHMAN := preload("res://scenes/blocks/watchman.gd")
const TREE := preload("res://scenes/void/tree.gd")

var _fails := 0
var _checks := 0


func _ready() -> void:
	OS.low_processor_usage_mode = false
	var now := Time.get_unix_time_from_system()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.persist = false
	add_child(main)
	var src := Rally.use_synthetic("calm")
	src.caretakers = _pair(now, now - 300.0, now - 7200.0)
	src.seek(10.0)
	await _seconds(1.0)

	var w := WATCHMAN.status_line("watchman", now)
	var l := WATCHMAN.status_line("lamplighter", now)
	_check(w.size() == 3 and w[0] == "READING #351 AT 49C22391", "the watchman's, in caps, without its own name (%s)" % [w])
	_check(not w.is_empty() and not w[2], "five minutes old: not stale")
	_check(l.size() == 3 and l[2], "two hours old: stale")
	_check(not w.is_empty() and not l.is_empty() and l[1].a < w[1].a, "stale is a step dimmer")
	var cases := {
		"none": {"name": "", "state": "none", "why": "no lamplighter on watch", "status": "old words"},
		"empty": {"name": "a", "state": "idle", "status": "  "},
		"undated": {"name": "a", "state": "idle", "status": "x"},
		"lines": {"name": "a", "state": "idle", "status": "one\ntwo", "status_at_ms": (now - 10.0) * 1000.0},
		"named": {"name": "a", "state": "idle", "status": "watchman:"},
	}
	var got := {}
	for k in cases:
		src.caretakers = {"watchman": cases[k], "lamplighter": cases[k]}
		src.seek(10.0)
		await _frames(3)
		got[k] = WATCHMAN.status_line("watchman", now)
	_check(got["none"].is_empty(), "nobody on watch: no line, never a stale name's words")
	_check(got["empty"].is_empty(), "no status: no line")
	_check(got["undated"].size() == 3 and not got["undated"][2], "no daemon time: never stale")
	_check(got["named"].is_empty(), "its own name and nothing more: no line")
	_check(got["lines"].size() == 3 and got["lines"][0] == "ONE TWO", "one line (%s)" % [got.get("lines")])
	var font: Font = Palette.FONT
	var long := WATCHMAN._fit(font, "WATCHMAN: " + "VERY LONG ".repeat(20), 160.0, 9)
	_check(long.ends_with("…") and font.get_string_size(long, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x <= 160.0, "cut to the disc, with an ellipsis")
	_check(SigilBlock.CAPTION_DEPTH >= 14.0 + 13.0 * 4.0, "the quiet rect holds a status and three lines")

	src.caretakers = _pair(now, now - 300.0, now - 7200.0)
	src.seek(10.0)
	await _seconds(1.0)
	await _still(main)
	print("caretaker_status_probe: %s (%d checks, %d failed)" % ["PASS" if _fails == 0 else "FAIL", _checks, _fails])
	get_tree().quit(1 if _fails else 0)


## The watchman fresh, the lamplighter's status two hours old.
func _pair(now: float, w_at: float, l_at: float) -> Dictionary:
	return {
		"watchman": {"name": "seafaring-springbok", "designated": "seafaring-springbok", "state": "working",
			"activity": "thinking", "wake": "waiting", "status": "Watchman: reading #351 at 49c22391",
			"status_at_ms": w_at * 1000.0},
		"lamplighter": {"name": "sapphire-cove", "state": "idle", "activity": "idle", "wake": "waiting",
			"status": "Lamplighter: Marshal roll to 84545be3 done, watching the pin check",
			"status_at_ms": l_at * 1000.0}}


func _still(main: Node) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await _frames(20)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var dir := ProjectSettings.globalize_path("res://../screenshots/caretaker_status")
	DirAccess.make_dir_recursive_absolute(dir)
	img.save_png("%s/wide.png" % dir)
	# Each disc with its lines, side by side: the watchman left, as docked.
	var crops := []
	for title in ["watchman", "lamplighter"]:
		for b in main.get_node("Hull").get_children():
			if b is SigilBlock and b.title == title and b.visible:
				var r: Rect2 = b.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, b.size + Vector2(0.0, SigilBlock.CAPTION_DEPTH))
				crops.append(img.get_region(Rect2i(r.grow(16.0).intersection(Rect2(Vector2.ZERO, img.get_size())))))
	_check(crops.size() == 2, "both discs on screen")
	if crops.size() == 2:
		var a: Image = crops[0]
		var b: Image = crops[1]
		var sheet := Image.create(a.get_width() + b.get_width(), maxi(a.get_height(), b.get_height()), false, a.get_format())
		sheet.fill(Palette.color("ground"))
		sheet.blit_rect(a, Rect2i(Vector2i.ZERO, a.get_size()), Vector2i.ZERO)
		sheet.blit_rect(b, Rect2i(Vector2i.ZERO, b.get_size()), Vector2i(a.get_width(), 0))
		sheet.save_png("%s/discs.png" % dir)
		print("  wrote discs.png %dx%d" % [sheet.get_width(), sheet.get_height()])


func _check(ok: bool, what: String) -> void:
	_checks += 1
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _seconds(s: float) -> void:
	await get_tree().create_timer(s).timeout
