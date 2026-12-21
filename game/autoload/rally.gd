extends Node
## "Rally": the rally as the cockpit sees it. It owns one RallySource (the
## yggrally helper, or a synthetic scenario), keeps the last known value of
## every section with its age, and keeps one App-shaped record per team, so
## the tree can read it in place of Workspace. Nothing else in the art layer
## touches the feed. Read-only: nothing here writes to Rally or Marshal.
##
## The tree's contract (docs/rally-bridge/02-tree.md) is the same four names
## Workspace gives: `apps`, `alive_apps()`, `source_name` and `clock`.
##
## source_name:
##   "rally"     the helper reads the service;
##   "scripted"  a synthetic scenario, with its service up;
##   "none"      nothing is reading the service: none started, the service
##               down, the source failed or gone silent. The teams wither to
##               ghosts with their stays kept, and revive on the first good
##               read, as Workspace's apps do when its helper is lost.
##
## Inert until told: no source runs, and nothing costs, until something calls
## use_synthetic() or use_source(). The rally mode toggle (M2) does that.

signal changed
signal source_changed(name: String)
## The source itself is gone (helper missing or exited). Its reason, for the
## help card, never the hull.
signal failed(reason: String)
## The source is alive but has sent nothing for STALL_INTERVALS intervals.
signal stalled(reason: String)
## New ledger records for the ticker, oldest first.
signal records_added(list: Array)
## A rally event: "rally_opened", "rally_closed", "landed", "need_set" or
## "need_cleared", with the event's own fields.
signal event(kind: String, data: Dictionary)
## One coalesced line for everything missed while the feed was down.
signal backlog(data: Dictionary)
## The count of teams running a job changed (running_count(), YGG-33): the
## drive's pace (M6, D6) and its idle, without polling.
signal crew_changed(running: int)

const STALL_INTERVALS := 6
const RECORDS_KEPT := 32
## What each section is read from. A section is up while its source is.
const FROM := {
	"service": "service", "rally": "service", "ledger": "service",
	"roadmaps": "service", "waiting": "service", "inbox": "service",
	"stalls": "service", "teams": "service",
	"marshal": "marshal", "lamplighter": "lamplighter",
}


## One team, shaped as Workspace.App so the tree reads it unchanged, with
## the rally's own facts beside. App's fields, as a team fills them:
## id, name: the team (its session's nickname). pid 0, rects empty.
## launched: unix seconds the claim began, else the team's first record.
## windows: its sessions on the roster; visible: those not idle.
## cpu: heat, 0..1: 0.8 while a job runs, else fading over the stall window
##   since its last record. active: the team with the newest record.
## hidden: declared resting. alive: in the open rally and the service read.
class Team extends "res://autoload/workspace.gd".App:
	var story := ""
	var story_title := ""     # its claimed story's title, for the hover line (YGG-72)
	var leg := ""             # the leg of the open rally its story serves (RAL-212), or ""
	var part := 0
	var claim_since := 0.0    # unix seconds; 0 without a claim
	var last_record := 0.0    # unix seconds of its newest record; 0 if none
	var running := false      # a job of its own runs (a gate, a build)
	var last_ran := 0.0       # unix seconds it was last seen running; 0 if never (YGG-33)
	var resting := false
	var stall := ""           # a `rally stalls` row, or ""
	var wake := ""            # Marshal's wake: waiting, channel, busy, none
	var activity := ""        # the session's declared activity
	## Its newest Marshal status (set_status), and when the daemon stamped it,
	## unix s; 0 when the daemon gave no time (YGG-79). Held while the roster
	## can't be read, as the other session facts are.
	var status := ""
	var status_at := 0.0
	var held := false         # alive when the feed was lost: the frozen tree keeps it (YGG-30)
	var missing := 0          # reads in a row the open rally's teams left it out (YGG-68)
	## The team this one restarts, as the ledger confirms it (RAL-110), or
	## "". The successor is a Team of its own: the tree maps it onto its
	## predecessor's branch, which withers in the same read.
	var succeeds := ""
	var session_names: PackedStringArray = []
	## Holds a claim, but the roster, read fresh, has no session by its name
	## (YGG-46): the claim's owner may have ended. False while the roster
	## can't be read: the tree doesn't guess.
	var sessionless := false
	## How hard it works (YGG-66; the helper's `effort`, Leg 1): the share
	## of the last 5 min's roster reads in which it was seen working
	## (active_frac, 0..1), its newest activity (unix s), and its
	## process-tree CPU in cores. has_effort once a line carries it;
	## cpu_stale while the CPU read is missing (the last value holds).
	var has_effort := false
	var active_frac := 0.0
	var last_activity := 0.0
	var effort_cpu := 0.0
	var cpu_stale := false
	var stuck_since := 0.0    # the helper's stuck rule (YGG-71): when it went quiet, unix s; 0 not stuck


var apps: Dictionary[String, Team] = {}
var source_name := "none"
var clock := 0.0            # seconds since Rally started
## Last good value of each section (see FROM), as the feed sent it.
var state := {}
## The newest ledger records, oldest first, at most RECORDS_KEPT.
var records: Array = []
## Seconds between the source's state lines, as it last said.
var interval := 30.0

var _source: RallySource
var _got := {}              # section -> clock when last read good
var _up := {}               # source ("service", ...) -> {up, reason, since}
var _last_line := -1.0      # clock of the last line; below 0, none yet
var _stalled := false
var _lost_at := -1.0        # clock when the teams were lost; below 0, not lost
var _crew := 0              # running_count() as crew_changed last said
## The feed is lost and the rally's last known picture holds, frozen (YGG-30,
## lucid-stag from Eva's NO SIGNAL: a display freezes on its last frame, it
## doesn't go blank). The teams still read as withered (alive false, the
## contract unchanged); those alive at the loss are `held`, and the tree
## draws them as they were, still and dimmed. A good read thaws it; stop()
## ends it.
var frozen := false


func _ready() -> void:
	# Inert until told: no tick, and no cost, out of rally mode.
	set_process(false)


func _process(dt: float) -> void:
	clock += dt
	if _source == null or _last_line < 0.0 or _stalled:
		return
	if clock - _last_line > STALL_INTERVALS * interval:
		_stalled = true
		var why := "no word from %s in %d s" % [_source.source_name(), int(clock - _last_line)]
		_set_down("service", why, 0.0, true)
		_lose_teams()
		stalled.emit(why)
		changed.emit()


# --- Choosing a source -------------------------------------------------------

## The live rally, through the yggrally helper (helper/yggrally.py).
func use_helper() -> HelperRallySource:
	var src := HelperRallySource.new()
	use_source(src)
	return src


## Play a scripted scenario: "calm", "caution", "service_down" or
## "marshal_down" (SyntheticRallySource.SCENARIOS).
func use_synthetic(scenario := "calm") -> SyntheticRallySource:
	var src := SyntheticRallySource.new()
	src.scenario = scenario
	use_source(src)
	return src


func use_source(src: RallySource) -> void:
	stop()
	# A new source hasn't been read yet, whatever the last one said: the
	# chrono says LINKING, not NO LINK, until its first line (YGG-17).
	# Dated from now, so "never read" waits out the same two intervals as
	# an outage before it fails: LINKING stays calm (YGG-19).
	_up["service"] = {"up": false, "reason": "not read yet", "since": clock, "since_unix": Time.get_unix_time_from_system()}
	_source = src
	add_child(src)
	src.line.connect(ingest)
	src.failed.connect(_on_failed)
	_last_line = clock   # a source that never speaks stalls too
	set_process(true)
	src.start()


## Stop and drop the source. The last known state is kept, dated; the teams
## go to ghosts, since nothing reads them any more.
func stop() -> void:
	if _source == null:
		return
	_source.line.disconnect(ingest)
	_source.failed.disconnect(_on_failed)
	_source.retire()
	_source = null
	set_process(false)
	_last_line = -1.0
	_stalled = false
	_set_down("service", "stopped", 0.0, true)
	_lose_teams()
	_thaw()
	_count_crew()
	changed.emit()


func source() -> RallySource:
	return _source


func _on_failed(reason: String) -> void:
	_set_down("service", reason, 0.0, true)
	_lose_teams()
	failed.emit(reason)
	changed.emit()


# --- Reading the state -------------------------------------------------------

func alive_apps() -> Array:
	var out := []
	for id in apps:
		if apps[id].alive:
			out.append(apps[id])
	return out


## Whether a section's source is up now. Unknown sections are down.
func up(section: String) -> bool:
	return bool(_up.get(FROM.get(section, section), {}).get("up", false))


## Why a section's source is down, in a few words; "" while up.
func reason(section: String) -> String:
	var s: Dictionary = _up.get(FROM.get(section, section), {})
	if s.get("up", false):
		return ""
	return str(s.get("reason", "not read yet"))


## Seconds since the section was last read good; INF if never.
func age(section: String) -> float:
	if not _got.has(section):
		return INF
	return clock - float(_got[section])


## Failure rendering (YGG-19, 01-data-feed.md "Failure"): how long a
## section's source has been down, in seconds; 0 while up.
func down_for(section: String) -> float:
	var s: Dictionary = _up.get(FROM.get(section, section), {})
	if s.get("up", false) or not s.has("since_unix"):
		return 0.0
	return maxf(0.0, Time.get_unix_time_from_system() - float(s["since_unix"]))


## Down past two of its intervals: the instrument that reads it fails
## (rabbits) and its last known values go to the ghost register. A blip of
## one missed read does neither.
func failing(section: String) -> bool:
	if _source == null or up(section):
		return false
	return down_for(section) > 2.0 * interval


## A `rally stalls` row in a few plain words, uppercase, for the tree and
## the hull (YGG-47). An unknown row reads as its own words.
const STALL_WORDS := {
	"missed_check_in": "NO CHECK-IN",
	"declared_blocked": "BLOCKED",
	"out_of_work": "NO WORK LEFT",
	"cant_be_woken_with_claim": "CAN'T BE WOKEN",
	"every_team_waiting": "ALL WAITING",
}
static func stall_words(row: String) -> String:
	return STALL_WORDS.get(row, row.replace("_", " ").to_upper())


## An age, short: 45S, 7M, 2H 05M, and past two days 28D 22H (YGG-47).
static func span(seconds: float) -> String:
	var s := int(maxf(0.0, seconds))
	if s < 60:
		return "%dS" % s
	var m := s / 60
	if m < 60:
		return "%dM" % m
	if m < 48 * 60:
		return "%dH %02dM" % [m / 60, m % 60]
	return "%dD %02dH" % [m / 1440, (m / 60) % 24]


## What the hull may say about a section that is down: the reason the feed
## read (the service refused, Marshal timed out), or, when the feed itself
## is the fault, only that it is lost: its detail is for the help card.
func hull_reason(section: String) -> String:
	var s: Dictionary = _up.get(FROM.get(section, section), {})
	if s.get("up", false):
		return ""
	if s.get("feed", false):
		return "the rally feed is lost"
	return str(s.get("reason", "not read yet"))


## The feed's own fault (the helper missing, exited, silent), in full, for
## the help card; "" when the feed is fine or no rally runs.
func feed_fault() -> String:
	var s: Dictionary = _up.get("service", {})
	if _source == null or s.get("up", false) or not s.get("feed", false):
		return ""
	return str(s.get("reason", ""))


## The crew's pace (YGG-33, M6): how many teams are running a job now.
## Counts the teams in the rally's picture (alive, or held while the feed is
## lost and the tree frozen, YGG-30) that aren't resting. While Marshal is
## down a team's `running` holds its last known value.
## A caretaker's state from the feed (YGG-87): "watchman" or "lamplighter";
## "" when the feed doesn't say (an older helper, or none read yet).
func caretaker_state(role: String) -> String:
	var c = state.get("caretakers", {})
	if not c is Dictionary or not c.get(role) is Dictionary:
		return ""
	return str(c[role].get("state", ""))


func running_count() -> int:
	var n := 0
	for team in _crew_teams():
		if team.running:
			n += 1
	return n


## The newest activity across the same teams, in unix seconds: now while any
## runs, else the latest of each one's last run and last record; 0 if none.
## For the drive's idle (M6): every team idle past a window.
func last_activity() -> float:
	var at := 0.0
	for team in _crew_teams():
		if team.running:
			return Time.get_unix_time_from_system()
		at = maxf(at, maxf(team.last_ran, team.last_record))
	return at


func _crew_teams() -> Array:
	var out := []
	for id in apps:
		var team: Team = apps[id]
		if (team.alive or team.held) and not team.resting:
			out.append(team)
	return out


func _count_crew() -> void:
	var n := running_count()
	if n != _crew:
		_crew = n
		crew_changed.emit(n)


## Marshal is down only because no roster reader runs here (YGG-42): each
## is missing or lacks the command. The daemon may be fine; the cockpit says
## so as a caution, never "Marshal unreachable".
func no_reader() -> bool:
	var s: Dictionary = _up.get("marshal", {})
	return not s.get("up", false) and bool(s.get("no_reader", false))


## Unix seconds the section was last read good, for "as of"; 0 if never.
func read_at(section: String) -> float:
	var a := age(section)
	return 0.0 if a == INF else Time.get_unix_time_from_system() - a


# --- Ingest ------------------------------------------------------------------

## One line of the feed. Public so a probe can feed lines by hand.
func ingest(d: Dictionary) -> void:
	_last_line = clock
	if _stalled:
		_stalled = false
	match str(d.get("kind", "")):
		"state":
			_ingest_state(d)
		"records":
			_ingest_records(d.get("records", []))
		"events":
			if bool(d.get("backlog", false)):
				backlog.emit(d)
			else:
				for e in d.get("events", []):
					if e is Dictionary:
						event.emit(str(e.get("kind", "")), e)


func _ingest_state(d: Dictionary) -> void:
	interval = maxf(float(d.get("interval", interval)), 0.1)
	var service: Dictionary = d.get("service", {})
	var service_up := bool(service.get("up", false))
	if service_up:
		_set_up("service")
		for section in ["service", "rally", "ledger", "roadmaps", "waiting", "inbox", "stalls", "caretakers"]:
			if d.has(section):
				state[section] = d[section]
				_got[section] = clock
	else:
		_set_down("service", str(service.get("reason", "the service is down")), float(service.get("since_ms", 0)) / 1000.0)
	for section in ["marshal", "lamplighter"]:
		if not d.has(section) or not d[section] is Dictionary:
			continue
		var s: Dictionary = d[section]
		if bool(s.get("up", true)):
			_set_up(section)
			state[section] = s
			_got[section] = clock
		else:
			_set_down(section, str(s.get("reason", "down")), float(s.get("since_ms", 0)) / 1000.0)
			_up[section]["no_reader"] = bool(s.get("no_reader", false))
	if service_up and d.get("teams") is Array:
		_ingest_teams(d["teams"])
		state["teams"] = d["teams"]
		_got["teams"] = clock
	elif not service_up:
		_lose_teams()
	_name_source(service_up)
	changed.emit()


func _ingest_teams(list: Array) -> void:
	var present := {}
	var succeeded := {}
	var newest := ""
	var newest_at := 0.0
	var window_s := float(state.get("stalls", {}).get("window_ms", 1800000)) / 1000.0
	var now := Time.get_unix_time_from_system()
	for raw in list:
		if not raw is Dictionary:
			continue
		var id := str(raw.get("name", ""))
		if id.is_empty():
			continue
		present[id] = true
		var team: Team = apps.get(id)
		if team != null:
			team.missing = 0
		if team == null:
			team = Team.new()
			team.id = id
			team.name = id
			team.seen = clock
			apps[id] = team
		elif not team.alive:
			team.alive = true
			# Only the feed's loss keeps a stay; any other return starts anew.
			if not (_lost_at >= 0.0 and team.gone == _lost_at):
				team.seen = clock
		team.story = str(raw.get("story", ""))
		team.story_title = str(raw.get("story_title", ""))
		team.leg = str(raw.get("leg", ""))
		team.part = int(raw.get("part", 0))
		team.claim_since = float(raw.get("claim_since_ms", 0)) / 1000.0
		team.last_record = float(raw.get("last_record_ms", 0)) / 1000.0
		# Left out while the roster can't be read: the last known value holds.
		if raw.has("running"):
			team.running = bool(raw["running"])
		team.last_ran = maxf(team.last_ran, float(raw.get("last_ran_ms", 0)) / 1000.0)
		if team.running:
			team.last_ran = maxf(team.last_ran, now)
		team.resting = bool(raw.get("resting", false))
		team.stall = str(raw.get("stall", ""))
		team.succeeds = str(raw.get("succeeds", ""))
		if not team.succeeds.is_empty():
			succeeded[team.succeeds] = true
		team.launched = team.claim_since if team.claim_since > 0.0 else float(raw.get("first_record_ms", 0)) / 1000.0
		team.hidden = team.resting
		# Without a roster read (Marshal down) the session facts hold.
		# Without a roster read the effort holds, as the session facts do.
		var effort = raw.get("effort")
		if effort is Dictionary:
			team.has_effort = true
			team.active_frac = clampf(float(effort.get("active_frac", 0.0)), 0.0, 1.0)
			team.last_activity = float(effort.get("last_activity_ms", 0)) / 1000.0
			team.cpu_stale = not effort.has("cpu")
			team.stuck_since = float(effort.get("stuck_since_ms", 0)) / 1000.0
			if effort.has("cpu"):
				team.effort_cpu = maxf(0.0, float(effort["cpu"]))
		var session = raw.get("session")
		team.sessionless = session is Dictionary and int(session.get("count", 0)) == 0 \
				and not team.story.is_empty() and up("marshal")
		if session is Dictionary:
			team.windows = int(session.get("count", 0))
			team.visible = int(session.get("working", 0))
			team.wake = str(session.get("wake", ""))
			team.activity = str(session.get("activity", ""))
			team.status = str(session.get("status", ""))
			team.status_at = float(session.get("status_at_ms", 0)) / 1000.0
			team.session_names = PackedStringArray(session.get("names", []))
		if team.running:
			team.cpu = 0.8
		elif team.last_record > 0.0:
			team.cpu = 0.5 * clampf(1.0 - (now - team.last_record) / window_s, 0.0, 1.0)
		else:
			team.cpu = 0.0
		if team.last_record > newest_at:
			newest_at = team.last_record
			newest = id
	for id in apps:
		var team: Team = apps[id]
		team.active = id == newest
		if team.alive and not present.has(id):
			# One read without it is a blip (YGG-68): an open rally's team
			# withers only once GRACE_READS reads in a row have left it out.
			team.missing += 1
			# A team another succeeds is gone at once: no blip, a restart.
			if team.missing < GRACE_READS and _rally_open() and not succeeded.has(id):
				continue
			team.alive = false
			team.gone = clock
			team.active = false
			team.cpu = 0.0
	_lost_at = -1.0
	_thaw()
	_count_crew()


func _ingest_records(list: Array) -> void:
	var fresh := []
	for r in list:
		if r is Dictionary:
			fresh.append(r)
	if fresh.is_empty():
		return
	records.append_array(fresh)
	if records.size() > RECORDS_KEPT:
		records = records.slice(records.size() - RECORDS_KEPT)
	var head := int(fresh[-1].get("seq", 0))
	var ledger: Dictionary = state.get("ledger", {})
	if head > int(ledger.get("head", 0)):
		ledger = ledger.duplicate()
		ledger["head"] = head
		state["ledger"] = ledger
		_got["ledger"] = clock
	records_added.emit(fresh)
	changed.emit()


## Reads in a row a team must be missing from an open rally before it
## withers (YGG-68): one roster or helper blip never flickers the tree.
const GRACE_READS := 2


func _rally_open() -> bool:
	var r = state.get("rally", {})
	return not (r is Dictionary and r.has("open") and not bool(r["open"]))


## Nothing reads the teams: every live one withers, at one time for the
## whole outage, so the first good read back knows which to revive in place.
func _lose_teams() -> void:
	for id in apps:
		var team: Team = apps[id]
		if team.alive:
			if _lost_at < 0.0:
				_lost_at = clock
			team.held = true
			frozen = true
			team.alive = false
			team.gone = _lost_at
			team.active = false
			team.cpu = 0.0
	_name_source(false)


## The frozen picture ends: a good read, or the rally mode stopped.
func _thaw() -> void:
	frozen = false
	for id in apps:
		apps[id].held = false


func _name_source(service_up: bool) -> void:
	var named := "none"
	if service_up and _source != null:
		named = "scripted" if _source.is_synthetic() else "rally"
	if named != source_name:
		source_name = named
		source_changed.emit(source_name)


func _set_up(src: String) -> void:
	_up[src] = {"up": true}


## `since_unix`: when the line says the outage began (its since_ms), else 0
## for now (kept across repeats). `feed`: the fault is the feed itself (the
## helper failed, went silent or was stopped), not something it read; its
## reason belongs on the help card, never the hull (01-data-feed.md).
func _set_down(src: String, why: String, since_unix := 0.0, feed := false) -> void:
	var was: Dictionary = _up.get(src, {})
	var fresh: bool = was.get("up", true) or not was.has("since")
	var since := clock if fresh else float(was["since"])
	var at := Time.get_unix_time_from_system() if fresh else float(was.get("since_unix", Time.get_unix_time_from_system()))
	if since_unix > 0.0:
		at = since_unix
	_up[src] = {"up": false, "reason": why, "since": since, "since_unix": at, "feed": feed}
