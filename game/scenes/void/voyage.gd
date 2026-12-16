extends Node
## Voyage: the autopilot. With it on, the ship works the gearbox itself
## in the grammar the movements were built in, so the void travels all
## day with the keys untouched. Proposed by Josh 2026-09-10 and built
## the same night.
##
## Cruise is the spine. A leg is a state (cruise, ether, nebula, ring,
## rarely an idle drift) held for 6, 9 or 12 minutes, chosen per leg,
## never the same state twice running. Leaving a leg there is a chance
## of a passage first (gate, warp, debris, the great ship), never the
## same one twice running; every passage lands in cruise. An ether leg
## has a chance of a squall somewhere in its middle third, which clears
## back into ether. After 45 to 90 minutes under way the next leg is a
## port call: arrival, 2 to 3 minutes berthed, departure, and the clock
## resets. Course corrections from the frontmost app work as ever:
## Voyage steers the gearbox, not the bow.
##
## Backtick toggles it; tilde ends the current movement and lets Voyage
## choose the next; any gear key takes the helm (Voyage ends, the gear
## runs). It does not survive a restart: boot is idle, drifting. Every
## choice is printed with its reason, so the log shows it think.
##
## Rally mode (docs/rally-bridge/04-journey.md, YGG-0 M5): the rally is the
## voyage. The bridge asks for movements with request(), and they run
## through `_waiting` like Voyage's own, so a settle moves the plan along
## as ever. The movements that mean something are reserved for the rally:
## Voyage never picks the gate or the warp as a passage, brews no squall
## of its own, makes no port call, and once berthed it stays moored until
## the rally asks it to cast off. A request never cuts a sequence.
## When every team has been idle a while the rally rests the ship (rest()):
## idle, the engine off and the void still turning, until the first job
## wakes it into cruise (wake()). The rest is not the hold (the operator
## needed: ether) nor the mooring (the rally closed: berthed), YGG-32.

const LEG_MINUTES := [6.0, 9.0, 12.0]
const PASSAGE_CHANCE := 0.6
const SQUALL_CHANCE := 0.5
const PORT_AFTER := [45.0, 90.0]   # minutes under way before a port call
const BERTH := [2.0, 3.0]          # minutes berthed
## The first leg begins this long after Voyage starts, if the ship is
## not mid-sequence (then it waits for the settle).
const FIRST_LEG := 2.0
## In rally mode the legs lean on the spine: cruise and ether, the quiet
## stretches of a rally; nebula, ring and an idle drift now and then.
const RALLY_LEG_WEIGHTS := {2: 4, 3: 3, 4: 1, 5: 1, 1: 1}

const DriveScript := preload("res://scenes/void/drive.gd")

var on := false
## Rally mode: gate, warp, squall and the port call are the rally's.
var rally := false

@onready var _drive: DriveScript = get_parent().get_node("Drive")

## What we are waiting on: "" (a leg is running), "first", "passage",
## "squall", "arrive", "berth", "depart"; in rally mode also "weather" (a
## requested squall), "hold" (holding ether until released) and "moored"
## (berthed until the rally asks us to cast off), "rest" (every team idle:
## idle, not berthed, until wake()).
var _waiting := ""
## A release that came while the requested squall was still blowing.
var _released := false
## The leg a requested passage opens into (0: Voyage chooses). The rally's
## gate and warp open into cruise, as the drive's own words say.
var _then := 0
var _leg_gear := 0
var _leg_left := 0.0
var _squall_in := -1.0        # seconds of leg left when the squall strikes, or -1
var _last_passage := 0
var _under_way := 0.0
var _port_at := 0.0
var _berth_left := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_drive.shifted.connect(_on_shifted)


func toggle() -> void:
	if on:
		stop()
	else:
		start()


func start() -> void:
	if on:
		return
	on = true
	_under_way = 0.0
	_port_at = _rng.randf_range(PORT_AFTER[0], PORT_AFTER[1]) * 60.0
	_last_passage = 0
	if rally:
		print("voyage: under way; the rally calls the port")
	else:
		print("voyage: under way; port call in %d min" % int(_port_at / 60.0))
	if _drive.is_sequence():
		_waiting = "passage"
		print("voyage: waiting for the %s to settle" % _drive.gear_name())
	elif _drive.gear == _drive.IDLE and _drive.berthed:
		if rally:
			# A rally's port is its close: stay until the rally asks.
			_waiting = "moored"
			print("voyage: moored; the rally casts us off")
			return
		# Switched on in port: cast off first, or the port would simply
		# vanish under the first leg (found in review, 2026-09-15).
		_depart()
	else:
		_waiting = "first"
		_leg_left = FIRST_LEG


## The helm is taken: the ship holds whatever it is doing.
func stop() -> void:
	if not on:
		return
	on = false
	_waiting = ""
	_then = 0
	print("voyage: helm taken")


## Tilde: end the current movement now and choose the next.
func skip() -> void:
	if not on:
		return
	_then = 0
	match _waiting:
		"", "first":
			print("voyage: skip")
			_end_leg()
		"berth":
			print("voyage: skip, casting off")
			_depart()
		"depart":
			print("voyage: skip, leaving the departure")
			_cast_off()
		"moored":
			print("voyage: skip refused, moored until the rally casts us off")
		"hold":
			print("voyage: skip, leaving the hold")
			_next_leg()
		"rest":
			print("voyage: skip refused, resting until a team runs")
		_:
			print("voyage: skip, leaving the %s" % _drive.gear_name())
			_next_leg()


func _process(dt: float) -> void:
	if not on:
		return
	_under_way += dt
	match _waiting:
		"", "first":
			_leg_left -= dt
			if _waiting == "" and _squall_in >= 0.0 and _leg_left <= _squall_in:
				_squall_in = -1.0
				_waiting = "squall"
				print("voyage: weather, a squall")
				_drive.shift(_drive.SQUALL)
			elif _leg_left <= 0.0:
				if _waiting == "first":
					_next_leg()
				else:
					_end_leg()
		"berth":
			_berth_left -= dt
			if _berth_left <= 0.0:
				_depart()


## A leg is over: a passage first, most of the time.
func _end_leg() -> void:
	if _rng.randf() < PASSAGE_CHANCE:
		var weights := {_drive.DEBRIS: 3, _drive.SHIP: 2} if rally else {
			_drive.GATE: 3, _drive.WARP: 2, _drive.DEBRIS: 3, _drive.SHIP: 2}
		var passage := _pick(weights, _last_passage)
		_last_passage = passage
		_waiting = "passage"
		print("voyage: passage, the %s" % _drive.GEARS[passage]["name"])
		_drive.shift(passage)
	else:
		_next_leg()


## The next leg: a port call when it is time, otherwise a state held for
## a while, with the weather decided now.
func _next_leg() -> void:
	if not rally and _under_way >= _port_at:
		_waiting = "arrive"
		print("voyage: port call after %d min under way" % int(_under_way / 60.0))
		_drive.shift(_drive.ARRIVE)
		return
	var weights := RALLY_LEG_WEIGHTS if rally else {
		_drive.CRUISE: 4, _drive.ETHER: 3, _drive.NEBULA: 2, _drive.RING: 2, _drive.IDLE: 1}
	_begin_leg(_pick(weights, _leg_gear), "")


## A leg in `gear`, its length chosen now, and the weather with it (never
## in rally mode: there a squall means the operator is needed).
func _begin_leg(gear: int, why: String) -> void:
	_leg_gear = gear
	var minutes: float = LEG_MINUTES[_rng.randi_range(0, LEG_MINUTES.size() - 1)]
	_leg_left = minutes * 60.0
	_squall_in = -1.0
	var note := ""
	if not rally and _leg_gear == _drive.ETHER and _rng.randf() < SQUALL_CHANCE:
		_squall_in = _leg_left * _rng.randf_range(1.0 / 3.0, 2.0 / 3.0)
		note = ", squall at %d:%02d" % [int((_leg_left - _squall_in) / 60.0), int(_leg_left - _squall_in) % 60]
	if not why.is_empty():
		note += " (%s)" % why
	_waiting = ""
	print("voyage: leg, %s for %d min%s" % [_drive.GEARS[_leg_gear]["name"], int(minutes), note])
	_drive.shift(_leg_gear)


func _depart(why := "") -> void:
	_waiting = "depart"
	print("voyage: casting off%s" % ("" if why.is_empty() else " (%s)" % why))
	_drive.shift(_drive.DEPART)


## The drive shifted: under Voyage that is our own shift or a settle.
## Settles move the plan along; our own shifts are ignored.
func _on_shifted(gear: int) -> void:
	if not on or _drive.is_sequence():
		return
	match _waiting:
		"passage":
			if _then != 0:
				var then := _then
				_then = 0
				_begin_leg(then, "after the passage")
			else:
				_next_leg()
		"squall":
			_waiting = ""
			print("voyage: weather cleared, %d min of ether left" % int(_leg_left / 60.0))
		"arrive":
			if gear == _drive.IDLE and _drive.berthed:
				if rally:
					_waiting = "moored"
					print("voyage: berthed; moored until the rally casts us off")
				else:
					_berth()
		"depart":
			_cast_off()
		"weather":
			# The requested squall has cleared into ether: hold it there.
			if _released:
				_released = false
				print("voyage: weather cleared, and the hold already released")
				_next_leg()
			else:
				_waiting = "hold"
				print("voyage: weather cleared; holding ether")


func _berth() -> void:
	_waiting = "berth"
	_berth_left = _rng.randf_range(BERTH[0], BERTH[1]) * 60.0
	print("voyage: berthed for %d:%02d" % [int(_berth_left / 60.0), int(_berth_left) % 60])


## Clear of the port: the count to the next port call starts over, then
## the next leg. A skip mid-departure must do it too, or the port call
## that is just over would be due again at once.
func _cast_off() -> void:
	_under_way = 0.0
	_port_at = _rng.randf_range(PORT_AFTER[0], PORT_AFTER[1]) * 60.0
	print("voyage: under way again; next port call in %d min" % int(_port_at / 60.0))
	_next_leg()


## A weighted pick, never `avoid`.
func _pick(weights: Dictionary, avoid: int) -> int:
	var total := 0
	for g in weights:
		if g != avoid:
			total += weights[g]
	var r := _rng.randi_range(1, total)
	for g in weights:
		if g == avoid:
			continue
		r -= weights[g]
		if r <= 0:
			return g
	return weights.keys()[0]


# --- Rally mode --------------------------------------------------------------

## Rally mode on or off. Off, a mooring becomes an ordinary berth and a
## hold becomes the next leg, so Voyage carries on as it always has.
func set_rally(want: bool) -> void:
	if want == rally:
		return
	rally = want
	print("voyage: rally mode %s" % ("on" if rally else "off"))
	if rally:
		_squall_in = -1.0
		return
	match _waiting:
		"moored":
			_berth()
		"hold", "rest":
			_next_leg()
		"weather":
			_released = true


## Whether a request now would have to wait: a sequence is running, or
## Voyage is waiting on one it started.
func busy() -> bool:
	return _drive.is_sequence() or _waiting in ["passage", "squall", "arrive", "depart", "weather"]


## Whether the ship is moored in port (a rally's close).
func moored() -> bool:
	return on and _waiting == "moored"


## Whether Voyage is holding ether for the rally, or brewing toward it.
func holding() -> bool:
	return on and _waiting in ["weather", "hold"]


## The rally asks for a movement, with its reason for the log. Runs it
## through `_waiting` as Voyage's own movements run, so its settle moves
## the plan along. Refused (false) when Voyage is off (the pilot has the
## helm), while busy (a request never cuts a sequence), or when it makes
## no sense from here: a passage or a leg while moored, a departure when
## not berthed. The caller keeps it and asks again.
##   a passage (gate, warp, debris, great ship): runs, then the next leg;
##   arrival: runs, then moored in rally mode, else an ordinary berth;
##   departure: from a berth only, then the next leg;
##   squall: the weather, then a hold in ether until release();
##   a state (1 to 5): a leg in that state, its length chosen as ever.
func request(gear: int, why: String) -> bool:
	if not on or busy() or not _drive.GEARS.has(gear):
		return false
	var in_port: bool = _drive.gear == _drive.IDLE and _drive.berthed
	if in_port and gear != _drive.DEPART:
		return false
	_released = false
	match gear:
		_drive.GATE, _drive.WARP, _drive.DEBRIS, _drive.SHIP:
			_waiting = "passage"
			_then = _drive.CRUISE if gear in [_drive.GATE, _drive.WARP] else 0
			print("voyage: passage, the %s (%s)" % [_drive.GEARS[gear]["name"], why])
			_drive.shift(gear)
		_drive.ARRIVE:
			_waiting = "arrive"
			print("voyage: port call (%s)" % why)
			_drive.shift(gear)
		_drive.DEPART:
			if not in_port:
				return false
			_depart(why)
		_drive.SQUALL:
			_waiting = "weather"
			print("voyage: weather, a squall (%s)" % why)
			_drive.shift(gear)
		_:
			_begin_leg(gear, why)
	return true


## The rally's need, picked up again without its squall (the helm handed
## back while the operator is still needed): a hold in ether, now.
func hold(why: String) -> bool:
	if not on or busy() or moored():
		return false
	_released = false
	_then = 0
	_leg_gear = _drive.ETHER
	_waiting = "hold"
	print("voyage: holding ether (%s)" % why)
	_drive.shift(_drive.ETHER)
	return true


## The rally lets go of the hold: the next leg, now, or when the squall
## has cleared if it is still blowing. Nothing to release, nothing done.
func release(why: String) -> void:
	match _waiting:
		"hold":
			print("voyage: hold released (%s)" % why)
			_next_leg()
		"weather":
			_released = true
			print("voyage: hold released while the squall blows (%s)" % why)


## Whether the ship is resting for the rally: every team idle.
func resting() -> bool:
	return on and _waiting == "rest"


## Every team is idle: ease down to idle (not berthed, the engine off) and
## stay there until wake(). Refused while busy, moored or holding: the
## close and the need say more than the quiet does.
func rest(why: String) -> bool:
	if not on or busy() or moored() or holding():
		return false
	if resting():
		return true
	_then = 0
	_leg_gear = _drive.IDLE
	_waiting = "rest"
	print("voyage: resting, idle (%s)" % why)
	_drive.shift(_drive.IDLE)
	return true


## The first job anywhere: out of the rest into cruise, the engine catching.
## Not resting, nothing done.
func wake(why: String) -> bool:
	if not resting():
		return false
	print("voyage: awake (%s)" % why)
	_begin_leg(_drive.CRUISE, why)
	return true
