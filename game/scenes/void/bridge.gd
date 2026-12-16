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
		_on_changed()
	else:
		Rally.event.disconnect(_on_event)
		Rally.backlog.disconnect(_on_backlog)
		Rally.changed.disconnect(_on_changed)
		Rally.crew_changed.disconnect(_on_crew)
		_drive.set_crew(-1)
		print("bridge: off")
	set_process(on)


## The gate for a rally's opening names it (YGG-34, M6): its plate shows
## the destination for the length of the sequence. A scripted rally's says
## SIM.
func _name_gate(m: Dictionary) -> void:
	if int(m["gear"]) != _drive.GATE or str(m.get("destination", "")).is_empty():
		return
	var gate = get_parent().get_node("Gate")
	gate.destination = str(m["destination"])
	gate.sim = Rally.source_name == "scripted"


## The crew's pace: n teams running a job throttle the cruise. Not on
## stale data: the pace holds.
func _on_crew(n: int) -> void:
	if _crew_stale():
		print("bridge: crew %d running, but stale; the pace holds" % n)
		return
	_drive.set_crew(n)
	print("bridge: crew %d running; throttle %.2f" % [n, _drive.throttle()])


func _on_event(kind: String, data: Dictionary) -> void:
	_adopted = true
	queue.offer(kind, data)
	print("bridge: %s; owed: %s" % [kind, queue.describe()])


func _on_backlog(data: Dictionary) -> void:
	_adopted = true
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
	if open and _voyage.on and not _voyage.moored() and not _voyage.busy():
		if _voyage.request(_drive.CRUISE, "the rally is under way"):
			queue.taken({"gear": _drive.CRUISE}, clock)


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
	if not _helm or _voyage.busy():
		return
	var m := queue.next(clock, _voyage.moored(), _voyage.holding())
	if m.is_empty():
		return
	if m.get("release", false):
		_voyage.release(m["why"])
		queue.taken(m, clock)
	elif m.get("hold", false):
		if _voyage.hold(m["why"]):
			queue.taken(m, clock)
	elif _voyage.request(int(m["gear"]), m["why"]):
		queue.taken(m, clock)
		_name_gate(m)
