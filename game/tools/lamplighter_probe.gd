extends Node
## The lamplighter's instrument (YGG-25) on the synthetic rally and on lines
## fed by hand: what it shows and what it proposes to the Register, and
## photographed when run windowed (screenshots/lamplighter/):
##   godot --path game res://tools/lamplighter_probe.tscn
## Headless it checks and skips the shots. Exits 1 on any failure.

var _fails := 0
var _dir := ""
var _headless := false
var _src: SyntheticRallySource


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
	_headless = DisplayServer.get_name() == "headless"
	_dir = ProjectSettings.globalize_path("res://../screenshots/lamplighter")
	if not _headless:
		DirAccess.make_dir_recursive_absolute(_dir)
	var hull: Node = main.get_node("Hull")
	var b: SigilBlock = null
	for c in hull.get_children():
		if c is SigilBlock and c.title == "lamplighter":
			b = c
	_check(b != null, "the lamplighter is docked")
	if b == null:
		get_tree().quit(1)
		return
	var dial = b.get_node("Dial")
	_check(b in hull.stowed and not b.visible, "no rally: stowed")
	_check(hull.arrangement().get("lamplighter") == "right:1", "its slot is right:1, under NERViewer")

	# The reporter not running: the helper's lines say so from the first.
	# Never read is no fault: NO REPORT, ghosted, no rabbits, nothing raised.
	var script_src := SyntheticRallySource.new()   # not started: only its lines
	Rally.use_source(Silent.new())
	var none: Dictionary = script_src.state_at(0.0)
	script_src.free()
	none["lamplighter"] = {"up": false, "reason": "no lamplighter report at ~/.local/state/lamplighter/health.json"}
	Rally.ingest(none)
	Rally.interval = 0.01   # well past any grace
	await _seconds(1.0)
	_check(dial.never_read() and not dial.quiet(), "never read: not quiet")
	_check(not b.failing and _keys().is_empty(), "never read: no rabbits, nothing raised (%s)" % [_keys().keys()])
	_check(Register.fault("lamplighter") == Register.CALM and b.fault == Register.CALM,
		"never read: the Register holds nothing of the lamplighter's, its frame stays cool")
	var never: Array = dial.lines(false).map(func(l): return l[0])
	_check(never.size() == 2 and never[1] == "NEVER READ", "never read: why, and NEVER READ (%s)" % [never])
	await _shot("never_read")
	Rally.interval = 2.0

	_src = Rally.use_synthetic("calm")
	_src.seek(10.0)
	await _seconds(1.0)
	_check(not (b in hull.stowed) and b.visible, "calm: out of the stow, with the watchman")
	_check(dial.lamps().size() == 9 and dial.dark().is_empty(), "calm: 9 lamps, all lit (YGG-81: the pin check; YGG-83: backups)")
	_check(_keys().is_empty() and not b.failing, "calm: nothing proposed, no rabbits")
	var calm_lines: Array = dial.lines(true).map(func(l): return l[0])
	_check(calm_lines == ["/TMP 4.1 / 16 GB · DISK 53%", "ON WATCH SPARKLING-PRONGHORN"], "calm: the gauges and who's on watch (%s)" % [calm_lines])
	# YGG-60: hairline arcs on the ring; nothing breathes at the first report.
	_check(dial.style == "arcs", "the lamps are arcs of the ring (Josh's pick)")
	_check(dial._relit.is_empty(), "the first report only learns the lamps: nothing breathes")
	var rib: PackedVector2Array = dial._ribbon(Vector2.ZERO, 100.0, 0.0, 0.2, 2.0)
	var beyond := false
	for p in rib:
		if p.angle() > 0.2 + 0.001:
			beyond = true
	_check(rib.size() > 20 and beyond, "a lit lamp's glow has round ends, past its arc")
	await _shot("calm")

	# A dark lamp, and rally's own: only ci-local is the lamplighter's to raise.
	_feed({"ci-local": "ci-local.service is failed/failed (exit-code)", "rally": "rally.service is inactive/dead"}, 0.40, 0.5)
	await _frames(4)
	var keys := _keys()
	_check(keys.has("lamp:ci-local") and not keys.has("lamp:rally"), "a dark ci-local is proposed; rally is the watchman's (%s)" % [keys.keys()])
	_check(keys.get("lamp:ci-local", [0, "", ""])[2] == "ci-local.service is failed/failed (exit-code)", "with its reason")
	_check(Register.level() == Register.CAUTION and b.fault == Register.CAUTION, "caution, the lamplighter's frame at fault")
	var dark_lines: Array = dial.lines(true).map(func(l): return l[0])
	_check(dark_lines.size() == 3 and dark_lines[0] == "RALLY · INACTIVE/DEAD" and dark_lines[1] == "CI-LOCAL · FAILED/FAILED (EXIT-CODE)" and dark_lines[2].begins_with("ON WATCH"),
		"the dark lamps under the disc, who's on watch kept (%s)" % [dark_lines])
	await _shot("dark_lamp")

	# /tmp filling, then full; the disk filling.
	_feed({}, 0.75, 0.5)
	await _frames(4)
	_check(dial._relit.has("ci-local") and dial._relit.has("rally"), "the lamps lit again breathe (%s)" % [dial._relit.keys()])
	_check(not dial._relit.has("marshal"), "a lamp lit all along doesn't")
	_check(_keys().get("lamp:tmp", [0])[0] == Register.CAUTION, "/tmp at 75%: caution")
	_feed({}, 0.93, 0.95)
	await _frames(4)
	keys = _keys()
	_check(keys.get("lamp:tmp", [0])[0] == Register.CRITICAL and keys.has("lamp:disk"), "/tmp at 93%: critical; the disk at 95%: caution")
	_check(Register.level() == Register.CRITICAL, "the register is critical")
	await _shot("full")
	_feed({}, 0.2, 0.5)
	await _frames(4)
	_check(_keys().is_empty(), "all clear again: every proposal withdrawn")
	await _seconds(dial.BREATH + 0.3)
	_check(dial._relit.is_empty() and dial._breath_of("ci-local") == 0.0, "once: the breath is over and the lamp rests")

	# YGG-81: the Marshal pin check dark, with its first problem: the
	# lamplighter's to raise, its line under the disc.
	_feed({"pin-check": "the running daemon isn't the deployed build"}, 0.2, 0.5)
	await _frames(4)
	var pin_keys := _keys()
	_check(pin_keys.get("lamp:pin-check", [0, "", ""])[2] == "the running daemon isn't the deployed build",
		"a dark pin check is proposed, with its problem (%s)" % [pin_keys.keys()])
	var pin_lines: Array = dial.lines(true).map(func(l): return l[0])
	_check(pin_lines[0] == "PIN-CHECK · THE RUNNING DAEMON ISN'T THE DEPLOYED BUILD", "its line under the disc (%s)" % [pin_lines])
	_check(dial.dark().size() == 1 and dial.lamps().size() == 9, "one of nine dark")
	await _shot("pin_check")

	_feed({}, 0.2, 0.5)
	await _frames(4)
	_check(not _keys().has("lamp:pin-check"), "the pin check lit again: withdrawn")
	await _seconds(dial.BREATH + 0.3)

	# YGG-83: the backups dark, a stale dump or a failed restore check, raised
	# the same way: the lamplighter's, with its first problem.
	_feed({"backups": "stale: the last backup is 27 h old"}, 0.2, 0.5)
	await _frames(4)
	var backup_keys := _keys()
	_check(backup_keys.get("lamp:backups", [0, "", ""])[2] == "stale: the last backup is 27 h old",
		"dark backups are proposed, with the problem (%s)" % [backup_keys.keys()])
	var backup_lines: Array = dial.lines(true).map(func(l): return l[0])
	_check(backup_lines[0] == "BACKUPS · STALE: THE LAST BACKUP IS 27 H OLD", "its line under the disc (%s)" % [backup_lines])
	_check(dial.dark().size() == 1 and dial.lamps().size() == 9, "one of nine dark")
	await _shot("backups")
	_feed({}, 0.2, 0.5)
	await _frames(4)
	_check(not _keys().has("lamp:backups"), "the backups lit again: withdrawn")
	await _seconds(dial.BREATH + 0.3)

	# YGG-85: a proof the restore check left out on purpose: lit, said in words
	# under the disc, nothing raised.
	_feed({}, 0.2, 0.5, {"backups": "skipped on purpose: marshal, ledger's second copy"})
	await _frames(4)
	var noted_lines: Array = dial.lines(true).map(func(l): return l[0])
	_check(noted_lines[0] == "BACKUPS · SKIPPED ON PURPOSE: MARSHAL, LEDGER'S SECOND COPY", "its note under the disc (%s)" % [noted_lines])
	_check(dial.dark().is_empty() and dial.noted().size() == 1, "lit, with one note")
	_check(not _keys().has("lamp:backups"), "a note raises nothing")
	await _shot("backups-noted")
	_feed({}, 0.2, 0.5)
	await _frames(4)
	_check(dial.noted().is_empty() and not (dial.lines(true)[0][0] as String).begins_with("BACKUPS"), "the note goes with its cause")


	# The report goes stale: past two intervals it fails, with rabbits.
	Rally.ingest({"kind": "state", "interval": 2.0, "service": {"up": true},
		"lamplighter": {"up": false, "reason": "the lamplighter's report is 4 min old"}})
	Rally.interval = 0.01
	await _frames(4)
	_check(dial.quiet() and b.failing, "a report read, then silent past its grace: quiet, rabbits")
	_check(_keys().has("lamp:quiet"), "the lamplighter quiet is proposed")
	var stale: Array = dial.lines(false).map(func(l): return l[0])
	_check(stale[0] == "THE LAMPLIGHTER'S REPORT IS 4 MIN OLD" and stale[1].begins_with("AS OF "), "why, then as of (%s)" % [stale])
	_check(dial.lamps().size() == 9, "its last lamps are kept, in the ghost register")
	await _shot("stale")

	Rally.stop()
	await _frames(4)
	_check(_keys().is_empty(), "stopped: every proposal withdrawn")
	_check(b in hull.stowed, "stopped: stowed")
	print("lamplighter_probe: %s (%d failed)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	get_tree().quit(1 if _fails else 0)


## A state line with the lamps given as {name: reason} dark, the rest lit,
## and {name: note} on lit ones.
func _feed(dark: Dictionary, tmp: float, disk: float, notes := {}) -> void:
	_src.set_process(false)
	var d: Dictionary = _src.state_at(_src.now())
	var lamps: Array = []
	for l in d["lamplighter"]["daemons"]:
		var lamp := {"name": l["name"], "up": not dark.has(l["name"])}
		if dark.has(l["name"]):
			lamp["reason"] = dark[l["name"]]
		elif notes.has(l["name"]):
			lamp["note"] = notes[l["name"]]
		lamps.append(lamp)
	d["lamplighter"]["daemons"] = lamps
	d["lamplighter"]["tmp"] = {"used": tmp * 16e9, "total": 16e9, "used_frac": tmp}
	d["lamplighter"]["disk"] = {"used": disk * 2e12, "total": 2e12, "used_frac": disk}
	Rally.ingest(d)


func _keys() -> Dictionary:
	for n in get_tree().root.find_children("Dial", "Node2D", true, false):
		if n.get_script() == preload("res://scenes/blocks/lamplighter.gd"):
			return n._proposed
	return {}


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
