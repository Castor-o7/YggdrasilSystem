extends Node
## An active team's branch carries the sap (YGG-88): with the helper's
## state (YGG-87), a team working or running its own job flows root to tip
## at least at SAP_FLOOR's light and ACTIVE_PULSE's pace, whatever its CPU;
## an idle team is still. Feeds one state line by hand, again each second, so
## nothing else moves the tree: the line in $YGG_ENERGY_LINE (a file holding
## `yggrally --once`'s output, today's live shape), else a built-in one.
## Windowed, it keeps a still and a clip's frames in screenshots/energy/.
##   godot --path game res://tools/energy_probe.tscn
## Exits 1 on any failure.

var _fails := 0
var _checks := 0
var _dir := ""
var _headless := false


class Silent extends RallySource:
	func start() -> void:
		pass
	func stop() -> void:
		pass
	func source_name() -> String:
		return "silent"


const BUILT_IN := {"kind": "state", "interval": 30, "service": {"up": true},
	"marshal": {"up": true, "sessions": 4},
	"rally": {"open": true, "name": "0xF", "projects": ["MAR"]},
	"teams": [
		{"name": "keen-ridge", "story": "MAR-1", "running": true, "state": "working",
			"session": {"count": 1, "working": 1, "names": ["keen-ridge"], "activity": "busy"},
			"effort": {"active_frac": 0.0, "last_activity_ms": 0}},
		{"name": "deft-pelican", "running": true, "state": "job",
			"session": {"count": 1, "working": 1, "names": ["deft-pelican"], "activity": "shell"},
			"effort": {"active_frac": 0.0, "last_activity_ms": 0}},
		{"name": "idle-ibis", "running": false, "state": "idle",
			"session": {"count": 1, "working": 0, "names": ["idle-ibis"], "activity": "idle"},
			"effort": {"active_frac": 0.6, "cpu": 1.5, "last_activity_ms": 0}},
		# YGG-89: blocked on its operator. Not active, so still and unlit for now.
		{"name": "asking-auk", "running": false, "state": "needs input", "state_why": "input needed",
			"session": {"count": 1, "working": 0, "names": ["asking-auk"], "activity": "waiting: input needed"},
			"effort": {"active_frac": 0.6, "cpu": 1.5, "last_activity_ms": 0}}]}


func _ready() -> void:
	OS.low_processor_usage_mode = false
	_headless = DisplayServer.get_name() == "headless"
	_dir = ProjectSettings.globalize_path("res://../screenshots/energy")
	if not _headless:
		DirAccess.make_dir_recursive_absolute(_dir)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.persist = false
	add_child(main)
	var line: Dictionary = BUILT_IN.duplicate(true)
	var path := OS.get_environment("YGG_ENERGY_LINE")
	if not path.is_empty():
		line = JSON.parse_string(FileAccess.get_file_as_string(path))
	main._rally_scenario = "calm"   # never the live helper; replaced before its first line
	main.set_rally(true)
	Rally.use_source(Silent.new())
	Rally.apps.clear()
	var feed := func():
		Rally.ingest(line.duplicate(true))
	feed.call()
	var tree: Node2D = main.tree
	var waited := 0.0
	while not tree._rally and waited < 10.0:
		await _seconds(0.25)
		waited += 0.25
	_check(tree._rally, "the tree is in rally mode")
	var names := (line.get("teams", []) as Array).map(func(t): return str(t["name"]))
	_check(tree._branches.keys().all(func(id): return id in names), "only the line's teams (%s)" % [tree._branches.keys()])
	for i in 10:   # grown in, the sap eased to its mark (HEAT_TAU 1.5 s)
		await _seconds(1.0)
		feed.call()
	var compare := "ACTIVE_PULSE" in tree   # a render of an older tree only shoots
	for t in line.get("teams", []):
		var b = tree._branches.get(str(t["name"]))
		var state := str(t.get("state", ""))
		if b == null or not compare:
			print("  %s: state %s, heat %.2f" % [t["name"], state, b.heat if b else -1.0])
		else:
			print("  %s: state %s, glow %.2f, pace %.2f/s" % [t["name"], state, b.glow, b.rate])
		if not compare or b == null or b.life < 1.0:
			continue
		if state in ["working", "job"]:
			_check(b.glow >= tree.SAP_FLOOR * 0.9 and b.rate >= tree.ACTIVE_PULSE * 0.9,
				"%s is %s: its sap flows (%.2f, %.2f/s)" % [t["name"], state, b.glow, b.rate])
			_check(b.heat >= (tree._active_heat() if tree.has_method("_active_heat") else tree.ACTIVE_HEAT) * 0.9, "%s is %s: warm as a running job was (%.2f)" % [t["name"], state, b.heat])
		elif not state.is_empty():
			_check(b.glow < 0.01 and b.rate < 0.01 and b.heat < 0.08,
				"%s is %s: still and unlit (%.2f, %.2f/s, heat %.2f)" % [t["name"], state, b.glow, b.rate, b.heat])
	if not _headless:
		for entry in tree._laid:
			var pts: PackedVector2Array = entry[4]
			print("  tip %s %d %d" % [entry[0], int(pts[-1].x), int(pts[-1].y)])
		await _shot("still")
		for i in 50:   # a clip: 10 s at 5 frames a second
			await _seconds(0.2)
			if i % 5 == 0:
				feed.call()
			await _shot("clip_%03d" % i)
	Rally.stop()
	print("energy_probe: %d checks, %d failed" % [_checks, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_fails += 1
	print("  %s %s" % ["ok  " if ok else "FAIL", what])


func _seconds(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, name])
