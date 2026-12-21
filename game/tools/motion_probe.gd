extends Node
## The caretakers' state as the rings' motion (YGG-87). Headless it checks
## the rule: no state is the rings' own pace; each mapping's states differ;
## idle is far slower than working; none is still; the warp is untouched.
## Windowed it lays out one row per mapping, a disc per state, for the
## clips Josh picks from (render with --write-movie; docs/stills/YGG-87):
##   godot --path game res://tools/motion_probe.tscn
## Exits 1 on any failure; windowed it stays up for SHOW seconds.

const BLOCK := preload("res://scenes/hull/sigil_block.tscn")
const STATES := ["working", "job", "needs input", "idle", "none"]
const SIZE := 200.0
const GAP := 34.0
const SHOW := 14.0

var _fails := 0


func _ready() -> void:
	_rule()
	if DisplayServer.get_name() == "headless":
		print("motion_probe: %s (%d failed)" % ["PASS" if _fails == 0 else "FAIL", _fails])
		get_tree().quit(1 if _fails else 0)
		return
	var only := OS.get_environment("MOTION")
	var maps: Array = [only] if not only.is_empty() else SigilBlock.MOTIONS.keys()
	var bg := ColorRect.new()
	bg.color = Palette.color("ground")
	# The sheet sits at the top left of the project's 1440×900; crop to SHEET.
	bg.size = Vector2(1440.0, 900.0)
	var cols := float(STATES.size())
	add_child(bg)
	print("motion_probe: sheet %d×%d" % [cols * (SIZE + GAP) + GAP, maps.size() * (SIZE + GAP + 18.0) + GAP + 14.0])
	var font: Font = load("res://fonts/ui.tres")
	for j in STATES.size():
		_text(font, STATES[j].to_upper(), Vector2(GAP + j * (SIZE + GAP) + SIZE * 0.5, GAP * 0.6))
	for i in maps.size():
		for j in STATES.size():
			var b: SigilBlock = BLOCK.instantiate()
			b.seed = 7 + j
			b.position = Vector2(GAP + j * (SIZE + GAP), GAP + 4.0 + i * (SIZE + GAP + 18.0))
			b.size = Vector2(SIZE, SIZE)
			b.motion_here = str(maps[i])
			b.state = STATES[j]
			add_child(b)
			b.settle()
		_text(font, str(maps[i]).to_upper(), Vector2(GAP * 0.5, GAP + 4.0 + i * (SIZE + GAP + 18.0) + SIZE + 14.0), false)
	await get_tree().create_timer(SHOW).timeout
	get_tree().quit(1 if _fails else 0)


func _text(font: Font, s: String, at: Vector2, centre := true) -> void:
	var l := Label.new()
	l.text = s
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", 9)
	l.modulate = Palette.dim(Palette.color("light"), 0.6)
	add_child(l)
	l.position = at - Vector2(l.get_minimum_size().x * 0.5 if centre else 0.0, 0.0)


## The mean rate of the arcs ring over `secs` in a state, settled.
func _mean(map: String, state: String, warp := 0.0, secs := 21.0) -> float:
	var b: SigilBlock = BLOCK.instantiate()
	add_child(b)
	b.motion_here = map
	b.state = state
	b.warp = warp
	b.settle()
	var t0: float = b._ts[2]
	var dt := 1.0 / 60.0
	for k in int(secs / dt):
		b._process(dt)
	var spin := 1.0 + (SigilBlock.WARP_SPIN - 1.0) * warp
	var m: float = (b._ts[2] - t0) / secs / spin
	b.queue_free()
	return m


func _rule() -> void:
	_check(absf(_mean("tide", "") - 1.0) < 0.01, "no state: the rings' own pace")
	for map in SigilBlock.MOTIONS.keys():
		var w := _mean(map, "working")
		var idle := _mean(map, "idle")
		_check(w >= 1.0 and idle <= w / 8.0, "%s: idle (%.3f) is far slower than working (%.3f)" % [map, idle, w])
		_check(_mean(map, "none") == 0.0 and _mean(map, "unreachable") == 0.0, "%s: none and unreachable are still" % map)
		# The warp is untouched: at full warp every state spins as today's.
		for s in STATES:
			_check(absf(_mean(map, s, 1.0) - 1.0) < 0.01, "%s: %s at full warp is the warp's own spin" % [map, s])
	# Every state the feed sends has a motion of its own in the pick.
	for st in ["working", "job", "needs input", "idle", "unreachable", "none"]:
		_check(SigilBlock.MOTIONS["tide"].has(st), "tide maps %s" % st)
	_check(SigilBlock.motion == "tide", "Josh's pick, tide, is the default")
	# needs input is told from job by rhythm: tide's job swells, it steps.
	_check(SigilBlock.MOTIONS["tide"]["needs input"][1] != SigilBlock.MOTIONS["tide"]["job"][1],
		"tide: needs input moves unlike job")
	# job is told from working by rhythm, not speed alone: its rate varies.
	for map in ["tide", "tick"]:
		var b: SigilBlock = BLOCK.instantiate()
		add_child(b)
		b.motion_here = map
		b.state = "job"
		b.settle()
		var lo := INF
		var hi := -INF
		for k in 600:
			var r: float = b._rates(1.0 / 60.0)[2]
			lo = minf(lo, r)
			hi = maxf(hi, r)
		b.queue_free()
		_check(hi - lo > 0.5, "%s: job's rate swings (%.2f..%.2f)" % [map, lo, hi])


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		print("motion_probe: FAIL %s" % what)
