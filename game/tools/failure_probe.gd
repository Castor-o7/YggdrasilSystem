extends Node
## Failure rendering (YGG-19; 01-data-feed.md "Failure"), against the
## synthetic rally: a blip shows nothing; past two intervals down the
## instruments fail (rabbits), their last known values go to the ghost
## register with "as of"; the feed's own fault is named on the help card and
## never on the hull. Windowed, shots go to screenshots/failure/:
##   godot --path game res://tools/failure_probe.tscn
## Exits 1 on any failure.

var _fails := 0


## A source that never speaks: a helper still starting, or one that hangs.
class Silent extends RallySource:
	func start() -> void:
		pass
	func stop() -> void:
		pass
	func source_name() -> String:
		return "silent"


func _ready() -> void:
	OS.low_processor_usage_mode = false
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.persist = false
	add_child(main)
	await _frames(10)
	var headless := DisplayServer.get_name() == "headless"
	var dir := ProjectSettings.globalize_path("res://../screenshots/failure")
	if not headless:
		DirAccess.make_dir_recursive_absolute(dir)
	var hull: Node = main.get_node("Hull")
	var w: SigilBlock = null
	for c in hull.get_children():
		if c is SigilBlock and c.title == "watchman":
			w = c
	var dial: Node = w.get_node("Dial")

	# A fresh source that hasn't spoken: calm (LINKING), then failing past
	# two intervals of silence.
	Rally.use_source(Silent.new())
	Rally.interval = 2.0   # the grace is two of them; the default 30 s would make this a minute
	await _frames(2)
	_check(not Rally.up("service") and not Rally.failing("service") and not w.failing, "fresh start: not read yet, not failing")
	# Wall-clock waits: down_for is wall time, and headless frames are slow.
	await _until(func() -> bool: return Rally.down_for("service") >= Rally.interval)
	_check(Rally.down_for("service") < 2.0 * Rally.interval and not Rally.failing("service") and not w.failing and Register.level() == Register.CALM, "fresh start, one interval unread: still calm (%.1f s)" % Rally.down_for("service"))
	await _until(func() -> bool: return Rally.down_for("service") >= 3.0 * Rally.interval)
	await _frames(2)
	_check(Rally.failing("service") and w.failing, "fresh start, three intervals unread: failing")

	# The service goes down at 15 s (since_ms says so) with a 2 s interval.
	var src := Rally.use_synthetic("service_down")
	src.seek(14.0)
	await _seconds(0.9)
	src.seek(16.0)        # one second down: a blip
	await _frames(4)
	_check(not Rally.up("service") and not Rally.failing("service"), "a blip: down, not failing")
	_check(not w.failing and not dial._proposed.has("rally:service"), "a blip: no rabbits, nothing proposed")
	src.seek(20.0)        # five seconds down: past two intervals
	await _frames(4)
	_check(Rally.failing("service"), "past two intervals: failing (down %.1f s)" % Rally.down_for("service"))
	_check(w.failing and Register.level() == Register.CRITICAL, "past two intervals: rabbits, critical")
	_check(Rally.hull_reason("service") == "the service took too long to reply", "the hull names what the feed read")
	_check(Rally.feed_fault() == "", "the service's fault is not the feed's")
	var lines: Array = dial._lines(dial._rows(), false)
	_check(str(lines[-1][0]).begins_with("AS OF "), "the ghost register is dated: %s" % lines[-1][0])
	_check(hull.ledger.head() > 0, "the ledger keeps its last head")
	_check(w.text_floor() > 0.0 and w.text_floor() < 27.0, "failing: the text floor (%.1f) is above the calm caps row" % w.text_floor())
	await _shot(dir, "service_down", headless)

	# The feed itself fails: the hull says only that it is lost.
	src = Rally.use_synthetic("calm")
	src.seek(10.0)
	await _frames(4)
	src.set_process(false)   # a helper that fails says nothing more
	src.failed.emit("the rally helper exited (2): No such file /x/viewer.json")
	await _frames(4)
	_check(Rally.hull_reason("service") == "the rally feed is lost", "feed fault: the hull says the feed is lost")
	_check(Rally.feed_fault().contains("viewer.json"), "feed fault: the help card has the detail")
	await _seconds(2.0 * Rally.interval + 0.5)   # past two intervals
	var band_line := Register.line(Register.shown())
	_check(band_line.contains("THE RALLY FEED IS LOST") and not band_line.contains("VIEWER.JSON"), "feed fault: the band says the feed is lost, no detail (%s)" % band_line)
	main._key_card.set_shown(true)
	await _seconds(0.5)
	_check(main._key_card._fault.contains("viewer.json"), "feed fault: the key card carries it")
	await _shot(dir, "feed_fault_card", headless)
	main._key_card.set_shown(false)

	src = Rally.use_synthetic("marshal_down")
	src.seek(14.0)
	await _seconds(0.9)
	src.seek(20.0)
	await _frames(4)
	_check(dial._proposed.has("rally:marshal"), "marshal past two intervals: proposed")

	Rally.stop()
	await _frames(4)
	_check(Rally.feed_fault() == "" and not w.failing, "stopped: no fault, no rabbits")
	print("failure_probe: %s (%d failed)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	get_tree().quit(1 if _fails else 0)


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _until(ok: Callable) -> void:
	while not ok.call():
		await get_tree().process_frame


func _seconds(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(dir: String, name: String, headless: bool) -> void:
	await _frames(6)
	if headless:
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, name])
	print("  wrote %s.png" % name)
