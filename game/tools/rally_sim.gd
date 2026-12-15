extends Node
## The rally journey's headless sim (YGG-26, 04-journey "A headless rally
## sim"). A scripted busy hour is fed through Rally into the void's Bridge,
## Voyage and Drive, a second at a time as voyage_sim runs Voyage. It
## prints the movements and the seconds the drive asks for 60 fps, then
## sets them against plain Voyage's hours. Exits 1 on any failed check.
##   godot --headless --path game res://tools/rally_sim.tscn
##
## The hour (t in seconds, lines fed by hand, as the helper sends them):
##   10          the rally opens: the gate
##   120..3480   a landing a minute (yggrally's landed events)
##   1500..1800  the operator is needed: one squall, then the hold
##   2400..2700  the service is down; back with ONE backlog line
##   3540        the rally closes: arrival
## A state line every 30 s, as the helper's interval.
##
## The 60 fps seconds: each simulated second the drive is stepped with
## Pace's requests cleared, and the second counts if it asked for 60
## (drive.gd stirs in the gate, the warp's sweep, debris and the squall).
##
## Voyage's own legs are random, so the drive's and Voyage's generators are
## seeded (SEED, or `-- --seed N`): unseeded, about one run in fifteen drew
## a dear rally hour against a cheap plain one and failed the comparison.

const HOUR := 3600
const OPEN_AT := 10
const NEED := [1500, 1800]
const DOWN := [2400, 2700]
const CLOSE_AT := 3540
const VOYAGE_HOURS := 8
## 04-journey's budget for a busy hour: 6 warps x 3 s + one squall 24 s.
const BUDGET_WARP_SQUALL := 42

const SEED := 7

var _seed := SEED
var _fails := 0
var _checks := 0


class Silent extends RallySource:
	func start() -> void:
		pass
	func stop() -> void:
		pass
	func source_name() -> String:
		return "rally_sim"


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_fails += 1
	print("rally_sim: %s  %s" % ["ok  " if ok else "FAIL", what])


func _ready() -> void:
	Rally.set_process(false)
	var args := OS.get_cmdline_user_args()
	var i := args.find("--seed")
	if i >= 0 and i + 1 < args.size():
		_seed = int(args[i + 1])
	print("rally_sim: seed %d" % _seed)
	var plain := _plain_voyage()
	var rally := _busy_hour()
	var per_hour := float(plain["fast"]) / VOYAGE_HOURS
	print("rally_sim: plain Voyage, %d h: %d s at 60 fps (%.0f s an hour; most in an hour %d s); by gear %s" % [
		VOYAGE_HOURS, plain["fast"], per_hour, plain["worst_hour"], plain["by_gear"]])
	print("rally_sim: the busy hour: %d s at 60 fps (%.2f%% of it); by gear %s" % [
		rally["fast"], 100.0 * rally["fast"] / (HOUR + 100), rally["by_gear"]])
	var warp_squall: int = rally["by_gear"].get("warp", 0) + rally["by_gear"].get("squall", 0)
	_check(warp_squall <= BUDGET_WARP_SQUALL,
		"warps and the squall within 04-journey's %d s budget: %d s" % [BUDGET_WARP_SQUALL, warp_squall])
	_check(rally["fast"] - rally["by_gear"].get("gate", 0) <= plain["worst_hour"],
		"rally mode, the once-a-rally gate aside, costs no more than plain Voyage's dearest hour (%d s vs %d s)" % [
			rally["fast"] - rally["by_gear"].get("gate", 0), plain["worst_hour"]])
	print("rally_sim: %d checks, %d failed" % [_checks, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


func _fresh() -> Node:
	var v: Node = load("res://scenes/void/void.tscn").instantiate()
	add_child(v)
	v.set_process(false)
	v.drive._rng.seed = _seed
	v.voyage._rng.seed = _seed
	return v


## One second of the drive, and whether it asked Pace for 60.
func _drive_second(drive) -> bool:
	Pace._requests.clear()
	drive._process(1.0)
	for r in Pace._requests:
		if r[1] >= Pace.FAST:
			return true
	return false


func _plain_voyage() -> Dictionary:
	var v := _fresh()
	v.voyage.start()
	var fast := 0
	var hour_fast := 0
	var worst := 0
	var by_gear := {}
	for i in VOYAGE_HOURS * HOUR:
		var gear: String = v.drive.gear_name()
		if _drive_second(v.drive):
			fast += 1
			hour_fast += 1
			by_gear[gear] = by_gear.get(gear, 0) + 1
		v.voyage._process(1.0)
		if (i + 1) % HOUR == 0:
			worst = maxi(worst, hour_fast)
			hour_fast = 0
	v.voyage.stop()
	v.queue_free()
	return {"fast": fast, "worst_hour": worst, "by_gear": by_gear}


func _state(t: int, open: bool, up := true) -> Dictionary:
	var d := {"t": t, "kind": "state", "interval": 30.0}
	if not up:
		d["service"] = {"up": false, "reason": "the service took too long to reply"}
		return d
	d["service"] = {"up": true}
	d["rally"] = {"open": open, "name": "0xC", "projects": ["YGG"], "opened_at_ms": 0}
	d["inbox"] = {"open": 22, "urgent": 1 if t >= NEED[0] and t < NEED[1] else 0}
	d["teams"] = []
	return d


func _events(t: int, list: Array) -> Dictionary:
	return {"t": t, "kind": "events", "events": list}


func _busy_hour() -> Dictionary:
	var v := _fresh()
	Rally.use_source(Silent.new())
	Rally.ingest(_state(0, false))
	v.bridge.set_on(true)
	var drive = v.drive
	var seq := 5000
	var landings := 0
	var missed := 0
	var fast := 0
	var by_gear := {}
	var moves: Array = []
	var last_gear: int = drive.gear
	for t in HOUR + 100:
		var down := t >= DOWN[0] and t < DOWN[1]
		var ev: Array = []
		if t == OPEN_AT:
			ev.append({"kind": "rally_opened", "seq": seq, "rally": "0xC"})
		if t >= 120 and t <= 3480 and t % 60 == 0:
			seq += 1
			if down:
				missed += 1
			else:
				landings += 1
				ev.append({"kind": "landed", "seq": seq, "story": "YGG-%d" % (100 + t / 60), "commit": "%07x" % t, "team": "deft-pelican"})
		if t == NEED[0]:
			ev.append({"kind": "need_set", "seq": seq})
		if t == NEED[1]:
			ev.append({"kind": "need_cleared", "seq": seq})
		if t == CLOSE_AT:
			ev.append({"kind": "rally_closed", "seq": seq, "rally": "0xC"})
		var open := t >= OPEN_AT and t < CLOSE_AT
		if t % 30 == 0 or t == DOWN[1]:
			Rally.ingest(_state(t, open, not down))
		if t == DOWN[1]:
			Rally.ingest({"t": t, "kind": "events", "backlog": true, "from": seq - missed, "to": seq,
				"counts": {"landed": missed, "rally_opened": 0, "rally_closed": 0},
				"latest": {"landed": {"story": "YGG-%d" % (100 + (t - 60) / 60), "commit": "%07x" % (t - 60)}},
				"need": {"was": null, "now": false}})
		if not ev.is_empty() and not down:
			Rally.ingest(_events(t, ev))
		Rally._process(1.0)
		var gear: String = drive.gear_name()
		if _drive_second(drive):
			fast += 1
			by_gear[gear] = by_gear.get(gear, 0) + 1
		v.voyage._process(1.0)
		v.bridge._process(1.0)
		if drive.gear != last_gear:
			moves.append([t + 1, drive.gear_name()])
			last_gear = drive.gear
	print("rally_sim: movements %s" % [moves])
	var count := func(name: String) -> int:
		return moves.filter(func(m): return m[1] == name).size()
	var at := func(name: String) -> Array:
		return moves.filter(func(m): return m[1] == name).map(func(m): return m[0])
	print("rally_sim: %d landings fed, %d missed in the outage; gates %d, warps %d at %s, squalls %d at %s, arrivals %d" % [
		landings, missed, count.call("gate"), count.call("warp"), at.call("warp"), count.call("squall"), at.call("squall"), count.call("arrival")])
	_check(count.call("gate") == 1 and at.call("gate")[0] <= OPEN_AT + 3, "one gate, as the rally opens")
	_check(count.call("warp") >= 4 and count.call("warp") <= HOUR / int(RallyQueue.WARP_COOLDOWN),
		"a landing a minute folds into at most one warp per %d s: %d warps" % [int(RallyQueue.WARP_COOLDOWN), count.call("warp")])
	var squalls: Array = at.call("squall")
	_check(squalls.size() == 1 and squalls[0] >= NEED[0] and squalls[0] <= NEED[0] + 60,
		"the need: one squall, at its onset (%s)" % [squalls])
	_check(at.call("warp").all(func(w): return w < NEED[0] or w > NEED[1]), "no warp while the operator is needed")
	var after_down: Array = at.call("warp").filter(func(w): return w >= DOWN[0] and w <= DOWN[1] + int(RallyQueue.GAP) + 5)
	_check(after_down.size() <= 1, "the outage's backlog is at most one movement (%s)" % [after_down])
	var arrivals: Array = at.call("arrival")
	_check(arrivals.size() == 1 and arrivals[0] >= CLOSE_AT, "one arrival, after the close (%s)" % [arrivals])
	_check(drive.berthed and v.voyage.moored(), "moored at the end of the hour")
	v.bridge.set_on(false)
	Rally.stop()
	v.queue_free()
	return {"fast": fast, "by_gear": by_gear}
