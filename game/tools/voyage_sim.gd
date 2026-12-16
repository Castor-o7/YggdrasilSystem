extends Node
## Eight simulated hours of Voyage, headless, a second at a time: the
## grammar's promises checked against what it actually chose.
##   Godot --path game --headless res://tools/voyage_sim.tscn
func _ready() -> void:
	var void_scene: Node = load("res://scenes/void/void.tscn").instantiate()
	add_child(void_scene)
	var drive = void_scene.get_node("Drive")
	var voyage = void_scene.get_node("Voyage")
	void_scene.set_process(false)   # no shader feed needed
	voyage.start()
	var legs: Array = []; var passages: Array = []; var ports: Array = []; var squalls: Array = []
	var last_gear: int = drive.gear; var t := 0.0
	var leg_started := 0.0; var cur_leg := 0
	var last_pass := 0
	var log: Array = []
	for i in 8 * 3600:
		t += 1.0
		drive._process(1.0)
		voyage._process(1.0)
		if drive.gear != last_gear:
			log.append([t, drive.gear, drive.phase])
			last_gear = drive.gear
	# Fold the shifts into the grammar's terms.
	var names: Dictionary = drive.GEARS
	var prev_state := 0; var prev_passage := 0; var same_state := 0; var same_passage := 0
	var state_hold: Array = []; var hold_start := 0.0; var hold_gear := 0
	var under_way_start := 0.0; var port_gaps: Array = []; var berths: Array = []
	var berth_start := 0.0
	for e in log:
		var g: int = e[1]
		if g <= 5:
			if hold_gear != 0 and hold_gear <= 5:
				state_hold.append(e[0] - hold_start)
			if g != drive.IDLE or not drive.berthed:
				if g == prev_state: same_state += 1
				prev_state = g
			hold_gear = g; hold_start = e[0]
		elif g == drive.SQUALL:
			squalls.append(e[0])
		elif g == drive.ARRIVE:
			ports.append(e[0]); port_gaps.append((e[0] - under_way_start) / 60.0)
		elif g == drive.DEPART:
			under_way_start = e[0]
		elif g >= drive.GATE and g != drive.ARRIVE and g != drive.DEPART:
			passages.append(g)
			if g == prev_passage: same_passage += 1
			prev_passage = g
	var counts := {}
	for g in passages: counts[names[g]["name"]] = counts.get(names[g]["name"], 0) + 1
	var state_counts := {}
	for e in log:
		if e[1] <= 5: state_counts[names[e[1]]["name"]] = state_counts.get(names[e[1]]["name"], 0) + 1
	print("sim: %d shifts in 8 h; legs by state %s; passages %s" % [log.size(), state_counts, counts])
	print("sim: same state twice running: %d; same passage twice running: %d" % [same_state, same_passage])
	print("sim: port calls %d at minutes-under-way %s" % [ports.size(), port_gaps.map(func(m): return int(m))])
	print("sim: squalls %d" % squalls.size())
	var holds := state_hold.map(func(s): return int(s / 60.0))
	print("sim: leg holds (min, first 20) %s" % [holds.slice(0, 20)])
	# Switched on in port: the ship must cast off, not skip the port.
	voyage.stop()
	drive.shift(drive.ARRIVE)
	for i in 60:
		drive._process(1.0)
	voyage.start()
	print("sim: voyage on from a berth -> %s (%s)" % [drive.gear_name(), "casts off" if drive.gear == drive.DEPART else "SKIPS THE PORT"])
	var fails := _rally(drive, voyage)
	print("sim: rally mode %s" % ("OK" if fails == 0 else "%d FAILURES" % fails))
	get_tree().quit(1 if fails > 0 else 0)


func _run(drive, voyage, seconds: int) -> Array:
	var shifts: Array = []
	var last: int = drive.gear
	for i in seconds:
		drive._process(1.0)
		voyage._process(1.0)
		if drive.gear != last:
			shifts.append(drive.gear)
			last = drive.gear
	return shifts


func _check(ok: bool, what: String) -> int:
	print("sim: rally  %s  %s" % ["ok  " if ok else "FAIL", what])
	return 0 if ok else 1


## Rally mode (YGG-11): eight hours with no rally events must never choose
## a reserved movement, and requests must run through Voyage's plan.
func _rally(drive, voyage) -> int:
	var f := 0
	voyage.stop()
	drive.shift(drive.DEPART)
	_run(drive, voyage, 30)
	voyage.set_rally(true)
	voyage.start()
	var shifts := _run(drive, voyage, 8 * 3600)
	var reserved := shifts.filter(func(g): return g in [drive.GATE, drive.WARP, drive.SQUALL, drive.ARRIVE])
	f += _check(reserved.is_empty(), "8 h with no events: %d shifts, none reserved (%s)" % [shifts.size(), reserved])
	# A request waits on a running sequence, never cuts it.
	voyage.request(drive.DEBRIS, "sim")
	f += _check(not voyage.request(drive.WARP, "sim: mid-sequence"), "a request mid-sequence is refused")
	f += _check(drive.gear == drive.DEBRIS, "the debris still runs")
	_run(drive, voyage, 40)
	f += _check(not drive.is_sequence() and voyage._waiting == "", "the debris settles into a leg (%s)" % drive.gear_name())
	# The warp, as a landing would ask it.
	f += _check(voyage.request(drive.WARP, "sim: landed"), "warp requested")
	_run(drive, voyage, 12)
	f += _check(drive.gear == drive.CRUISE and voyage._waiting == "", "warp opens into a cruise leg (%s)" % drive.gear_name())
	# Operator needed: the squall, then a hold in ether that outlasts a leg.
	f += _check(voyage.request(drive.SQUALL, "sim: need set"), "squall requested")
	_run(drive, voyage, 30)
	f += _check(drive.gear == drive.ETHER and voyage.holding(), "the squall clears into an ether hold")
	_run(drive, voyage, 20 * 60)
	f += _check(drive.gear == drive.ETHER and voyage.holding(), "still holding ether 20 min on")
	voyage.release("sim: need cleared")
	f += _check(not voyage.holding() and voyage._waiting == "", "released into a leg (%s)" % drive.gear_name())
	# Released while the squall still blows: the squall plays out, no hold.
	voyage.request(drive.SQUALL, "sim: need set")
	_run(drive, voyage, 5)
	voyage.release("sim: need cleared early")
	_run(drive, voyage, 30)
	f += _check(not voyage.holding() and voyage._waiting == "", "an early release goes straight to a leg (%s)" % drive.gear_name())
	# The close: arrival, then moored for good; tilde and backtick don't cast off.
	f += _check(voyage.request(drive.ARRIVE, "sim: rally closed"), "arrival requested")
	_run(drive, voyage, 60)
	f += _check(drive.berthed and voyage.moored(), "berthed and moored")
	_run(drive, voyage, 3 * 3600)
	f += _check(drive.berthed and voyage.moored(), "still moored 3 h on")
	voyage.skip()
	f += _check(drive.berthed, "tilde leaves the mooring alone")
	voyage.stop()
	voyage.start()
	f += _check(drive.berthed and voyage.moored(), "backtick in port stays moored")
	f += _check(not voyage.request(drive.GATE, "sim"), "no gate from the berth")
	# The next rally opens: cast off, then the gate.
	f += _check(voyage.request(drive.DEPART, "sim: rally opened"), "departure requested")
	_run(drive, voyage, 25)
	f += _check(not drive.berthed and voyage._waiting == "", "cast off into a leg (%s)" % drive.gear_name())
	f += _check(voyage.request(drive.GATE, "sim: rally opened"), "gate requested")
	_run(drive, voyage, 30)
	f += _check(drive.gear == drive.CRUISE and voyage._waiting == "", "the gate opens into a cruise leg (%s)" % drive.gear_name())
	# The rest (YGG-32): every team idle, idle until a job wakes it.
	f += _check(voyage.rest("sim: all idle"), "rest taken")
	_run(drive, voyage, 60)
	f += _check(drive.gear == drive.IDLE and not drive.berthed and voyage.resting(), "resting: idle, not berthed")
	var during := _run(drive, voyage, 2 * 3600)
	f += _check(during.is_empty() and voyage.resting(), "still resting 2 h on, no shifts (%s)" % [during])
	voyage.skip()
	f += _check(voyage.resting(), "tilde leaves the rest alone")
	f += _check(voyage.wake("sim: a job"), "woken")
	_run(drive, voyage, 2)
	f += _check(drive.gear == drive.CRUISE and voyage._waiting == "" and not voyage.resting(), "awake into a cruise leg (%s)" % drive.gear_name())
	f += _check(not voyage.wake("sim"), "a wake with no rest does nothing")
	voyage.rest("sim: all idle")
	f += _check(voyage.request(drive.SQUALL, "sim: need set"), "a need from the rest: squall")
	_run(drive, voyage, 120)
	f += _check(voyage.holding() and not voyage.resting(), "the hold, not the rest")
	f += _check(not voyage.rest("sim"), "no rest while holding")
	voyage.release("sim")
	voyage.rest("sim: all idle")
	f += _check(voyage.request(drive.ARRIVE, "sim: rally closed"), "a close from the rest: arrival")
	_run(drive, voyage, 120)
	f += _check(voyage.moored() and not voyage.resting(), "moored, not resting")
	f += _check(not voyage.rest("sim"), "no rest while moored")
	voyage.request(drive.DEPART, "sim")
	_run(drive, voyage, 60)
	# The pilot's helm: off, requests are refused.
	voyage.stop()
	f += _check(not voyage.request(drive.WARP, "sim"), "a request with the helm taken is refused")
	# Rally mode off while moored: an ordinary berth that casts off by itself.
	voyage.start()
	voyage.request(drive.ARRIVE, "sim")
	_run(drive, voyage, 60)
	voyage.set_rally(false)
	_run(drive, voyage, 4 * 60)
	f += _check(not drive.berthed, "rally off in port: Voyage casts off by itself")
	return f
