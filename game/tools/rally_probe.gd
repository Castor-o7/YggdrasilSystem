extends Node
## The Rally autoload's contract, checked against every synthetic scenario:
## the tree's four names, source_name's rules through an outage, last-known
## state with ages, the events, the backlog, the stall watchdog and failure.
## Prints each failed check and exits 1 if any did.
##   godot --headless --path game res://tools/rally_probe.tscn

var _fails := 0
var _checks := 0
var _events: Array = []
var _backlogs: Array = []
var _records: Array = []
var _stalls: Array = []
var _failures: Array = []
var _crews: Array = []


func _ready() -> void:
	Rally.event.connect(func(kind: String, data: Dictionary) -> void: _events.append([kind, data]))
	Rally.backlog.connect(func(data: Dictionary) -> void: _backlogs.append(data))
	Rally.records_added.connect(func(list: Array) -> void: _records.append_array(list))
	Rally.stalled.connect(func(why: String) -> void: _stalls.append(why))
	Rally.failed.connect(func(why: String) -> void: _failures.append(why))
	Rally.crew_changed.connect(func(n: int) -> void: _crews.append(n))

	_check(Rally.source_name == "none" and Rally.apps.is_empty() and Rally.source() == null,
		"inert until told: no source, no teams, source_name none")

	_calm()
	_caution()
	_service_down()
	_marshal_down()
	_voyage()
	_restart()
	_helper_dies()
	_crew()
	_voyage_day()
	await _watchdog()
	_failure()

	print("rally_probe: %d checks, %d failed" % [_checks, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_fails += 1
		print("FAIL: ", what)


## A fresh scenario at t = 0, its clock driven by hand, not by frames.
func _play(scenario: String) -> SyntheticRallySource:
	Rally.stop()
	Rally.apps.clear()
	Rally.state.clear()
	Rally.records.clear()
	_events.clear(); _backlogs.clear(); _records.clear()
	var src := Rally.use_synthetic(scenario)
	src.set_process(false)
	return src


func _run_to(src: SyntheticRallySource, t: float) -> void:
	while src.now() < t:
		src._process(0.25)


func _alive_names() -> Array:
	var out := []
	for a in Rally.alive_apps():
		out.append(a.name)
	out.sort()
	return out


func _kinds() -> Array:
	return _events.map(func(e: Array) -> String: return e[0])


func _calm() -> void:
	var src := _play("calm")
	_check(Rally.source_name == "scripted", "calm: scripted once the first state line arrives")
	_check(_alive_names().size() == 5, "calm: five teams at t=0, sleek-moth among them (%s)" % [_alive_names()])
	var pelican = Rally.apps.get("deft-pelican")
	_check(pelican != null and pelican is Rally.Team, "calm: a team is a Rally.Team")
	if pelican != null:
		# Every field tree.gd reads from a Workspace.App is there.
		for f in ["id", "name", "pid", "launched", "windows", "visible", "rects", "wkey", "cpu", "active", "hidden", "alive", "seen", "gone"]:
			_check(f in pelican, "calm: Team has App's field %s" % f)
		_check(pelican.story == "DSM-125" and pelican.part == 1 and pelican.windows == 1 and pelican.visible == 1,
			"calm: deft-pelican holds DSM-125 part 1 with one working session")
		_check(pelican.launched > 0.0 and pelican.launched < Time.get_unix_time_from_system() - 30 * 60,
			"calm: launched is the claim's start, 38 minutes back")
	var earwig = Rally.apps.get("balmy-earwig")
	_check(earwig != null and earwig.running and is_equal_approx(earwig.cpu, 0.8), "calm: a running job is heat 0.8")
	var moth = Rally.apps.get("sleek-moth")
	_check(moth != null and moth.hidden, "calm: a resting team is hidden")
	for s in ["service", "rally", "ledger", "roadmaps", "waiting", "inbox", "stalls", "teams", "marshal", "lamplighter"]:
		_check(Rally.up(s) and Rally.age(s) < 1.0 and Rally.reason(s) == "", "calm: %s up and fresh" % s)
	_check(Rally.age("nonsense") == INF and not Rally.up("nonsense"), "calm: an unknown section is down and never read")
	var lamp: Dictionary = Rally.state.get("lamplighter", {})
	_check(lamp.get("daemons", []).size() == 7 and int(lamp.get("lit", 0)) == 7 and lamp.has("disk") and lamp.has("reporter"),
		"calm: the lamplighter's report has the YGG-16 shape, all 7 lit")
	var actives := Rally.alive_apps().filter(func(a) -> bool: return a.active)
	_check(actives.size() == 1, "calm: exactly one active team")

	_run_to(src, 10.0)
	_check(not Rally.apps["sleek-moth"].alive and Rally.apps["sleek-moth"].gone >= 0.0, "calm: sleek-moth parks and withers")
	_check(_alive_names().size() == 4, "calm: four teams after it parks")
	_run_to(src, 30.0)
	_check(_kinds() == ["landed"], "calm: one landing by t=30 (got %s)" % [_kinds()])
	if not _events.is_empty():
		var landed: Dictionary = _events[0][1]
		_check(landed.get("story", "") != "" and landed.get("commit", "") != "" and landed.get("seq", 0) == 3421,
			"calm: the landing names its story, commit and seq 3421")
	_check(_records.size() == 4 and Rally.records.size() == 4, "calm: four records by t=30 (got %d)" % _records.size())
	_check(int(Rally.state["ledger"]["head"]) == 3422, "calm: the ledger's head follows the records")
	_check(_backlogs.is_empty(), "calm: no backlog")


func _caution() -> void:
	var src := _play("caution")
	_run_to(src, 30.0)
	var gull = Rally.apps["vibrant-gull"]
	_check(gull.alive and gull.story == "" and gull.stall == "missed_check_in" and gull.visible == 0,
		"caution: vibrant-gull stays on the tree, without a claim, stalled and idle")
	_check(Rally.state["stalls"]["rows"].size() == 1, "caution: one stall row")
	_check(int(Rally.state["inbox"]["open"]) == 1 and int(Rally.state["inbox"]["urgent"]) == 1, "caution: the operator is needed, urgently")
	_check("need_set" in _kinds() and not "need_cleared" in _kinds(), "caution: need_set by t=30, not yet cleared")
	_run_to(src, 56.0)
	_check("need_cleared" in _kinds() and int(Rally.state["inbox"]["open"]) == 0, "caution: need_cleared by t=56")
	_check(Rally.source_name == "scripted", "caution: the service stays up")


func _service_down() -> void:
	var src := _play("service_down")
	_run_to(src, 10.0)
	var stays := {}
	for a in Rally.alive_apps():
		stays[a.id] = a.seen
	_run_to(src, 20.0)
	_check(Rally.source_name == "none", "service_down: source_name none while the service is down")
	_check(Rally.alive_apps().is_empty(), "service_down: every team withers to a ghost")
	_check(not Rally.up("service") and not Rally.up("waiting") and Rally.reason("waiting") != "",
		"service_down: service sections down, with a reason")
	_check(Rally.up("marshal") and Rally.up("lamplighter"), "service_down: Marshal and the lamplighter still read")
	var lamp_down: Dictionary = Rally.state.get("lamplighter", {})
	_check(int(lamp_down.get("lit", 0)) == 6 and lamp_down["daemons"][0].get("reason", "") == "rally is inactive/dead",
		"service_down: the lamplighter sees rally's lamp out, with why")
	_check(Rally.state.has("waiting") and int(Rally.state["waiting"]["count"]) == 2 and Rally.age("waiting") < INF,
		"service_down: the waiting list's last known value is kept, dated")
	var gone_at := -1.0
	var same := true
	for a in Rally.apps.values():
		if gone_at < 0.0:
			gone_at = a.gone
		same = same and a.gone == gone_at
	_check(same, "service_down: one loss time for the whole outage")
	var seen_before := _records.size()
	_run_to(src, 44.0)
	_check(_records.size() == seen_before and _kinds().is_empty(), "service_down: no records or events while down")
	_run_to(src, 46.0)
	_check(Rally.source_name == "scripted", "service_down: back to scripted at t=46")
	var revived := true
	for id in stays:
		revived = revived and Rally.apps[id].alive and Rally.apps[id].seen == stays[id]
	_check(revived, "service_down: the teams revive in place, their stays kept")
	_check(_backlogs.size() == 1, "service_down: exactly one backlog line (got %d)" % _backlogs.size())
	if _backlogs.size() == 1:
		var b: Dictionary = _backlogs[0]
		_check(int(b["counts"]["landed"]) == 1 and b["latest"].has("landed") and int(b["from"]) == 3420 and int(b["to"]) == 3424,
			"service_down: the backlog counts the one missed landing, records 3421-3424 after 3420")
	_check(_kinds().is_empty(), "service_down: missed landings come only in the backlog")
	_check(_records.size() == seen_before + 4, "service_down: the missed records reach the ticker")


## YGG-24: the helper itself dies, says so once, and then says nothing.
func _helper_dies() -> void:
	var src := _play("helper_dies")
	_failures.clear()
	_run_to(src, 10.0)
	_check(Rally.source_name == "scripted" and _failures.is_empty(), "helper_dies: well until FAULT_AT")
	var lines := [0]
	var count := func(_d: Dictionary) -> void: lines[0] += 1
	src.line.connect(count)
	_run_to(src, 16.0)
	_check(_failures == [SyntheticRallySource.DIED], "helper_dies: failed once, as the helper says it (%s)" % [_failures])
	_check(Rally.source_name == "none" and Rally.alive_apps().is_empty() and Rally.reason("service") == SyntheticRallySource.DIED,
		"helper_dies: the feed is lost, with the helper's reason, and the teams wither")
	var at_death: int = lines[0]
	_run_to(src, 44.0)
	_check(lines[0] == at_death and _failures.size() == 1, "helper_dies: silence while dead, no healthy lines, no repeat")
	_run_to(src, 46.0)
	src.line.disconnect(count)
	_check(Rally.source_name == "scripted" and Rally.up("service"), "helper_dies: back after the respawn")
	_check(_backlogs.size() == 1 and _backlogs[0]["need"]["was"] == null and int(_backlogs[0]["counts"]["landed"]) == 1,
		"helper_dies: one backlog line, need.was null as a respawn can't know (%s)" % [_backlogs])
	_check(_kinds().is_empty(), "helper_dies: nothing one by one")
	src.seek(30.0)
	_check(_failures.size() == 2 and Rally.source_name == "none", "helper_dies: seeking into the death fails, sends no state")
	_failures.clear()


## The crew's pace (YGG-33): running_count(), last_activity(), crew_changed.
func _crew() -> void:
	var src := _play("calm")
	_run_to(src, 1.0)
	_check(Rally.running_count() == 1 and Rally.apps["balmy-earwig"].running,
		"crew: calm runs one job, balmy-earwig's; sleek-moth rests and isn't counted (%d)" % Rally.running_count())
	_check(absf(Rally.last_activity() - Time.get_unix_time_from_system()) < 1.0, "crew: while a team runs, its activity is now")
	_check(Rally.apps["balmy-earwig"].last_ran > 0.0, "crew: a running team's last run is kept")
	# Without a roster read the helper leaves `running` out: the last value holds.
	var d := src.state_at(src.now())
	for t in d["teams"]:
		t.erase("running")
		t.erase("session")
	Rally.ingest(d)
	_check(Rally.running_count() == 1, "crew: running held when a state line leaves it out")
	src = _play("service_down")
	_run_to(src, 10.0)
	var before := Rally.running_count()
	_run_to(src, 20.0)
	_check(Rally.frozen and Rally.running_count() == before and before == 1,
		"crew: the feed lost, the frozen picture keeps its count (%d, was %d)" % [Rally.running_count(), before])
	_crews.clear()
	Rally.stop()
	_check(Rally.running_count() == 0 and _crews == [0], "crew: stop() counts none, and says so once (%s)" % [_crews])


## Josh's demo of the voyage loop (M6): open, work, all idle, one resumes, close.
func _voyage_day() -> void:
	var src := _play("voyage_day")
	_crews.clear()
	_run_to(src, 2.0)
	_check(Rally.running_count() == 0 and Rally.last_activity() == 0.0 and _alive_names().is_empty(),
		"voyage_day: no rally yet, no crew, no activity")
	_run_to(src, 10.0)
	_check(Rally.running_count() == 4 and _crews == [4], "voyage_day: open, all four teams run (%d, %s)" % [Rally.running_count(), _crews])
	_check("rally_opened" in _kinds(), "voyage_day: rally_opened")
	_run_to(src, 40.0)
	var seen := _records.size()
	_check(Rally.running_count() == 0 and _crews == [4, 0], "voyage_day: all idle at 35 (%s)" % [_crews])
	_check(absf(Rally.last_activity() - (src._epoch + SyntheticRallySource.DAY_IDLE_AT)) < 0.5,
		"voyage_day: the last activity is when they stopped, 35 s (%.1f)" % (Rally.last_activity() - src._epoch))
	_check(_alive_names().size() == 4 and Rally.apps["deft-pelican"].visible == 0 and Rally.apps["deft-pelican"].activity == "idle",
		"voyage_day: idle teams stay on the tree, their sessions idle")
	var head := int(Rally.state["ledger"]["head"])
	_run_to(src, 74.0)
	_check(_records.size() == seen and Rally.running_count() == 0, "voyage_day: no records and no jobs while all idle")
	_check(int(Rally.state["ledger"]["head"]) == head, "voyage_day: the ledger's head holds while nothing is written")
	_run_to(src, 80.0)
	var pel: Rally.Team = Rally.apps["deft-pelican"]
	_check(Rally.running_count() == 1 and pel.running and _crews == [4, 0, 1],
		"voyage_day: deft-pelican alone resumes at 75 (%s)" % [_crews])
	_run_to(src, 105.0)
	_check(Rally.running_count() == 0 and absf(Rally.last_activity() - (src._epoch + SyntheticRallySource.DAY_DONE_AT)) < 7.5,
		"voyage_day: idle again from 100 (%.1f)" % (Rally.last_activity() - src._epoch))
	_run_to(src, 112.0)
	_check("rally_closed" in _kinds() and not Rally.state["rally"]["open"] and _alive_names().is_empty(),
		"voyage_day: the rally closes at 110, its teams leave")
	_check(_crews == [4, 0, 1, 0], "voyage_day: crew_changed only when the count does (%s)" % [_crews])


func _marshal_down() -> void:
	var src := _play("marshal_down")
	_run_to(src, 10.0)
	var earwig_windows: int = Rally.apps["balmy-earwig"].windows
	_run_to(src, 20.0)
	_check(Rally.source_name == "scripted", "marshal_down: source_name stays scripted")
	_check(not Rally.up("marshal") and Rally.reason("marshal").contains("daemon"), "marshal_down: Marshal down, with its reason")
	_check(_alive_names().size() == 4, "marshal_down: the teams stay on the tree")
	_check(earwig_windows == 2 and Rally.apps["balmy-earwig"].windows == 2 and Rally.apps["balmy-earwig"].wake == "channel",
		"marshal_down: session facts hold their last read value")
	_check(not Rally.no_reader(), "marshal_down: a reader ran and got nothing: unreachable, not no reader")
	_run_to(src, 46.0)
	_check(Rally.up("marshal"), "marshal_down: Marshal back at t=46")
	src = _play("no_reader")
	_run_to(src, 20.0)
	_check(not Rally.up("marshal") and Rally.no_reader() and Rally.reason("marshal").begins_with("no roster reader"),
		"no_reader: Marshal unread, flagged no_reader, with the helper's reason")
	var lamps: Array = Rally.state["lamplighter"]["daemons"]
	_check(lamps.filter(func(l): return l["name"] == "marshal")[0]["up"], "no_reader: the daemon's own lamp stays lit")
	_run_to(src, 46.0)
	_check(Rally.up("marshal") and not Rally.no_reader(), "no_reader: cleared when a roster reads")


func _voyage() -> void:
	var src := _play("voyage")
	_run_to(src, 3.0)
	_check(Rally.alive_apps().is_empty() and not bool(Rally.state["rally"]["open"]), "voyage: no rally, no teams, before t=5")
	_check(Rally.source_name == "scripted", "voyage: the service is up with no rally open")
	_run_to(src, 6.0)
	_check(_kinds() == ["rally_opened"] and bool(Rally.state["rally"]["open"]), "voyage: rally_opened at t=5")
	_check(_alive_names().size() == 4, "voyage: four teams once it opens")
	_run_to(src, 81.0)
	_check(_kinds().has("rally_closed") and _kinds().has("need_set") and _kinds().has("need_cleared"),
		"voyage: need set and cleared, then rally_closed (got %s)" % [_kinds()])
	_check(Rally.alive_apps().is_empty(), "voyage: the teams wither when the rally closes")


func _restart() -> void:
	var src := _play("restart")
	_run_to(src, 15.0)
	var ridge = Rally.apps["steely-ridge"]
	_check(ridge.alive and ridge.succeeds == "" and ridge.session_names == PackedStringArray(["steely-ridge"]),
		"restart: steely-ridge before, its session named")
	_run_to(src, 22.0)
	var keen = Rally.apps.get("keen-ridge")
	_check(keen != null and keen.alive and keen.succeeds == "steely-ridge" and keen.story == "DSM-52",
		"restart: keen-ridge succeeds steely-ridge and keeps DSM-52")
	_check(not Rally.apps["steely-ridge"].alive, "restart: the predecessor withers in the same read")
	_check(_alive_names().size() == 4, "restart: still four teams")


## A source that goes silent is stalled: down, ghosts, and back on its next line.
func _watchdog() -> void:
	var src := _play("calm")
	Rally.ingest({"t": 0.0, "kind": "state", "interval": 0.05, "service": {"up": true},
		"teams": [{"name": "deft-pelican"}]})
	var waited := 0.0
	while _stalls.is_empty() and waited < 3.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	_check(_stalls.size() == 1, "watchdog: a silent source is stalled once (got %d)" % _stalls.size())
	_check(Rally.source_name == "none" and not Rally.up("service") and Rally.alive_apps().is_empty(),
		"watchdog: stalled means down, with ghosts")
	src.seek(1.0)
	_check(Rally.source_name == "scripted" and Rally.up("service"), "watchdog: the next line recovers")


func _failure() -> void:
	var src := _play("calm")
	src.failed.emit("helper exited")
	_check(_failures == ["helper exited"], "failure: failed carries the source's reason")
	_check(Rally.source_name == "none" and Rally.reason("service") == "helper exited", "failure: down with that reason")
	Rally.stop()
	_check(Rally.source() == null and Rally.source_name == "none" and Rally.alive_apps().is_empty(),
		"stop: no source, source_name none, ghosts only")
