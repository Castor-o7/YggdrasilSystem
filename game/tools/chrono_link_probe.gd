extends Node
## The chrono's link line (YGG-17): RALLY · LINKING, RALLY 0xC · T+hh:mm,
## RALLY · NONE OPEN and RALLY · NO LINK, gone out of rally mode, with SIM
## on a scripted rally. It drives Rally with a silent source and lines fed
## by hand, then a scripted service outage through a real clock block.
## Prints each check and exits 1 on any failure.
## Run: godot --headless --path game res://tools/chrono_link_probe.tscn

const CLOCK := preload("res://scenes/blocks/clock.gd")
const CLOCK_SCENE := preload("res://scenes/blocks/clock.tscn")

var _failed := 0
var _checks := 0


class Silent extends RallySource:
	func start() -> void:
		pass
	func stop() -> void:
		pass
	func source_name() -> String:
		return "silent"


func _ready() -> void:
	var now := Time.get_unix_time_from_system()
	_is("out of rally mode, no line", CLOCK.link_line(Rally, now), "")

	Rally.use_source(Silent.new())
	_is("started, nothing read: linking", CLOCK.link_line(Rally, now), "RALLY · LINKING")
	var opened := int((now - (2 * 3600 + 41 * 60 + 20)) * 1000)
	Rally.ingest({"kind": "state", "interval": 30, "service": {"up": true, "read_at_ms": int(now * 1000)},
		"rally": {"open": true, "name": "0xC", "projects": ["YGG"], "opened_at_ms": opened}, "teams": []})
	_is("read, a rally open: its name and T+", CLOCK.link_line(Rally, now), "RALLY 0xC · T+02:41")
	_is("T+ runs on the wall clock", CLOCK.link_line(Rally, now + 3600), "RALLY 0xC · T+03:41")
	Rally.ingest({"kind": "state", "interval": 30, "service": {"up": true},
		"rally": {"open": true, "name": "0xC Yggdrasil: the rally bridge", "opened_at_ms": opened}, "teams": []})
	_is("the live name: its number only", CLOCK.link_line(Rally, now), "RALLY 0xC · T+02:41")
	_is("an unnamed rally", CLOCK.rally_number(""), "?")
	_is("a long first word is cut", CLOCK.rally_number("0x1234567 big"), "0x1234")
	Rally.ingest({"kind": "state", "interval": 30, "service": {"up": true},
		"rally": {"open": true, "name": "0xC", "opened_at_ms": int((now - 5 * 86400) * 1000)}, "teams": []})
	_is("past 100 hours, whole days", CLOCK.link_line(Rally, now), "RALLY 0xC · T+5d")
	Rally.ingest({"kind": "state", "interval": 30, "service": {"up": true}, "rally": {"open": false}, "teams": []})
	_is("read, none open", CLOCK.link_line(Rally, now), "RALLY · NONE OPEN")
	Rally.ingest({"kind": "state", "interval": 30, "service": {"up": false, "reason": "the service took too long to reply"}})
	_is("the service down: no link", CLOCK.link_line(Rally, now), "RALLY · NO LINK")
	Rally.stop()
	_is("stopped: no line", CLOCK.link_line(Rally, now), "")
	Rally.use_source(Silent.new())
	_is("started again: linking, not the last source's no link", CLOCK.link_line(Rally, now), "RALLY · LINKING")
	Rally.stop()

	# A real clock block on a scripted outage, through its own tick.
	var clock: Node = CLOCK_SCENE.instantiate()
	add_child(clock)
	_check("the line is hidden out of rally mode", not clock.link_label.visible)
	Rally.use_synthetic("service_down")
	var src = Rally.source()
	src.seek(5.0)
	clock._tick()
	_check("scripted, linked: SIM said (%s)" % clock.link_label.text,
		clock.link_label.visible and clock.link_label.text.begins_with("RALLY 0xC · T+") and clock.link_label.text.ends_with(" · SIM"))
	src.seek(20.0)
	clock._tick()
	_is("scripted outage on the block", clock.link_label.text, "RALLY · NO LINK · SIM")
	src.seek(50.0)
	clock._tick()
	_check("back after it (%s)" % clock.link_label.text, clock.link_label.text.begins_with("RALLY 0xC · T+"))
	# The longest line must fit inside the disc's content.
	Rally.ingest({"kind": "state", "interval": 30, "service": {"up": true},
		"rally": {"open": true, "name": "0x1234567 Yggdrasil: the rally bridge",
			"opened_at_ms": int((Time.get_unix_time_from_system() - 99 * 3600 - 3540) * 1000)}, "teams": []})
	clock._tick()
	var font: Font = clock.link_label.get_theme_font("font")
	var wide := font.get_string_size(clock.link_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
	_check("the widest line fits the 200 px disc with room (%s: %.0f px)" % [clock.link_label.text, wide], wide < 150.0)
	Rally.stop()
	clock._tick()
	_check("hidden again once rally mode stops", not clock.link_label.visible)

	print("chrono_link_probe: %d checks, %d failed" % [_checks, _failed])
	get_tree().quit(1 if _failed > 0 else 0)


func _is(what: String, got: String, want: String) -> void:
	_check("%s (%s)" % [what, got], got == want)


func _check(what: String, ok: bool) -> void:
	_checks += 1
	if not ok:
		_failed += 1
	print("%s  %s" % ["ok  " if ok else "FAIL", what])
