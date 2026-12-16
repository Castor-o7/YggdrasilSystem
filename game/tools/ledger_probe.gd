extends Node
## The rail as the ledger (YGG-8) against the synthetic rally, played fast so
## records arrive: what it keeps and draws, asserted; windowed, the rail is
## photographed (screenshots/ledger/):
##   godot --path game res://tools/ledger_probe.tscn
## Exits 1 on any failure.

var _fails := 0


func _ready() -> void:
	OS.low_processor_usage_mode = false
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.persist = false
	add_child(main)
	await _frames(10)
	var headless := DisplayServer.get_name() == "headless"
	var dir := ProjectSettings.globalize_path("res://../screenshots/ledger")
	if not headless:
		DirAccess.make_dir_recursive_absolute(dir)
	var hull: Node = main.get_node("Hull")
	var ledger: Node2D = hull.ledger
	_check(not ledger.active(), "no rally: the ruler")

	var src := Rally.use_synthetic("calm")
	src.speed = 12.0
	await _seconds(4.0)       # about 48 s of rally: six or seven records
	_check(ledger.active() and ledger.head() > 3418, "calm: the head moves (%d)" % ledger.head())
	_check(ledger._seen.size() >= 4, "calm: records kept (%d)" % ledger._seen.size())
	var landing: int = ledger.newest_landing()
	var merges := []
	for seq in ledger._seen:
		if ledger._seen[seq]["change"] == "merge":
			merges.append(seq)
	_check(landing > 0 and landing == merges.max(), "calm: the newest landing is the latest merge (%d)" % landing)
	_check(ledger.x_of(ledger.head()) == ledger.frame_size.x - ledger.MARGIN, "calm: the head sits at the right end")
	_check(ledger._voyage() == "VOYAGE %s · 14 / 17 · 82%%" % ledger.CLOCK.rally_number(src.NAME), "calm: the voyage reads %s" % ledger._voyage())
	await _shot(dir, "calm", headless, hull)

	# One run of its own: a new scenario starts its ledger over.
	src = Rally.use_synthetic("service_down")
	src.seek(14.0)
	await _frames(4)
	var before: int = ledger.head()
	src.seek(20.0)
	await _frames(6)
	_check(not Rally.up("service") and ledger.head() == before, "service down: the last head is kept (%d)" % before)
	await _shot(dir, "service_down", headless, hull)

	Rally.stop()
	await _frames(4)
	_check(not ledger.active(), "stopped: the ruler comes back")
	print("ledger_probe: %s (%d failed)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	get_tree().quit(1 if _fails else 0)


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _seconds(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(dir: String, name: String, headless: bool, hull: Node) -> void:
	await _frames(6)
	if headless:
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [dir, name])
	var y := int(hull.ledger.y)
	img.get_region(Rect2i(0, y - 30, img.get_width(), 80)).save_png("%s/%s_rail.png" % [dir, name])
	print("  wrote %s.png" % name)
