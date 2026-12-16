extends Node
## The register (YGG-4), checked and photographed: its rules asserted, then
## the cockpit in calm, caution and critical, full frame, written to
## screenshots/register/. Run windowed (the shots need a renderer):
##   godot --path game res://tools/register_probe.tscn
## Headless it checks the rules and skips the shots.

var _fails := 0


func _ready() -> void:
	OS.low_processor_usage_mode = false
	_rules()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.persist = false
	add_child(main)
	await _frames(20)
	var headless := DisplayServer.get_name() == "headless"
	var dir := ProjectSettings.globalize_path("res://../screenshots/register")
	if not headless:
		DirAccess.make_dir_recursive_absolute(dir)
	var hull: Node = main.get_node("Hull")
	var nerv: Control = null
	for c in hull.get_children():
		if c is Control and c.get("title") == "nerviewer":
			nerv = c
	Register.clear_all()
	await _shot(dir, "calm", headless)
	_check(Palette.mood == 0.0 and nerv.fault == Register.CALM, "calm: no mood, no fault")

	Register.propose("gull", Register.CAUTION, "vibrant-gull idle 24 min", "no claim moving", "", _ago(24 * 60))
	Register.propose("tmp", Register.CAUTION, "/tmp 72%", "ci-local's scratch growing", "nerviewer", _ago(3 * 60))
	await _frames(4)
	_check(Register.shown().get("key") == "gull", "caution: the oldest shows first")
	_check(Register.waiting() == 1, "caution: +1 waits")
	_check(nerv.fault == Register.CAUTION, "caution: the instrument at fault warms")
	_check(Palette.mood == 0.0, "caution: no mood")
	await _shot(dir, "caution", headless)

	Register.propose("rally", Register.CRITICAL, "rally down", "6300 refused", "", _ago(60))
	await _frames(4)
	_check(Register.shown().get("key") == "rally", "critical: a higher level never waits")
	_check(Register.waiting() == 2, "critical: +2 wait")
	_check(Palette.mood == 1.0 and Palette.hull_frame() != Palette.color("frame"), "critical: the hull's frame turns, the void's does not")
	await _shot(dir, "critical", headless)

	Register.clear("rally")
	await _frames(2)
	_check(Register.shown().is_empty(), "hold: nothing steps up at once")
	_check(Palette.mood == 0.0, "hold: the mood follows the level at once")
	await _seconds(Register.HOLD + 0.3)
	_check(Register.shown().get("key") == "gull", "hold: the next steps up after HOLD")
	Register.clear_all()
	await _frames(2)
	_check(nerv.fault == Register.CALM and Register.shown().is_empty(), "cleared: calm again")

	print("register_probe: %s (%d failed)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	get_tree().quit(1 if _fails else 0)


## The rules that need no scene.
func _rules() -> void:
	Register.clear_all()
	var before := Register.refused
	_check(not Register.propose("x", Register.CAUTION, "held", ""), "a proposal without why is refused")
	_check(not Register.propose("x", Register.CAUTION, "", "a reason"), "a proposal without what is refused")
	_check(Register.refused == before + 2 and Register.level() == Register.CALM, "refusals change nothing")
	Register.propose("a", Register.CAUTION, "a", "why a", "", _ago(10))
	var since: float = Register.shown()["since"]
	Register.propose("a", Register.CAUTION, "a", "why a, updated")
	_check(Register.shown()["since"] == since, "an update keeps its first since")
	Register.propose("a", Register.CALM, "a", "fine now")
	_check(Register.level() == Register.CALM, "proposing calm clears")
	Register.clear_all()
	_dismissal()


## YGG-62: dismissed until it changes; out of the band, count and level; a
## dismissed critical marked; kept by content across a restart.
func _dismissal() -> void:
	var file := OS.get_temp_dir().path_join("ygg-register-probe-%d.json" % OS.get_process_id())
	Register.dismissed_file = file
	Register.persist = true
	Register.propose("op", Register.CAUTION, "operator needed", "1 urgent in the inbox", "watchman", _ago(60), "4242")
	Register.propose("disk", Register.CAUTION, "disk 91%", "filling", "lamplighter", _ago(30))
	_check(Register.shown().get("key") == "op" and Register.waiting() == 1, "dismiss: two cautions, the oldest shown")
	_check(Register.dismiss("op") and Register.is_dismissed("op"), "dismiss: the operator item dismissed")
	_check(Register.shown().get("key", "") in ["", "disk"] and Register.waiting() == 0, "dismiss: it leaves the band and the count")
	_check(Register.fault("watchman") == Register.CALM, "dismiss: its instrument is no longer at fault")
	Register.propose("op", Register.CAUTION, "operator needed", "1 urgent in the inbox", "watchman", 0.0, "4242")
	_check(Register.is_dismissed("op"), "dismiss: the same content re-proposed stays hidden")
	Register.propose("op", Register.CAUTION, "operator needed", "1 urgent in the inbox", "watchman", 0.0, "4243")
	_check(not Register.is_dismissed("op"), "dismiss: a new urgent seq brings it back")
	Register.dismiss("op")
	Register.propose("op", Register.CAUTION, "operator needed", "2 urgent in the inbox", "watchman", 0.0, "4243")
	_check(not Register.is_dismissed("op"), "dismiss: a changed why brings it back")
	Register.dismiss("op")
	Register.dismiss("disk")
	_check(Register.level() == Register.CALM and not Register.dismissed_critical(), "dismiss: all cautions dismissed reads calm, no mark")
	Register.propose("svc", Register.CRITICAL, "rally unreachable", "6300 refused", "watchman")
	Register.dismiss("svc")
	_check(Register.level() == Register.CALM and Register.dismissed_critical(), "dismiss: a dismissed critical leaves its mark")
	Register.propose("svc", Register.CAUTION, "rally unreachable", "6300 refused", "watchman")
	_check(not Register.is_dismissed("svc") and Register.level() == Register.CAUTION, "dismiss: a changed level brings it back")
	Register.dismiss("svc")
	# A restart: the items are proposed afresh, the dismissals come from the file.
	var kept: Dictionary = Register._dismissed.duplicate()
	Register._dismissed = {}
	Register.clear_all()
	Register.persist = true
	var back := Register._dismissed.keys()
	back.sort()
	var want := kept.keys()
	want.sort()
	_check(back == want and kept.size() == 3, "persist: dismissals read back from the file (%d)" % kept.size())
	Register.propose("disk", Register.CAUTION, "disk 91%", "filling", "lamplighter")
	_check(Register.is_dismissed("disk"), "persist: a restart doesn't re-raise a dismissed item")
	# Gone and back: a fault that clears forgets it was dismissed.
	Register.clear("disk")
	Register.propose("disk", Register.CAUTION, "disk 91%", "filling", "lamplighter")
	_check(not Register.is_dismissed("disk"), "a cleared item that returns shows again")
	Register.persist = false
	Register._dismissed = {}
	Register.dismissed_file = "user://register_dismissed.json"
	Register.clear_all()
	DirAccess.remove_absolute(file)


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _ago(s: float) -> float:
	return Time.get_unix_time_from_system() - s


func _frames(n: int) -> void:
	for i in n:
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
