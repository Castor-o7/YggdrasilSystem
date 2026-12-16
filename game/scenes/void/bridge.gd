extends Node
## The rally bridge's journey (YGG-0 M5, docs/rally-bridge/04-journey.md):
## in rally mode the rally is the voyage. Rally's events go into a
## RallyQueue, and the bridge asks Voyage for the movement the queue owes,
## one at a time, when Voyage is free to take it:
##   the rally opens      the gate (from a berth, cast off first), into cruise;
##   started mid-rally    a cruise leg, no gate: the ship was already under way;
##   a story lands        a warp, into cruise (coalesced, with a cooldown);
##   operator needed      one squall, then ether held until the need clears;
##   need cleared         the hold let go, the next leg Voyage's own;
##   the rally closes     arrival, then moored until the next rally opens.
## Between them Voyage flies its legs, with gate, warp, squall and the
## port call kept for the rally (Voyage.set_rally). The bridge never
## touches the drive, never cuts a sequence (Voyage refuses), and while the
## pilot has the helm (a gear key turns Voyage off) it only listens: the
## queue keeps what the rally is. When backtick hands the helm back, the
## ship catches up in at most one movement (RallyQueue.catch_up), YGG-20.
## The crew sets the pace (D6, YGG-31): the drive's throttle is how many
## teams are running a job (Rally.running_count), not workspace CPU; the
## only thing the bridge gives the drive directly, and it never shifts it.
## While Marshal or the service is failing the crew is stale (Rally keeps
## the last known `running`), and the pace holds where it was: stillness,
## not a guess. The first good read sets it again.
## The crew's quiet (YGG-32): no team running and no activity for
## rest_after seconds, with the rally open, rests the ship (idle, engine
## off) until the first job, or a landing, wakes it (RallyQueue.set_quiet). Stale, the
## ship neither enters nor leaves the rest.
## Rally mode turns Voyage on with it. Every movement is logged with the
## rally's reason.
##
## Off, it is inert: not connected to Rally, not processing.

const DriveScript := preload("res://scenes/void/drive.gd")

var on := false
## Seconds on the bridge's own clock; advanced by _process, so a sim can
## run it a second at a time as voyage_sim runs Voyage.
var clock := 0.0

var queue := RallyQueue.new()
## Whether the rally's standing has been taken from a state line yet. An
## event before it counts as the standing (the rally opening, say).
var _adopted := false
## Whether Voyage had the helm at the last look: off is the pilot's.
var _helm := true
## Whether the crew was stale at the last look (_crew_stale).
var _stale := false
## Seconds every team must be idle before the ship rests. A scripted day
## can be shortened with `--rest-after=N` after `--`.
var rest_after := 300.0
## The bridge clock when the crew went quiet; below 0, a team is running.
var _idle_since := -1.0
## Rally.last_activity() at the last read: a newer one is someone at work.
var _activity := 0.0

@onready var _voyage: Node = get_parent().get_node("Voyage")
@onready var _drive: DriveScript = get_parent().get_node("Drive")


func _ready() -> void:
	set_process(false)


## Rally mode on or off (main.gd set_rally).
func set_on(want: bool) -> void:
	if want == on:
		return
	on = want
	_voyage.set_rally(on)
	if on:
		queue = RallyQueue.new()
		_adopted = false
		Rally.event.connect(_on_event)
		Rally.backlog.connect(_on_backlog)
		Rally.changed.connect(_on_changed)
		Rally.crew_changed.connect(_on_crew)
		print("bridge: on; the rally is the voyage")
		_on_crew(Rally.running_count())
		if not _voyage.on:
			_voyage.start()
		_helm = true
		_stale = false
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--rest-after="):
				rest_after = maxf(1.0, float(arg.trim_prefix("--rest-after=")))
		_idle_since = -1.0
		_read_idle(true)
		_on_changed()
	else:
		Rally.event.disconnect(_on_event)
		Rally.backlog.disconnect(_on_backlog)
		Rally.changed.disconnect(_on_changed)
		Rally.crew_changed.disconnect(_on_crew)
		_drive.set_crew(-1)
		print("bridge: off")
	set_process(on)


## The movement for a rally's opening names it (YGG-34, YGG-35): the gate
## when under way, the departure when berthed. Its plate shows the
## destination; a scripted rally's says SIM.
func _name_gate(m: Dictionary) -> void:
	var gear := int(m["gear"])
	if not (gear == _drive.GATE or gear == _drive.DEPART) or str(m.get("destination", "")).is_empty():
		return
	get_parent().get_node("Plate").show_for(str(m["destination"]), gear, Rally.source_name == "scripted")


## The crew's pace: n teams running a job throttle the cruise. Not on
## stale data: the pace holds.
func _on_crew(n: int) -> void:
	if _crew_stale():
		print("bridge: crew %d running, but stale; the pace holds" % n)
		return
	_drive.set_crew(n)
	print("bridge: crew %d running; throttle %.2f" % [n, _drive.throttle()])
	_read_idle(false)


## When the crew went quiet, on the bridge's clock. The first read (and the
## first after stale data) dates it from Rally.last_activity(), so a cockpit
## started into a quiet rally doesn't wait the whole window again; after
## that a team going idle starts it now, and any newer activity (a record)
## starts it over. Never on stale data.
func _read_idle(first: bool) -> void:
	if _crew_stale():
		return
	var n := Rally.running_count()
	var la := Rally.last_activity()
	if n > 0:
		_idle_since = -1.0
	elif first or _idle_since < 0.0:
		var ago := 0.0
		if first and la > 0.0:
			ago = maxf(0.0, Time.get_unix_time_from_system() - la)
		_idle_since = clock - ago
	elif la > _activity:
		_idle_since = clock
	_activity = la


func _on_event(kind: String, data: Dictionary) -> void:
	_adopted = true
	# A landing is work: the quiet starts over (and a rest ends).
	if kind == "landed" and _idle_since >= 0.0 and not _crew_stale():
		_idle_since = clock
	queue.offer(kind, data)
	print("bridge: %s; owed: %s" % [kind, queue.describe()])


func _on_backlog(data: Dictionary) -> void:
	_adopted = true
	if int(data.get("counts", {}).get("landed", 0)) > 0 and _idle_since >= 0.0 and not _crew_stale():
		_idle_since = clock
	queue.backlog(data)
	print("bridge: backlog %s..%s; owed: %s" % [data.get("from", "?"), data.get("to", "?"), queue.describe()])


## The first good state says where the rally already stands: a cockpit
## started mid-rally is under way, not at the gate.
func _on_changed() -> void:
	var stale := _crew_stale()
	if stale != _stale:
		_stale = stale
		if stale:
			print("bridge: the crew is stale (%s); the pace holds" % ("marshal" if Rally.failing("marshal") else "service"))
		else:
			print("bridge: the crew is read again")
			_on_crew(Rally.running_count())
			_read_idle(true)
	elif not stale:
		_read_idle(false)
	if _adopted or not Rally.up("rally") or not Rally.state.has("rally"):
		return
	_adopted = true
	var open := bool(Rally.state["rally"].get("open", false))
	# Operator needed is an URGENT item in the inbox, as the watchman sigil
	# reads it; open items are old questions and can sit there for weeks.
	var need := int(Rally.state.get("inbox", {}).get("urgent", 0)) > 0
	queue.adopt(open, need)
	print("bridge: linked; the rally is %s%s" % ["open" if open else "not open",
		", the operator needed" if need else ""])
	# Joined with the operator needed: the queue owes the hold, not a leg.
	if open and not need and _voyage.on and not _voyage.moored() and not _voyage.busy():
		if _voyage.request(_drive.CRUISE, "the rally is under way"):
			queue.taken({"gear": _drive.CRUISE}, clock)


## Tell the queue when the crew's quiet begins and ends. Not on stale data,
## and not while the rally is closed or the ship moored: there the quiet
## means nothing, and the log stays clean (soaring-oasis's dry run).
func _quiet() -> void:
	if _crew_stale() or not queue.rally_open or _voyage.moored():
		return
	var q := _idle_since >= 0.0 and clock - _idle_since >= rest_after
	if q == queue.quiet:
		return
	var why := ""
	if q:
		why = "every team idle %d:%02d" % [int(clock - _idle_since) / 60, int(clock - _idle_since) % 60]
	else:
		var names := []
		for id in Rally.apps:
			var team = Rally.apps[id]
			if team.running and (team.alive or team.held) and not team.resting:
				names.append(id)
		why = "%s at work" % ", ".join(names) if not names.is_empty() else "a team is at work"
	queue.set_quiet(q, why)
	print("bridge: %s (%s)" % ["quiet" if q else "the quiet ends", why])


## Rally keeps a team's last known `running` while Marshal isn't read, and
## counts held teams through a feed loss: the crew is a guess then.
func _crew_stale() -> bool:
	return Rally.failing("marshal") or Rally.failing("service")


func _process(dt: float) -> void:
	clock += dt
	if _voyage.on != _helm:
		_helm = _voyage.on
		if _helm:
			print("bridge: the helm handed back; catching up: %s" % queue.catch_up(_voyage.holding()))
		else:
			print("bridge: the pilot has the helm; listening")
	_quiet()
	if not _helm or _voyage.busy():
		return
	var m := queue.next(clock, _voyage.moored(), _voyage.holding(), _voyage.resting())
	if m.is_empty():
		return
	if m.get("rest", false):
		_voyage.rest(m["why"])
	elif m.get("wake", false):
		_voyage.wake(m["why"])
	elif m.get("release", false):
		_voyage.release(m["why"])
		queue.taken(m, clock)
		# Let go into a quiet crew: straight to the rest, not a leg first.
		var r := queue.next(clock, _voyage.moored(), _voyage.holding(), _voyage.resting())
		if r.get("rest", false):
			_voyage.rest(r["why"])
	elif m.get("hold", false):
		if _voyage.hold(m["why"]):
			queue.taken(m, clock)
	elif _voyage.request(int(m["gear"]), m["why"]):
		queue.taken(m, clock)
		_name_gate(m)
