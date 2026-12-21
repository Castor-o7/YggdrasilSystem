class_name SyntheticRallySource
extends RallySource
## Scripted rallies, after NERViewer's SyntheticStatSource: the bridge is
## built against these before live data exists. Every line is shaped as the
## yggrally helper sends it (SPEC.md "The rally feed"), so nothing above the
## Rally autoload can tell them apart but by source_name().
##
## The cast is the mockup's: rally 0xC on DSM, four teams at work and one
## that parks early. Every scenario plays the same ledger (a record every
## RECORD_EVERY seconds, its kind cycling through KINDS, a merge being a
## landing); what differs is what goes wrong, from FAULT_AT to FAULT_END:
##
##   calm          nothing; two landings a minute or so apart.
##   caution       vibrant-gull drops its claim and goes quiet (a stall row),
##                 and the operator is needed from 25 s to 55 s.
##   service_down  the service is unreachable; at FAULT_END it comes back with
##                 the missed records and one coalesced backlog line.
##   marshal_down  the roster can't be read: teams lose their session facts.
##   no_reader     from FAULT_AT to FAULT_END no roster reader runs here (each
##                 missing or without the command): Marshal down with
##                 no_reader, a caution, while the daemon's lamp stays lit
##                 (YGG-42).
##   voyage        no rally until 5 s, then the rally opens, the operator is
##                 needed from 30 s to 40 s, and it closes at 80 s.
##   restart       at RESTART_AT steely-ridge's session restarts as keen-ridge,
##                 which succeeds it (RAL-110) and keeps its claim.
##   helper_dies   the helper itself exits at FAULT_AT: `failed` once, then
##                 silence (no lines at all, as a dead helper says nothing),
##                 so Rally's own watchdog stalls too. At FAULT_END it is back,
##                 as a respawn with --after: a state line, the missed
##                 records and one backlog line, its need.was null (YGG-24).
##   voyage_day    Josh's demo of the voyage loop (M6, YGG-33): the rally opens
##                 at 5 s and all four teams run; at DAY_IDLE_AT every team goes
##                 idle (no jobs, no records); at DAY_RESUME_AT deft-pelican
##                 alone resumes, until DAY_DONE_AT; the rally closes at
##                 DAY_CLOSE_AT. The idle stretch is 40 s: the drive's idle
##                 window must be shorter, or the scenario run with `speed`.
##   stale_status  calm, with Marshal statuses (YGG-79): deft-pelican's set two
##                 hours ago (stale, with its claim held), steely-ridge's five
##                 minutes ago, vibrant-gull's with no daemon time.
##
## Every team sends `last_ran_ms` once it has been seen running, as the
## helper does (YGG-33).
##
## seek(t) jumps to a moment, sending that moment's state and no events.

## The scripted rally, named as Josh names one: number, destination, what for.
const NAME := "0xC Yggdrasil: the rally bridge"
const LAST_NAME := "0xB The one before"   # the voyage scenarios' berth before theirs opens
const INTERVAL := 2.0
const RECORD_EVERY := 7.0
const FAULT_AT := 15.0
const FAULT_END := 45.0
const SCENARIOS := ["calm", "caution", "service_down", "marshal_down", "voyage", "restart", "helper_dies", "voyage_day", "no_reader", "effort", "stale_status"]
## The effort scenario (YGG-66): calm's teams, each with the helper's
## `effort`: [active_frac, CPU in cores, minutes since its last activity].
## deft-pelican works hard, steely-ridge steadily, balmy-earwig busily
## with little CPU, and vibrant-gull holds its claim stuck: no tool for
## 24 minutes. A fifth team, idle-ibis, holds nothing and does nothing.
const EFFORT := {
	"deft-pelican": [1.0, 1.7, 0.0],
	"steely-ridge": [0.4, 0.35, 0.2],
	"vibrant-gull": [0.0, 0.02, 24.0],
	"balmy-earwig": [0.8, 0.15, 0.1],
	"idle-ibis": [0.0, 0.0, 40.0],
}
const NO_READER := "no roster reader: rally isn't installed; marshal-shim roster has no roster command"
const DAY_OPEN_AT := 5.0
const DAY_IDLE_AT := 35.0
const DAY_RESUME_AT := 75.0
const DAY_DONE_AT := 100.0
const DAY_CLOSE_AT := 110.0
const DAY_RESUMES := "deft-pelican"
const DIED := "the rally helper exited; restarting it in 2 s"
const RESTART_AT := 20.0
const HEAD0 := 3418
const OPENED_AGO := 2 * 3600 + 41 * 60   # T+02:41, as the mockup
## name, story, part, claim minutes ago at t=0, running a job, sessions
const TEAMS := [
	["deft-pelican", "DSM-125", 1, 38.0, false, 1],
	["steely-ridge", "DSM-52", 0, 12.0, false, 1],
	["vibrant-gull", "DSM-127", 0, 21.0, false, 1],
	["balmy-earwig", "DSM-106", 0, 50.0, true, 2],
]
## The stale_status scenario's statuses (YGG-79): text, and how long ago the
## daemon stamped it in seconds (0: no time given).
const STATUSES := {
	"deft-pelican": ["DSM-125: reading the drift log", 2.0 * 3600.0],
	"steely-ridge": ["DSM-52: tests green, pushing", 300.0],
	"vibrant-gull": ["DSM-127: from an old shim", 0.0],
}
## The rally's legs and what each story is for, as the helper gives them
## (YGG-72); balmy-earwig's story serves none, and leg 3 has nobody on it.
const LEGS := [{"leg": "1", "title": "How hard"}, {"leg": "2", "title": "Why"},
	{"leg": "3", "title": "Honest at scale"}]
const STORIES := {
	"DSM-125": ["Ledger compaction keeps every merge", "1"],
	"DSM-52": ["The scheduler names what it waits on", "2"],
	"DSM-127": ["Retries back off per tenant", "1"],
	"DSM-106": ["Index rebuilds run off the hot path", ""],
}
const PARKS_AT := 8.0                    # sleek-moth leaves the rally
const KINDS := ["submit", "verify", "claim", "merge", "submit", "verify", "send_back"]

var scenario := "calm"
## The caretakers section a probe wants (YGG-87); empty, the calm pair.
var caretakers := {}
var speed := 1.0

var _t := 0.0
var _acc := 0.0
var _epoch := 0.0           # unix seconds at t = 0
var _missed_from := -1      # first seq the service's outage hid; below 0, none


func source_name() -> String:
	return "synthetic/" + scenario


func is_synthetic() -> bool:
	return true


func start() -> void:
	assert(scenario in SCENARIOS, "unknown rally scenario %s" % scenario)
	_epoch = Time.get_unix_time_from_system() - _t
	set_process(true)
	_speak(_t)


func stop() -> void:
	set_process(false)


## Jump to a moment: its state, and no events or records on the way.
func seek(t: float) -> void:
	_t = t
	_acc = 0.0
	_missed_from = -1
	_epoch = Time.get_unix_time_from_system() - t
	_speak(t)


## A moment's state line, or, while the helper is dead, its failure.
func _speak(t: float) -> void:
	if _helper_alive(t):
		line.emit(state_at(t))
	else:
		failed.emit(DIED)


func now() -> float:
	return _t


func _process(dt: float) -> void:
	var t0 := _t
	_t += dt * speed
	if _helper_alive(t0) and not _helper_alive(_t):
		failed.emit(DIED)
	_play_between(t0, _t)
	_acc += dt * speed
	while _acc >= INTERVAL:
		_acc -= INTERVAL
		if _helper_alive(_t):
			line.emit(state_at(_t))


# --- The script --------------------------------------------------------------

func _service_up(t: float) -> bool:
	return not (scenario in ["service_down", "helper_dies"] and t >= FAULT_AT and t < FAULT_END)


func _helper_alive(t: float) -> bool:
	return not (scenario == "helper_dies" and t >= FAULT_AT and t < FAULT_END)


func _marshal_up(t: float) -> bool:
	return not (scenario in ["marshal_down", "no_reader"] and t >= FAULT_AT and t < FAULT_END)


## The daemon itself: down only in marshal_down; with no reader it's fine.
func _daemon_up(t: float) -> bool:
	return not (scenario == "marshal_down" and t >= FAULT_AT and t < FAULT_END)


func _rally_open(t: float) -> bool:
	match scenario:
		"voyage":
			return t >= 5.0 and t < 80.0
		"voyage_day":
			return t >= DAY_OPEN_AT and t < DAY_CLOSE_AT
	return true


## When this scenario's rally opens; outside the voyage scenarios, long ago.
func _opened_at() -> float:
	match scenario:
		"voyage":
			return 5.0
		"voyage_day":
			return DAY_OPEN_AT
	return -OPENED_AGO


## The voyage counter at t, as the helper counts it (YGG-65, YGG-69): fresh
## (no stories) for its first 6 s, then a story claimed every 6 s up to 6
## and one verified every 9 s after a 10 s start; the percentage as it stands.
## Outside the voyage scenarios, a rally well under way.
func _voyage_at(t: float) -> Dictionary:
	if not scenario in ["voyage", "voyage_day"]:
		return {"done": 14, "open": 3, "total": 17, "pct": 82, "since_seq": HEAD0, "complete": true}
	var since := t - _opened_at()
	var claimed := clampi(int(since / 6.0), 0, 6)
	var done := clampi(int((since - 10.0) / 9.0), 0, claimed)
	return {"done": done, "open": claimed - done, "total": claimed,
		"pct": (100 * done) / claimed if claimed > 0 else 0, "since_seq": HEAD0, "complete": true}


## Whether a team runs a job at t.
func _running(e: Array, t: float) -> bool:
	if scenario == "voyage_day":
		if not _rally_open(t):
			return false
		return t < DAY_IDLE_AT or (e[0] == DAY_RESUMES and t >= DAY_RESUME_AT and t < DAY_DONE_AT)
	return e[4] and not (e[0] == "vibrant-gull" and _gull_quiet(t))


## A team's last run at t, in ms; -1 if it hasn't been seen running.
func _last_ran_ms(e: Array, t: float) -> int:
	if _running(e, t):
		return _ms(t)
	if scenario != "voyage_day" or t < DAY_OPEN_AT:
		return -1
	if e[0] == DAY_RESUMES and t >= DAY_DONE_AT:
		return _ms(DAY_DONE_AT)
	return _ms(minf(t, DAY_IDLE_AT))


## The scripted urgent item, as the helper passes it (YGG-45).
const NEED_ITEM := {"seq": 4242, "ask": "Approve the DSM-131 migration on the staging database",
	"note": "the migration drops a column the old build still reads", "holds_up": "story DSM-131",
	"raised_by": "steely-ridge", "item": "action"}


## When this scenario's need began, for its item's age.
func _need_from() -> float:
	match scenario:
		"caution":
			return 25.0
		"voyage":
			return 30.0
	return 0.0


func _need(t: float) -> bool:
	match scenario:
		"caution":
			return t >= 25.0 and t < 55.0
		"voyage":
			return t >= 30.0 and t < 40.0
	return false


func _gull_quiet(t: float) -> bool:
	return scenario == "caution" and t >= FAULT_AT


## Scenario events other than landings, which come from the ledger's merges.
func _script_events() -> Array:
	match scenario:
		"caution":
			return [[25.0, "need_set"], [55.0, "need_cleared"]]
		"voyage":
			return [[5.0, "rally_opened"], [30.0, "need_set"], [40.0, "need_cleared"], [80.0, "rally_closed"]]
		"voyage_day":
			return [[DAY_OPEN_AT, "rally_opened"], [DAY_CLOSE_AT, "rally_closed"]]
	return []


func _ms(t: float) -> int:
	return int((_epoch + t) * 1000.0)


## The k-th record (k >= 1) falls at k * RECORD_EVERY.
func _record(k: int) -> Dictionary:
	var t := k * RECORD_EVERY
	var kind: String = KINDS[k % KINDS.size()]
	var live := _live_teams(t)
	var team: Array = live[k % live.size()] if not live.is_empty() else TEAMS[0]
	var r := {"seq": HEAD0 + k, "at_ms": _ms(t), "change": kind, "story": team[1], "team": _name_of(team[0], t)}
	if kind == "merge" or kind == "verify":
		r["commit"] = "%07x" % (0xc60f5e0 + k)
	return r


## Teams that write records at t: in the open rally, and not gone quiet.
func _live_teams(t: float) -> Array:
	if not _rally_open(t):
		return []
	var out := []
	for e in TEAMS:
		if e[0] == "vibrant-gull" and _gull_quiet(t):
			continue
		if scenario == "voyage_day" and not _running(e, t):
			continue
		out.append(e)
	return out


func _play_between(t0: float, t1: float) -> void:
	var fresh := []
	var events := []
	for k in range(int(floor(t0 / RECORD_EVERY)) + 1, int(floor(t1 / RECORD_EVERY)) + 1):
		if k < 1 or _live_teams(k * RECORD_EVERY).is_empty():
			continue
		var r := _record(k)
		if not _service_up(k * RECORD_EVERY):
			if _missed_from < 0:
				_missed_from = r["seq"]
			continue
		fresh.append(r)
		if r["change"] == "merge":
			events.append({"kind": "landed", "seq": r["seq"], "story": r["story"], "commit": r["commit"], "team": r["team"]})
	for e in _script_events():
		if e[0] > t0 and e[0] <= t1:
			events.append({"kind": e[1], "seq": HEAD0 + int(floor(e[0] / RECORD_EVERY)), "rally": NAME})
	# The service is back: the missed records, then one line for the gap.
	if scenario in ["service_down", "helper_dies"] and FAULT_END > t0 and FAULT_END <= t1 and _missed_from >= 0:
		if scenario == "helper_dies":
			line.emit(state_at(t1))   # the respawned helper's first line
		var missed := []
		var counts := {"landed": 0, "rally_opened": 0, "rally_closed": 0}
		var latest := {}
		for k in range(1, int(floor(t1 / RECORD_EVERY)) + 1):
			var r := _record(k)
			if r["seq"] < _missed_from or _service_up(k * RECORD_EVERY):
				continue
			missed.append(r)
			if r["change"] == "merge":
				counts["landed"] += 1
				latest["landed"] = {"story": r["story"], "commit": r["commit"]}
		line.emit({"t": _epoch + t1, "kind": "records", "after": _missed_from - 1, "records": missed})
		line.emit({"t": _epoch + t1, "kind": "events", "backlog": true,
			"from": _missed_from - 1, "to": HEAD0 + int(floor(t1 / RECORD_EVERY)),
			"counts": counts, "latest": latest,
			"need": {"was": null if scenario == "helper_dies" else false, "now": _need(t1)}})
		_missed_from = -1
	if not fresh.is_empty():
		line.emit({"t": _epoch + t1, "kind": "records", "after": int(fresh[0]["seq"]) - 1, "records": fresh})
	if not events.is_empty():
		line.emit({"t": _epoch + t1, "kind": "events", "events": events})


## The ledger's head at t: the newest record written, so a quiet stretch
## or a closed rally doesn't move it (YGG-36's dry run caught it climbing).
func _head(t: float) -> int:
	for k in range(int(floor(t / RECORD_EVERY)), 0, -1):
		if not _live_teams(k * RECORD_EVERY).is_empty():
			return HEAD0 + k
	return HEAD0


## The whole state at t, as one "state" line.
func state_at(t: float) -> Dictionary:
	var d := {"t": _epoch + t, "kind": "state", "interval": INTERVAL}
	if _service_up(t):
		d["service"] = {"up": true, "commit": "6640f4b", "read_at_ms": _ms(t)}
		var open := _rally_open(t)
		d["rally"] = {"open": open, "name": NAME, "projects": ["DSM"],
			"opened_at_ms": _ms(5.0) if scenario in ["voyage", "voyage_day"] else _ms(-OPENED_AGO)}
		if open:
			d["rally"]["voyage"] = _voyage_at(t)
			d["rally"]["legs"] = LEGS.duplicate(true)
		else:
			# In berth the last rally reads 100% (YGG-69): the one before
			# until this one opens, then this one once it closes.
			d["rally"].erase("name")
			d["rally"].erase("projects")
			d["rally"].erase("opened_at_ms")
			d["rally"]["last"] = {"name": NAME if _opened_at() < t else LAST_NAME, "closed_at_ms": _ms(t)}
		d["ledger"] = {"head": _head(t)}
		d["roadmaps"] = [{"prefix": "DSM", "done": 14, "total": 22, "cleared": true}]
		d["waiting"] = {"count": 2, "rows": [
			{"story": "DSM-125", "part": 1, "team": "deft-pelican", "age_ms": int((4.0 * 60 + t) * 1000), "read_commit": "c60f5ef"},
			{"story": "DSM-131", "team": "steely-ridge", "age_ms": int((6.0 * 60 + t) * 1000)},
		]}
		d["inbox"] = {"open": 1, "urgent": 1, "items": [NEED_ITEM.merged({"at_ms": _ms(_need_from())})]} \
			if _need(t) else {"open": 0, "urgent": 0}
		var rows := []
		if _gull_quiet(t):
			rows.append({"team": "vibrant-gull", "row": "missed_check_in"})
		d["stalls"] = {"window_ms": 1800000, "window_from": "default", "rows": rows}
		d["teams"] = _teams_at(t) if open else []
	else:
		d["service"] = {"up": false, "reason": "the service took too long to reply", "since_ms": _ms(FAULT_AT)}
	if _service_up(t):
		# The caretakers as their own sessions (YGG-87); a probe may set others.
		d["caretakers"] = caretakers.duplicate(true) if not caretakers.is_empty() else {
			"watchman": {"name": "mellow-weevil", "designated": "mellow-weevil", "state": "idle",
				"activity": "idle", "wake": "waiting", "status": "Watchman: reading heads"},
			"lamplighter": {"name": "sparkling-pronghorn", "state": "job", "activity": "shell",
				"wake": "waiting", "status": "Lamplighter: rolling the daemon", "story": "MAR-120"}}
	if _marshal_up(t):
		d["marshal"] = {"up": true, "sessions": 7, "read_at_ms": _ms(t)}
	elif scenario == "no_reader":
		d["marshal"] = {"up": false, "reason": NO_READER, "since_ms": _ms(FAULT_AT), "no_reader": true}
	else:
		d["marshal"] = {"up": false, "reason": "couldn't reach the daemon at ws://localhost:6155 within 10s", "since_ms": _ms(FAULT_AT)}
	var lamps := [
		{"name": "rally", "up": _service_up(t)}, {"name": "marshal", "up": _daemon_up(t)},
		{"name": "marshal-postgres", "up": true}, {"name": "ci-local", "up": true},
		{"name": "nerviewer", "up": true}, {"name": "digest", "up": true}, {"name": "viewer", "up": true},
		{"name": "pin-check", "up": true}, {"name": "backups", "up": true}, {"name": "ci-watchdog", "up": true}]
	for l in lamps:
		if not l["up"]:
			l["reason"] = "%s is inactive/dead" % l["name"]
	d["lamplighter"] = {"up": true, "read_at_ms": _ms(t), "interval": 60.0, "on_watch": "sparkling-pronghorn",
		"reporter": {"sha256": "synthetic"}, "daemons": lamps,
		"lit": lamps.filter(func(l): return l["up"]).size(),
		"tmp": {"used": 4.1e9, "total": 16e9, "used_frac": 0.2563},
		"disk": {"used": 1.05e12, "total": 2.0e12, "used_frac": 0.525}}
	return d


func _teams_at(t: float) -> Array:
	var out := []
	for i in TEAMS.size():
		var e: Array = TEAMS[i]
		var quiet: bool = e[0] == "vibrant-gull" and _gull_quiet(t)
		var name: String = _name_of(e[0], t)
		var runs := _running(e, t)
		var team := {"name": name, "running": runs, "resting": false,
			"first_record_ms": _ms(-OPENED_AGO + 60.0 * i),
			"last_record_ms": _last_record_ms(e[0], t), "stall": "missed_check_in" if quiet else ""}
		var ran := _last_ran_ms(e, t)
		if ran >= 0:
			team["last_ran_ms"] = ran
		if name != e[0]:
			team["succeeds"] = e[0]
		if not quiet:
			team["story"] = e[1]
			team["part"] = e[2]
			team["story_title"] = STORIES[e[1]][0]
			if not STORIES[e[1]][1].is_empty():
				team["leg"] = STORIES[e[1]][1]
			team["claim_since_ms"] = _ms(5.0) if scenario in ["voyage", "voyage_day"] else _ms(-60.0 * e[3])
		if scenario == "effort":
			var ef: Array = EFFORT[e[0]]
			team["effort"] = {"active_frac": ef[0], "cpu": ef[1], "last_activity_ms": _ms(t - 60.0 * ef[2]),
				"cpu_at_ms": _ms(t)}
			if ef[2] * 60.0 >= 300.0 and ef[1] < 0.2:
				team["effort"]["stuck_since_ms"] = team["effort"]["last_activity_ms"]
			team["running"] = ef[0] > 0.0
		var idle: bool = quiet or (scenario == "voyage_day" and not runs)
		if _marshal_up(t):
			team["session"] = {"count": e[5], "working": 0 if idle else e[5],
				"wake": "waiting" if idle else "channel", "activity": "idle" if idle else "working",
				"names": [name]}
			if scenario == "stale_status" and STATUSES.has(e[0]):
				var st: Array = STATUSES[e[0]]
				team["session"]["status"] = st[0]
				if st[1] > 0.0:
					team["session"]["status_at_ms"] = _ms(t - st[1])
		out.append(team)
	if scenario == "effort":
		out.append({"name": "idle-ibis", "resting": false, "first_record_ms": _ms(-OPENED_AGO),
			"last_record_ms": _ms(-40.0 * 60), "running": false,
			"effort": {"active_frac": 0.0, "cpu": 0.0, "last_activity_ms": _ms(t - 2400.0), "cpu_at_ms": _ms(t)},
			"session": {"count": 1, "working": 0, "wake": "waiting", "activity": "idle", "names": ["idle-ibis"]}})
	if t < PARKS_AT and not scenario in ["voyage", "voyage_day", "effort"]:
		out.append({"name": "sleek-moth", "story": "", "resting": true, "first_record_ms": _ms(-OPENED_AGO),
			"last_record_ms": _ms(-20.0 * 60), "session": {"count": 1, "working": 0, "wake": "waiting", "activity": "idle"}})
	return out


## A team's name at t: steely-ridge is keen-ridge once restarted.
func _name_of(team: String, t: float) -> String:
	if scenario == "restart" and team == "steely-ridge" and t >= RESTART_AT:
		return "keen-ridge"
	return team


## A team's newest record at t: the last one of the schedule that was its,
## else some minutes before the scenario began (24 for the quiet gull).
func _last_record_ms(team: String, t: float) -> int:
	for k in range(int(floor(t / RECORD_EVERY)), 0, -1):
		var live := _live_teams(k * RECORD_EVERY)
		if not live.is_empty() and live[k % live.size()][0] == team:
			return _ms(k * RECORD_EVERY)
	var minutes := 24.0 if team == "vibrant-gull" else 3.0
	return _ms(-60.0 * minutes)
