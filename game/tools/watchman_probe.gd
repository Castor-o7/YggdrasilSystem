extends Node
## The watchman's instrument (YGG-7) against the synthetic rally: what it
## shows and what it proposes to the Register, asserted in each scenario,
## and photographed when run windowed (screenshots/watchman/):
##   godot --path game res://tools/watchman_probe.tscn
## Headless it checks and skips the shots. Exits 1 on any failure.

var _fails := 0
var _dir := ""
var _headless := false


func _ready() -> void:
	OS.low_processor_usage_mode = false
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.persist = false
	add_child(main)
	await _frames(10)
	_headless = DisplayServer.get_name() == "headless"
	_dir = ProjectSettings.globalize_path("res://../screenshots/watchman")
	if not _headless:
		DirAccess.make_dir_recursive_absolute(_dir)
	var hull: Node = main.get_node("Hull")
	var w: SigilBlock = null
	for c in hull.get_children():
		if c is SigilBlock and c.title == "watchman":
			w = c
	_check(w != null, "the watchman is docked")
	_check(w in hull.stowed and not w.visible, "no rally: stowed")
	_check(hull.arrangement().get("watchman") == "left:1", "its slot is left:1")

	var src := Rally.use_synthetic("calm")
	src.seek(10.0)
	await _seconds(1.0)   # the fade in
	_check(not (w in hull.stowed) and w.visible, "calm: out of the stow")
	_check(Register.level() == Register.CALM, "calm: nothing proposed")
	_check(not w.failing, "calm: no rabbits")
	await _shot("calm")

	src = Rally.use_synthetic("caution")
	src.seek(30.0)
	await _frames(6)
	var keys := _keys()
	_check(keys.has("rally:operator"), "caution: the operator needed is proposed")
	_check(not keys.keys().any(func(k): return str(k).begins_with("rally:stall:")),
		"caution: vibrant-gull's stall stays off the band (Josh's ruling): the tree says it (%s)" % [keys.keys()])
	# SINCE is the urgent item's own time (YGG-50): caution's need began at
	# 25 s, five seconds before here, and a fresh Register (a restart) keeps it.
	var item_at := float(Rally.state["inbox"]["items"][0]["at_ms"]) / 1000.0
	_check(absf(float(Register._items["rally:operator"]["since"]) - item_at) < 0.01 and Time.get_unix_time_from_system() - item_at > 4.0,
		"caution: the band's SINCE is the urgent item's own time, not now")
	Register.clear_all()
	src.seek(31.0)
	await Rally.changed
	await _frames(2)
	# (seek re-dates the synthetic day against the wall clock: read the item again)
	item_at = float(Rally.state["inbox"]["items"][0]["at_ms"]) / 1000.0
	_check(absf(float(Register._items.get("rally:operator", {}).get("since", 0.0)) - item_at) < 0.01 and Time.get_unix_time_from_system() - item_at > 4.0,
		"caution: a restart's fresh register keeps the item's time")
	# An item from yesterday says its date (YGG-50): DEC 15 13:31, not 13:31.
	var today := Time.get_unix_time_from_system()
	_check(Register.since_words(today, today).length() == 5, "SINCE today: HH:MM (%s)" % Register.since_words(today, today))
	var old := Register.since_words(today - 26.0 * 3600.0, today)
	_check(old.length() > 5 and old.substr(0, 3) in Register.MONTHS, "SINCE yesterday: the date first (%s)" % old)
	_check(Register.line({"what": "operator needed", "why": "1 urgent in the inbox", "since": today - 26.0 * 3600.0}).ends_with("SINCE " + old),
		"the band's line carries it: %s" % Register.line({"what": "operator needed", "why": "1 urgent", "since": today - 26.0 * 3600.0}))
	_check(Register.level() == Register.CAUTION and w.fault == Register.CAUTION, "caution: the watchman is the instrument at fault")
	await _shot("caution")
	src.seek(60.0)
	await _frames(6)
	_check(not _keys().has("rally:operator"), "caution: the need clears when the inbox does")

	src = Rally.use_synthetic("service_down")
	src.seek(20.0)
	await _frames(6)
	_check(_keys().has("rally:service"), "service down: proposed")
	_check(Register.level() == Register.CRITICAL, "service down: critical")
	_check(w.failing, "service down: rabbits")
	await _shot("service_down")
	src.seek(50.0)
	await _frames(6)
	_check(not _keys().has("rally:service") and not w.failing, "service back: cleared")

	src = Rally.use_synthetic("marshal_down")
	src.seek(20.0)
	await _frames(6)
	_check(_keys().has("rally:marshal") and Register.level() == Register.CRITICAL, "marshal down: unreachable is critical")

	src = Rally.use_synthetic("no_reader")
	src.seek(20.0)
	await _frames(6)
	_check(not _keys().has("rally:marshal"), "no reader: never \"marshal unreachable\" (%s)" % [_keys().keys()])
	_check(_keys().has("rally:roster-reader") and _keys()["rally:roster-reader"][0] == Register.CAUTION,
		"no reader: a caution, with the reason")
	_check(str(_keys().get("rally:roster-reader", ["", "", ""])[2]).contains("no roster reader"), "no reader: the helper's reason")
	_check(Register.level() == Register.CAUTION, "no reader: the Register's level is caution, not critical")
	await _shot("no_reader")
	src.seek(50.0)
	await _frames(6)
	_check(not _keys().has("rally:roster-reader"), "no reader: cleared once a roster reads")

	# YGG-47, by YGG-71's stuck rule: a claim with no session has no effort,
	# so it's never stuck; long ages in days.
	var inst: Node = null
	for c in w.get_children():
		if c.has_method("_stall_sweep"):
			inst = c
	var now_ms := int(Time.get_unix_time_from_system() * 1000.0)
	var ses := {"count": 1, "working": 0, "names": ["near-newt"], "wake": "", "activity": "idle"}
	Rally.ingest({"kind": "state", "interval": 30, "service": {"up": true}, "marshal": {"up": true},
		"stalls": {"window_ms": 1800000, "rows": []},
		"teams": [{"name": "gone-gar", "story": "RAL-144", "claim_since_ms": now_ms - 842 * 3600000,
				"session": {"count": 0, "working": 0, "names": [], "wake": "", "activity": ""}},
			{"name": "near-newt", "story": "RAL-9", "claim_since_ms": now_ms - 50 * 3600000, "session": ses}]})
	await _frames(2)
	var q: Array = inst.stuck() if inst != null else ["?"]
	_check(q.is_empty(), "a sessionless claim is never stuck (%s)" % [q])
	_check(inst != null and inst._sweep < 0.0 and inst._stall_sweep() < 0.0, "nobody stuck: the ring is calm")
	_check(inst != null and inst._dur(50.0 * 3600.0 + 120.0) == "2D 02H", "an age past two days in days (%s)" % [inst._dur(50.0 * 3600.0 + 120.0) if inst != null else ""])

	# Josh's ruling (YGG-61): every team waiting is the ship's and goes on the
	# band; a team's own row never does.
	Rally.ingest({"kind": "state", "interval": 30, "service": {"up": true}, "marshal": {"up": true},
		"stalls": {"window_ms": 1800000, "rows": [{"row": "every_team_waiting"},
			{"team": "near-newt", "row": "out_of_work"}, {"team": "gone-gar", "row": "cant_be_woken_with_claim"}]}})
	await _frames(2)
	var k2 := _keys()
	_check(k2.has("rally:all-waiting") and not k2.keys().any(func(k): return str(k).begins_with("rally:stall:")),
		"every team waiting goes on the band; out_of_work and cant_be_woken don't (%s)" % [k2.keys()])

	Rally.stop()
	await _frames(4)
	_check(_keys().is_empty(), "stopped: every proposal withdrawn")
	_check(w in hull.stowed, "stopped: stowed")
	print("watchman_probe: %s (%d failed)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	get_tree().quit(1 if _fails else 0)


## The Register's keys this instrument holds.
func _keys() -> Dictionary:
	var dial = null
	for n in get_tree().root.find_children("Dial", "Node2D", true, false):
		if n.get_script() == preload("res://scenes/blocks/watchman.gd"):   # not the lamplighter's
			dial = n
	return dial._proposed if dial != null else {}


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _seconds(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(name: String) -> void:
	await _frames(6)
	if _headless:
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, name])
	print("  wrote %s.png" % name)
