extends Node
## The journey end to end, headless (YGG-15): the synthetic "voyage" rally
## played through Rally into the void's Bridge, Voyage and Drive, a second
## at a time. The rally opens at 5 s, the operator is needed from 30 s to
## 40 s, and it closes at 80 s, with landings along the way. Then the same
## start mid-rally. Prints the movements; exits 1 on any failed check.
##   godot --headless --path game res://tools/bridge_probe.tscn

var _fails := 0
var _checks := 0


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_fails += 1
	print("bridge_probe: %s  %s" % ["ok  " if ok else "FAIL", what])


## Run `seconds` a second at a time: the source, Rally, the drive, Voyage
## and the bridge, as frames would. Returns [t, gear name] at each shift.
func _run(src, void_scene: Node, seconds: int, t0: int) -> Array:
	var drive = void_scene.drive
	var shifts: Array = []
	var last: int = drive.gear
	for i in seconds:
		if src != null:
			src._process(1.0)
		Rally._process(1.0)
		drive._process(1.0)
		void_scene.voyage._process(1.0)
		void_scene.bridge._process(1.0)
		if drive.gear != last:
			shifts.append([t0 + i + 1, drive.gear_name()])
			last = drive.gear
	return shifts


func _first(shifts: Array, name: String) -> int:
	for s in shifts:
		if s[1] == name:
			return s[0]
	return -1


func _fresh() -> Node:
	var v: Node = load("res://scenes/void/void.tscn").instantiate()
	add_child(v)
	v.set_process(false)
	return v


func _ready() -> void:
	Rally.set_process(false)
	_from_the_start()
	_mid_rally()
	_old_questions()
	_helm()
	_crew_pace()
	_crew_rest()
	print("bridge_probe: %d checks, %d failed" % [_checks, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


func _from_the_start() -> void:
	var v := _fresh()
	v.bridge.set_on(true)
	var src: SyntheticRallySource = Rally.use_synthetic("voyage")
	src.set_process(false)
	_check(v.voyage.on and v.voyage.rally, "rally mode turns Voyage on, in rally mode")
	var shifts := _run(src, v, 200, 0)
	print("bridge_probe: shifts %s" % [shifts])
	var gate := _first(shifts, "gate")
	var squall := _first(shifts, "squall")
	var arrival := _first(shifts, "arrival")
	_check(gate >= 5 and gate <= 7, "the rally opens at 5 s: the gate at %d s" % gate)
	_check(squall > gate and squall <= 5 + 27, "the need at 30 s: the squall once the gate settles, at %d s" % squall)
	_check(_first(shifts, "warp") < 0, "the landings at 21 s and 70 s fold into a warp the gap holds back, then the close drops")
	_check(arrival >= 80 and arrival <= 82, "the rally closes at 80 s: arrival at %d s" % arrival)
	_check(v.drive.berthed and v.voyage.moored(), "moored after the close")
	var more := _run(src, v, 600, 200)
	_check(more.is_empty() and v.drive.berthed, "and still moored ten minutes on")
	# Rally mode off: Voyage carries on, and its berth is an ordinary one.
	v.bridge.set_on(false)
	_check(not v.voyage.rally and not Rally.event.is_connected(v.bridge._on_event), "rally mode off: Voyage plain, the bridge unhooked")
	Rally.stop()
	v.queue_free()


func _mid_rally() -> void:
	# The feed's first word is the rally under way, as the helper's would be
	# for a cockpit started mid-rally; then rally mode comes on.
	var v := _fresh()
	var src: SyntheticRallySource = Rally.use_synthetic("voyage")
	src.set_process(false)
	src.seek(20.0)
	v.bridge.set_on(true)
	var shifts := _run(src, v, 6, 20)
	print("bridge_probe: mid-rally shifts %s" % [shifts])
	_check(_first(shifts, "gate") < 0, "started mid-rally: no gate")
	_check(v.drive.gear == v.drive.CRUISE and v.voyage._waiting == "", "started mid-rally: under way in a cruise leg")
	v.bridge.set_on(false)
	Rally.stop()
	v.queue_free()


## The live inbox holds old open questions: only urgent ones are a need.
func _old_questions() -> void:
	var v := _fresh()
	var src: SyntheticRallySource = Rally.use_synthetic("voyage")
	src.set_process(false)
	src.seek(20.0)
	var line: Dictionary = src.state_at(20.0)
	line["inbox"] = {"open": 22, "urgent": 0}
	Rally.ingest(line)
	v.bridge.set_on(true)
	_check(not v.bridge.queue.need and not v.voyage.holding(), "22 open questions, none urgent: no need, no hold")
	v.bridge.set_on(false)
	Rally.stop()
	v.queue_free()
	var w := _fresh()
	src = Rally.use_synthetic("voyage")
	src.set_process(false)
	src.seek(20.0)
	line = src.state_at(20.0)
	line["inbox"] = {"open": 22, "urgent": 1}
	Rally.ingest(line)
	w.bridge.set_on(true)
	_check(w.bridge.queue.need, "one urgent among them: the operator is needed")
	var joined := _run(null, w, 5, 0)
	_check(w.voyage.holding() and w.drive.gear == w.drive.ETHER and joined.filter(func(x): return x[1] in ["squall", "cruise"]).is_empty(),
		"joined with the operator needed: straight to the ether hold, no squall, no cruise leg (%s)" % [joined])
	w.bridge.set_on(false)
	Rally.stop()
	w.queue_free()


func _events(list: Array) -> void:
	var evs := []
	for e in list:
		var d: Dictionary = {"kind": e[0], "seq": 0}
		if e.size() > 1:
			d.merge(e[1])
		evs.append(d)
	Rally.ingest({"kind": "events", "events": evs})


## The pilot's helm (YGG-20): a gear key mutes the bridge (main.gd _helm
## turns Voyage off and shifts); backtick hands it back, and the ship
## catches up in at most one movement.
func _helm() -> void:
	var v := _fresh()
	var src: SyntheticRallySource = Rally.use_synthetic("voyage")
	src.set_process(false)
	src.seek(20.0)
	v.bridge.set_on(true)
	_run(null, v, 300, 0)
	# A gear key: the pilot has the helm.
	v.voyage.stop()
	v.drive.shift(v.drive.NEBULA)
	_events([["landed", {"story": "DSM-1", "commit": "a1"}], ["landed", {"story": "DSM-2", "commit": "a2"}],
		["need_set"], ["need_cleared"], ["landed", {"story": "DSM-3", "commit": "a3"}]])
	var muted := _run(null, v, 120, 300)
	_check(muted.is_empty() and v.drive.gear == v.drive.NEBULA, "muted: the rally moves nothing while the pilot flies (%s)" % [muted])
	# Backtick: one catch-up, the warp for all three landings.
	v.voyage.start()
	var back := _run(null, v, 900, 420)
	var warps := back.filter(func(s): return s[1] == "warp")
	var reserved := back.filter(func(s): return s[1] in ["gate", "squall", "arrival"])
	_check(warps.size() == 1 and reserved.is_empty(), "backtick: one warp for the three landings, nothing else reserved (%s)" % [back])
	_check(v.bridge.queue.idle(), "and nothing left owed")
	# The operator still needed when the helm comes back: a hold, no second squall.
	_events([["need_set"]])
	_run(null, v, 40, 1320)
	_check(v.voyage.holding(), "need set: squall, then the hold")
	v.voyage.stop()
	v.drive.shift(v.drive.RING)
	_run(null, v, 60, 1360)
	v.voyage.start()
	var rehold := _run(null, v, 10, 1420)
	_check(v.voyage.holding() and v.drive.gear == v.drive.ETHER and rehold.filter(func(s): return s[1] == "squall").is_empty(),
		"backtick with the need standing: holding ether again, no second squall (%s)" % [rehold])
	_events([["need_cleared"]])
	_run(null, v, 5, 1430)
	_check(not v.voyage.holding(), "the need cleared lets that hold go")
	# The close while muted, with landings and a need: the arrival alone.
	v.voyage.stop()
	v.drive.shift(v.drive.CRUISE)
	_events([["landed", {"story": "DSM-4"}], ["need_set"], ["rally_closed"]])
	_run(null, v, 30, 1435)
	v.voyage.start()
	var home := _run(null, v, 120, 1465)
	_check(home.size() == 2 and home[0][1] == "arrival" and v.voyage.moored(), "backtick after the close: the arrival alone, moored (%s)" % [home])
	v.bridge.set_on(false)
	Rally.stop()
	v.queue_free()


## A voyage_day line at t with Marshal failing for the last two minutes and
## every team reported idle: what a stale feed could say (YGG-31).
func _stale_line(src: SyntheticRallySource, t: float, running := false) -> Dictionary:
	var line: Dictionary = src.state_at(t)
	line["marshal"] = {"up": false, "reason": "probe: marshal unread",
		"since_ms": int((Time.get_unix_time_from_system() - 120.0) * 1000.0)}
	var teams: Array = []
	for raw in line.get("teams", []):
		var d: Dictionary = raw.duplicate()
		d["running"] = running
		teams.append(d)
	line["teams"] = teams
	return line


## The crew sets the pace (D6, YGG-31): voyage_day's four teams run from
## the open to 35 s, one resumes at 75 s. Stale, the pace holds.
func _crew_pace() -> void:
	var v := _fresh()
	var src: SyntheticRallySource = Rally.use_synthetic("voyage_day")
	src.set_process(false)
	v.bridge.set_on(true)
	_check(is_equal_approx(v.drive.throttle(), 0.0), "before the open: no crew, throttle 0 (%.2f)" % v.drive.throttle())
	_run(src, v, 10, 0)
	_check(is_equal_approx(v.drive.throttle(), 1.0), "four teams running: throttle full (%.2f)" % v.drive.throttle())
	_run(src, v, 30, 10)
	_check(is_equal_approx(v.drive.throttle(), 0.0), "all idle at 35 s: throttle 0 (%.2f)" % v.drive.throttle())
	_run(src, v, 40, 40)
	_check(is_equal_approx(v.drive.throttle(), 0.25), "one team back at 75 s: a quarter (%.2f)" % v.drive.throttle())
	# Workspace CPU no longer moves it in rally mode.
	v.drive._on_workspace()
	_check(is_equal_approx(v.drive.throttle(), 0.25), "the workspace leaves it alone (%.2f)" % v.drive.throttle())
	# Marshal failing, the teams reported idle: stale, the pace holds.
	Rally.ingest(_stale_line(src, 80.0))
	_check(Rally.running_count() == 0 and is_equal_approx(v.drive.throttle(), 0.25),
		"stale (marshal failing): the crew reads 0, the pace holds (%.2f)" % v.drive.throttle())
	# Read again, with deft-pelican done at 100 s: the pace follows.
	src.seek(101.0)
	Rally.ingest(src.state_at(101.0))
	_check(not Rally.failing("marshal") and is_equal_approx(v.drive.throttle(), 0.0),
		"read again: the pace follows the crew (%.2f)" % v.drive.throttle())
	v.bridge.set_on(false)
	_check(v.drive._crew == -1, "rally mode off: the workspace has the throttle again")
	Rally.stop()
	v.queue_free()


## The crew's quiet (YGG-32), voyage_day with a 15 s window: all idle from
## 35 s rests the ship at 50 s; deft-pelican's job at 75 s wakes it; the
## close at 110 s berths it. A need while resting is a hold; stale data
## neither enters nor leaves the rest.
func _crew_rest() -> void:
	var v := _fresh()
	var src: SyntheticRallySource = Rally.use_synthetic("voyage_day")
	src.set_process(false)
	v.bridge.set_on(true)
	v.bridge.rest_after = 15.0
	var day := _run(src, v, 49, 0)
	_check(_first(day, "gate") > 0 and not v.voyage.resting(), "the gate at the open; under way until the window (%s)" % [day])
	day += _run(src, v, 11, 49)
	_check(v.voyage.resting() and v.drive.gear == v.drive.IDLE and not v.drive.berthed,
		"all idle 15 s: resting, idle, not berthed (%s)" % v.drive.gear_name())
	var rest := _run(src, v, 14, 60)
	_check(rest.is_empty() and v.voyage.resting(), "still resting to 74 s, no shifts (%s)" % [rest])
	var woke := _run(src, v, 6, 74)
	_check(not v.voyage.resting() and _first(woke, "cruise") in [75, 76, 77],
		"deft-pelican's job at 75 s: awake into cruise (%s)" % [woke])
	var home := _run(src, v, 120, 80)
	_check(_first(home, "idle") == -1 or _first(home, "arrival") < _first(home, "idle"),
		"no rest before the close at 110 s (%s)" % [home])
	_check(v.voyage.moored() and not v.voyage.resting(), "the close: moored, not resting")
	var was: bool = v.bridge.queue.quiet
	_run(src, v, 60, 200)
	_check(v.bridge.queue.quiet == was, "moored after the close: no quiet transitions (%s)" % was)
	v.bridge.set_on(false)
	Rally.stop()
	v.queue_free()
	# A need while resting: the squall and the hold, then the rest again.
	var w := _fresh()
	src = Rally.use_synthetic("voyage_day")
	src.set_process(false)
	w.bridge.set_on(true)
	w.bridge.rest_after = 15.0
	_run(src, w, 60, 0)
	_check(w.voyage.resting(), "resting at 60 s")
	_events([["need_set"]])
	var need := _run(null, w, 40, 60)
	_check(_first(need, "squall") > 0 and w.voyage.holding() and not w.voyage.resting(),
		"need while resting: the squall, then the hold (%s)" % [need])
	_events([["need_cleared"]])
	var after := _run(null, w, 5, 100)
	_check(w.voyage.resting() and after.size() == 1 and after[0][1] == "idle",
		"need cleared, still all idle: straight back to the rest (%s)" % [after])
	w.bridge.set_on(false)
	Rally.stop()
	w.queue_free()
	# Stale: Marshal failing says a team runs; the rest holds. Says all idle; no rest begins.
	var x := _fresh()
	src = Rally.use_synthetic("voyage_day")
	src.set_process(false)
	x.bridge.set_on(true)
	x.bridge.rest_after = 15.0
	_run(src, x, 60, 0)
	Rally.ingest(_stale_line(src, 60.0, true))
	var stale := _run(null, x, 20, 60)
	_check(x.voyage.resting() and stale.is_empty(), "stale, a team reads as running: the rest holds (%s)" % [stale])
	x.bridge.set_on(false)
	Rally.stop()
	x.queue_free()
	var y := _fresh()
	src = Rally.use_synthetic("voyage_day")
	src.set_process(false)
	y.bridge.set_on(true)
	y.bridge.rest_after = 15.0
	_run(src, y, 20, 0)
	Rally.ingest(_stale_line(src, 20.0, false))
	_run(null, y, 60, 20)
	_check(not y.voyage.resting() and not y.bridge.queue.quiet, "stale, every team reads as idle: no rest begins")
	y.bridge.set_on(false)
	Rally.stop()
	y.queue_free()
