class_name RallyQueue
extends RefCounted
## The rally's events, waiting their turn to move the ship (YGG-0 M5,
## docs/rally-bridge/04-journey.md). The feed can be busy; the drive must
## not be. Events are coalesced by kind as they arrive, and next() gives
## at most one movement, the most important one the limits allow now.
## The bridge asks Voyage for it and, only if Voyage takes it, calls
## taken(). Nothing here moves the ship or reads the clock: `now` is
## passed in (seconds), so a probe can run a day in a moment.
##
## Priority: the close, the open, letting go of a hold, the onset of a
## need, a hold picked up again, a landing. The limits:
##   a warp at most once per WARP_COOLDOWN, the landings between folded
##     into the next one (the hull's ledger still shows each);
##   at least GAP from the start of a gate, a squall or a warp to the
##     next warp, so the void is mostly open space (the squall has its own
##     limits: the operator's need is not kept waiting behind a warp);
##   a squall once per need, and at most once per SQUALL_EVERY;
##   the gate and the arrival once per rally: a second open or close is
##     ignored, and a landing outside a rally moves nothing;
##   while holding (the operator needed) or moored, landings wait; a
##     close made moot by mooring is dropped;
##   a reconnect backlog becomes at most one movement (backlog()).
## The open, the close and a release are not held back by the gap: they
## say what the rally is, and are rare by nature.
##
## While the pilot has the helm the queue still listens, so it knows what
## the rally is when the helm comes back; catch_up() then keeps only the
## one movement that matters most (YGG-20).
##
## The crew's quiet (YGG-32): the bridge says when every team has been idle
## past its window (set_quiet). With the rally open and nothing else to
## say, the ship rests (idle, engine off) and wakes into cruise when the
## quiet ends. Below the close, the open and the need, which rest the
## ship their own ways (berth, hold); landings wait out a rest (the
## bridge counts a landing as work, so the rest ends first). Nothing is owed for it: quiet is a standing,
## read against Voyage's resting() each time, like holding.

const WARP_COOLDOWN := 600.0
const GAP := 120.0
const SQUALL_EVERY := 900.0

## Gears, as the drive numbers them (scenes/void/drive.gd).
const CRUISE := 2
const ETHER := 3
const SQUALL := 9
const GATE := 6
const WARP := 7
const ARRIVE := 10
const DEPART := 11

var rally_open := false     ## as the events have told it
var need := false           ## the operator is needed, as the events have told it
var quiet := false          ## every team idle past the window, as the bridge says
var _quiet_why := ""

var _open := false          # a gate owed (the rally opened)
## The opened rally's name, as its event gave it: the gate's plate names it
## (YGG-34, M6).
var destination := ""
var _close := false         # an arrival owed (the rally closed)
var _onset := false         # a squall owed (a need began)
var _release := false       # a hold to let go of (the need cleared)
var _hold := false          # a hold to pick up again, without its squall
var _landed := 0            # landings since the last warp
var _latest := {}           # the newest of them: {story, commit, team}
var _last_move := -INF      # start of the last movement the gap covers
var _last_warp := -INF
var _last_squall := -INF


## One event from the feed, as Rally.event gives it.
func offer(kind: String, data: Dictionary) -> void:
	match kind:
		"rally_opened":
			if rally_open:
				return
			destination = str(data.get("rally", ""))
			rally_open = true
			_open = true
			_close = false
		"rally_closed":
			if not rally_open:
				return
			rally_open = false
			_close = true
			_open = false
			_onset = false
			_landed = 0
		"landed":
			if not rally_open:
				return
			_landed += 1
			_latest = {"story": data.get("story", ""), "commit": data.get("commit", ""),
				"team": data.get("team", "")}
		"need_set":
			if need:
				return
			need = true
			_onset = rally_open
			_release = false
		"need_cleared":
			if not need:
				return
			need = false
			_onset = false
			_hold = false
			_release = true


## What the rally already is when the bridge first reads it (a cockpit
## started mid-rally): known, but owed no gate. A need already standing in
## an open rally is owed its hold, without the squall: its onset was missed,
## as when the helm comes back (catch_up). Found live 12-16: joined with the
## operator needed, the ship flew its legs instead of holding ether.
func adopt(open: bool, needed: bool) -> void:
	rally_open = open
	need = needed
	_open = false
	_close = false
	_onset = false
	_release = false
	_hold = open and needed
	_landed = 0


## A reconnect's backlog, one line for the gap (SPEC "The rally feed"):
## the rally's state is taken as it now is, and at most one movement is
## owed for all of it, the most important: the close, the open, the onset
## of a need, a warp for the landings. The rest is the hull's.
func backlog(data: Dictionary) -> void:
	var counts: Dictionary = data.get("counts", {})
	var opened := int(counts.get("rally_opened", 0)) > 0
	var closed := int(counts.get("rally_closed", 0)) > 0
	var landed := int(counts.get("landed", 0))
	var now_need := bool(data.get("need", {}).get("now", need))
	# Where the rally ended up. Opens and closes alternate, so with both in
	# the gap it ends as it began: open, closed, open again (a new rally,
	# no movement owed), or closed, open, closed (a whole rally missed).
	var was_open := rally_open
	var open := was_open
	if opened and closed:
		open = was_open
	elif opened:
		open = true
	elif closed:
		open = false
	_open = false
	_close = false
	_onset = false
	_landed = 0
	rally_open = open
	var was_need := need
	need = now_need
	_hold = _hold and now_need and open
	_release = was_need and not now_need
	if was_open and not open:
		_close = true
	elif open and not was_open:
		_open = true
	elif now_need and not was_need:
		_onset = true
	elif landed > 0 and open:
		_landed = landed
		var latest: Dictionary = data.get("latest", {}).get("landed", {})
		_latest = {"story": latest.get("story", ""), "commit": latest.get("commit", ""), "team": ""}


## Every team idle past the window (or not), with the reason for the log.
func set_quiet(q: bool, why := "") -> void:
	quiet = q
	_quiet_why = why


## The movement owed now, or {} for none: {"gear", "why"}, or
## {"release": true, "why"} to let go of a hold, {"rest": true, "why"} to
## rest, {"wake": true, "why"} to wake. `moored`, `holding` and `resting`
## are Voyage's (moored(), holding(), resting()). Doesn't change the queue.
func next(now: float, moored: bool, holding: bool, resting := false) -> Dictionary:
	if _close:
		return {} if moored else {"gear": ARRIVE, "why": "the rally closed"}
	if _open:
		if moored:
			return {"gear": DEPART, "why": "the rally opened", "destination": destination}
		return {"gear": GATE, "why": "the rally opened", "destination": destination}
	if _release:
		if holding:
			return {"release": true, "why": "the operator's need cleared"}
	if _onset and not moored and now - _last_squall >= SQUALL_EVERY:
		return {"gear": SQUALL, "why": "the operator is needed"}
	if _hold and not moored and not holding:
		return {"gear": ETHER, "hold": true, "why": "the operator is still needed"}
	if resting and not quiet:
		return {"wake": true, "why": _quiet_why if not _quiet_why.is_empty() else "a team is at work"}
	if quiet and rally_open and not need and not moored and not holding and not resting:
		return {"rest": true, "why": _quiet_why if not _quiet_why.is_empty() else "every team idle"}
	if _landed > 0 and not moored and not holding and not resting and not need \
			and now - _last_warp >= WARP_COOLDOWN and now - _last_move >= GAP:
		var why := "landed %s @%s" % [_latest.get("story", "?"), _latest.get("commit", "?")]
		if _landed > 1:
			why += ", and %d more since the last warp" % (_landed - 1)
		return {"gear": WARP, "why": why}
	return {}


## Voyage took `m` (from next()) at `now`: what it paid off is settled.
func taken(m: Dictionary, now: float) -> void:
	if m.get("rest", false) or m.get("wake", false):
		return
	if m.get("release", false):
		_release = false
		return
	if m.get("hold", false):
		_hold = false
		return
	match int(m.get("gear", 0)):
		ARRIVE:
			_close = false
			_release = false
		DEPART:
			pass    # the gate is still owed, once we're clear of the port
		GATE:
			_open = false
			_last_move = now
		CRUISE:
			# The bridge's own cruise leg (started mid-rally): under way
			# for a moment before anything else moves.
			_last_move = now
		SQUALL:
			_onset = false
			_hold = false
			_last_squall = now
			_last_move = now
		WARP:
			_landed = 0
			_last_warp = now
			_last_move = now
	# A release with nothing held is moot once a movement has run.
	if int(m.get("gear", 0)) != 0:
		_release = false


## The pilot hands the helm back: of all that is owed, keep only the one
## movement that matters most, as next() would rank it, so the ship
## catches up in one move rather than replaying the time away. Voyage lost
## any hold when the helm was taken, so a need still standing is owed a
## hold again (without its squall, if the squall already blew). `holding`
## is Voyage's. Returns what is owed now, for the log.
func catch_up(holding: bool) -> String:
	if _close:
		_open = false; _onset = false; _hold = false; _landed = 0
		_release = false
	elif _open:
		_onset = false; _hold = false; _landed = 0
		_release = false
	else:
		_release = _release and holding
		if need and rally_open and not holding:
			_hold = not _onset
			_landed = 0
		elif _release or _onset:
			_landed = 0
	return describe()


## Nothing owed at all.
func idle() -> bool:
	return not (_open or _close or _onset or _release or _hold or _landed > 0)


## For the log and the probe: what is owed, in a few words.
func describe() -> String:
	var owed := []
	if _close: owed.append("close")
	if _open: owed.append("open")
	if _release: owed.append("release")
	if _onset: owed.append("squall")
	if _hold: owed.append("hold")
	if _landed > 0: owed.append("%d landed" % _landed)
	if quiet: owed.append("quiet")
	return "nothing owed" if owed.is_empty() else ", ".join(owed)
