extends Node
## YGG-67: Leg 2's waypoints and threads (scenes/void/constellation.gd), as
## 2-3 variants for Josh, against a synthetic leg list and crew. Run it in a
## virtual KWin, never on Josh's display; stills go to docs/stills/YGG-67/:
##   godot --path game res://tools/constellation_sketch.tscn
## Headless it checks the layout and writes nothing. Josh's prefs are
## neither read nor written; the real rally helper never starts.

const CONSTELLATION := preload("res://scenes/void/constellation.gd")
const VARIANTS := ["arc", "meridian", "orbit"]

## A five-leg voyage: one passed, one in hand, three ahead (one unserved).
const LEGS := [
	{"id": "lamps", "title": "Leg 0 · the hull's lamps", "state": "done"},
	{"id": "sap", "title": "Leg 1 · how hard: the sap", "state": "now"},
	{"id": "why", "title": "Leg 2 · why: the constellation", "state": "ahead"},
	{"id": "scale", "title": "Leg 3 · honest at scale", "state": "ahead"},
	{"id": "landfall", "title": "Leg 4 · landfall", "state": "ahead"},
]
## Seven teams: three on the leg in hand, two already on the next, one on
## Leg 3, one whose story has no leg yet. Nobody serves landfall.
const CREW := [
	["deft-pelican", "YGG-70", "sap", true],
	["steely-ridge", "YGG-71", "sap", true],
	["vibrant-gull", "YGG-72", "sap", false],
	["keen-otter", "YGG-73", "why", true],
	["amber-wren", "YGG-74", "why", false],
	["quiet-heron", "YGG-75", "scale", true],
	["bold-lynx", "YGG-76", "", true],
]


class Silent extends RallySource:
	func start() -> void:
		pass
	func stop() -> void:
		pass
	func source_name() -> String:
		return "sketch"


var _fails := 0


func _ready() -> void:
	OS.low_processor_usage_mode = false
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.persist = false
	add_child(main)
	await _frames(10)
	# Rally mode on a synthetic source (never the helper), then this crew.
	main._rally_scenario = "calm"
	main.set_rally(true)
	await _frames(4)
	Rally.use_source(Silent.new())
	var line: Dictionary = SyntheticRallySource.new().state_at(20.0)
	line["teams"] = _teams()
	line["stalls"] = {"window_ms": 1800000, "rows": []}
	Rally.ingest(line)
	await _seconds(4.0)
	var tree: Node2D = main.tree
	var c: Node2D = CONSTELLATION.new()
	c.tree = tree
	c.legs = LEGS
	for e in CREW:
		if e[2] != "":
			c.team_leg[e[0]] = e[2]
	tree.add_child(c)
	var headless := DisplayServer.get_name() == "headless"
	var dir := ProjectSettings.globalize_path("res://../docs/stills/YGG-67")
	if not headless:
		DirAccess.make_dir_recursive_absolute(dir)
	_check(tree._laid.size() == CREW.size(), "the crew is on the tree (%d branches)" % tree._laid.size())
	for v in VARIANTS:
		c.variant = v
		c.hover_leg = ""
		await _frames(8)
		_check(_placed(c, tree), "%s: every leg placed above the crown, on screen" % v)
		await _shot(dir, v, headless)
		c.hover_leg = "why"
		await _frames(4)
		await _shot(dir, v + "-hover", headless)
	print("constellation_sketch: %s (%d failed)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	get_tree().quit(1 if _fails else 0)


func _teams() -> Array:
	var now_ms := int(Time.get_unix_time_from_system() * 1000.0)
	var out := []
	for i in CREW.size():
		var e: Array = CREW[i]
		var works: bool = e[3]
		out.append({"name": e[0], "story": e[1], "part": 0, "running": works, "resting": false,
			"claim_since_ms": now_ms - (20 + 7 * i) * 60000, "first_record_ms": now_ms - 3600000,
			"last_record_ms": now_ms - (1 if works else 14) * 60000, "stall": "",
			"session": {"count": 1, "working": 1 if works else 0, "names": [e[0]],
				"wake": "channel" if works else "waiting", "activity": "working" if works else "idle"}})
	return out


## Every leg's star sits above the highest bud and inside the frame.
func _placed(c: Node2D, tree: Node2D) -> bool:
	var top := INF
	for entry in tree._laid:
		top = minf(top, entry[4][-1].y)
	var span := 0.0
	var stars: Dictionary = c._place(top, tree._os.x, 400.0)
	var view := get_viewport().get_visible_rect()
	for leg in LEGS:
		var at: Vector2 = stars[leg["id"]]["at"]
		if at.y >= top or not view.has_point(at):
			print("  %s at %s (crown top %.0f)" % [leg["id"], at, top])
			return false
	return true


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _seconds(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(dir: String, name: String, headless: bool) -> void:
	if headless:
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, name])
	print("  wrote %s.png" % name)
