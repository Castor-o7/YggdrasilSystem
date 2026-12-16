extends Node
## RallyQueue's limits, checked headless (YGG-14): coalescing, the warp
## cooldown, the gap, the squall's limits, duplicates, the holds, and a
## backlog collapsing to one movement. Exits 1 on any failure.
##   godot --headless --path game res://tools/rally_queue_probe.tscn

var _fails := 0
var _checks := 0


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_fails += 1
	print("rally_queue_probe: %s  %s" % ["ok  " if ok else "FAIL", what])


func _ready() -> void:
	_open_and_close()
	_landings()
	_need()
	_backlogs()
	_quiet()
	print("rally_queue_probe: %d checks, %d failed" % [_checks, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


func _gear(m: Dictionary) -> int:
	return int(m.get("gear", 0))


func _open_and_close() -> void:
	var q := RallyQueue.new()
	_check(q.next(0.0, false, false).is_empty(), "nothing owed at first")
	q.offer("landed", {"story": "X-1"})
	_check(q.idle(), "a landing outside a rally moves nothing")
	q.offer("rally_opened", {})
	_check(_gear(q.next(0.0, false, false)) == q.GATE, "open: the gate")
	_check(_gear(q.next(0.0, true, false)) == q.DEPART, "open while moored: cast off first")
	q.taken({"gear": q.DEPART}, 0.0)
	_check(_gear(q.next(20.0, false, false)) == q.GATE, "then the gate, once clear of the port")
	q.taken({"gear": q.GATE}, 20.0)
	q.offer("landed", {"story": "X-3"})
	_check(q.next(20.0 + q.GAP - 1.0, false, false).is_empty(), "no warp inside the gap after the gate")
	_check(_gear(q.next(20.0 + q.GAP, false, false)) == q.WARP, "the warp once the gap is past")
	q.offer("rally_opened", {})
	_check(_gear(q.next(20.0 + q.GAP, false, false)) == q.WARP, "a second open is ignored")
	q.offer("landed", {"story": "X-2"})
	q.offer("rally_closed", {})
	var m := q.next(30.0, false, false)
	_check(_gear(m) == q.ARRIVE, "close: the arrival, not the warp it overtook")
	q.taken(m, 30.0)
	_check(q.idle(), "the close paid off everything")
	q.offer("rally_closed", {})
	_check(q.idle(), "a second close is ignored")
	q.offer("rally_opened", {})
	q.offer("rally_closed", {})
	_check(q.next(40.0, true, false).is_empty(), "a close while moored is moot")
	var r := RallyQueue.new()
	r.adopt(true, false)
	_check(r.idle() and r.rally_open, "adopting an open rally owes no gate")
	var h := RallyQueue.new()
	h.adopt(true, true)
	var hm := h.next(0.0, false, false)
	_check(hm.get("hold", false) and _gear(hm) == h.ETHER, "adopting an open rally with the operator needed: the hold, no squall (%s)" % h.describe())
	h.taken(hm, 0.0)
	_check(h.next(1.0, false, true).is_empty(), "and holding, nothing more")
	var hb := RallyQueue.new()
	hb.adopt(true, true)
	hb.backlog({"counts": {"landed": 0, "rally_opened": 0, "rally_closed": 0}, "need": {"was": true, "now": false}})
	_check(hb.next(0.0, false, false).is_empty(), "adopted need cleared in a gap before the hold: nothing owed (%s)" % hb.describe())
	var hc := RallyQueue.new()
	hc.adopt(false, true)
	_check(hc.idle(), "a need with no rally open: no hold")


func _landings() -> void:
	var q := RallyQueue.new()
	q.adopt(true, false)
	for i in 3:
		q.offer("landed", {"story": "DSM-%d" % i, "commit": "c%d" % i})
	var m := q.next(1000.0, false, false)
	_check(_gear(m) == q.WARP and "DSM-2" in m["why"] and "2 more" in m["why"],
		"three landings, one warp naming the newest (%s)" % m.get("why", ""))
	q.taken(m, 1000.0)
	_check(q.idle(), "the warp paid them all")
	q.offer("landed", {"story": "DSM-9"})
	_check(q.next(1000.0 + q.WARP_COOLDOWN - 1.0, false, false).is_empty(), "no second warp inside the cooldown")
	_check(_gear(q.next(1000.0 + q.WARP_COOLDOWN, false, false)) == q.WARP, "the warp once the cooldown is over")
	_check(q.next(1000.0 + q.WARP_COOLDOWN, true, false).is_empty(), "no warp while moored")
	_check(q.next(1000.0 + q.WARP_COOLDOWN, false, true).is_empty(), "no warp while holding")
	# A busy hour: a landing a minute, the queue asked every second.
	var p := RallyQueue.new()
	p.adopt(true, false)
	var warps := 0
	for s in 3600:
		if s % 60 == 0:
			p.offer("landed", {"story": "DSM-%d" % s})
		var n := p.next(float(s), false, false)
		if _gear(n) == p.WARP:
			p.taken(n, float(s))
			warps += 1
	_check(warps == int(3600.0 / p.WARP_COOLDOWN), "a landing a minute for an hour: %d warps" % warps)


func _need() -> void:
	var q := RallyQueue.new()
	q.adopt(true, false)
	q.offer("need_set", {})
	var m := q.next(5000.0, false, false)
	_check(_gear(m) == q.SQUALL, "need set: the squall")
	q.taken(m, 5000.0)
	q.offer("need_set", {})
	_check(q.idle(), "a second need_set is ignored")
	q.offer("landed", {"story": "A-1"})
	_check(q.next(5000.0 + q.WARP_COOLDOWN, false, true).is_empty(), "landings wait while the need holds")
	q.offer("need_cleared", {})
	m = q.next(5100.0, false, true)
	_check(m.get("release", false), "need cleared: let go of the hold")
	q.taken(m, 5100.0)
	_check(q.next(5100.0 + 10.0, false, false).is_empty(), "the gap holds the warp back after the squall")
	_check(_gear(q.next(5000.0 + q.GAP, false, false)) == q.WARP, "then the warp the need held back")
	# Need again soon: the squall waits out SQUALL_EVERY; cleared first, it's dropped.
	var r := RallyQueue.new()
	r.adopt(true, false)
	r.offer("need_set", {})
	r.taken(r.next(0.0, false, false), 0.0)
	r.offer("need_cleared", {})
	r.taken(r.next(10.0, false, true), 10.0)
	r.offer("need_set", {})
	_check(r.next(300.0, false, false).is_empty(), "a second need within SQUALL_EVERY: no squall yet")
	_check(_gear(r.next(r.SQUALL_EVERY, false, false)) == r.SQUALL, "its squall once SQUALL_EVERY is past")
	r.offer("need_cleared", {})
	_check(r.next(r.SQUALL_EVERY, false, false).is_empty(), "cleared before its squall: nothing owed")
	var g := RallyQueue.new()
	g.offer("rally_opened", {})
	g.taken(g.next(0.0, false, false), 0.0)
	g.offer("need_set", {})
	_check(_gear(g.next(30.0, false, false)) == g.SQUALL, "the need's squall doesn't wait out the gap after the gate")
	var c := RallyQueue.new()
	c.adopt(false, false)
	c.offer("need_set", {})
	_check(c.next(0.0, false, false).is_empty(), "a need outside a rally owes no squall")


func _backlogs() -> void:
	var q := RallyQueue.new()
	q.adopt(true, false)
	q.backlog({"counts": {"landed": 4, "rally_opened": 0, "rally_closed": 0},
		"latest": {"landed": {"story": "DSM-140", "commit": "abc1234"}}, "need": {"was": false, "now": false}})
	var m := q.next(0.0, false, false)
	_check(_gear(m) == q.WARP and "DSM-140" in m["why"], "a backlog of landings: one warp (%s)" % m.get("why", ""))
	q.taken(m, 0.0)
	_check(q.idle(), "and only one")
	var r := RallyQueue.new()
	r.adopt(true, false)
	r.backlog({"counts": {"landed": 6, "rally_opened": 0, "rally_closed": 1}, "need": {"was": false, "now": true}})
	m = r.next(0.0, false, false)
	r.taken(m, 0.0)
	_check(_gear(m) == r.ARRIVE and r.idle(), "landings, a need and a close: the arrival alone")
	var n := RallyQueue.new()
	n.adopt(true, false)
	n.backlog({"counts": {"landed": 2, "rally_opened": 0, "rally_closed": 0}, "need": {"was": false, "now": true}})
	m = n.next(0.0, false, false)
	n.taken(m, 0.0)
	_check(_gear(m) == n.SQUALL and n.idle(), "landings and a need: the squall alone")
	var o := RallyQueue.new()
	o.adopt(true, false)
	o.backlog({"counts": {"landed": 3, "rally_opened": 1, "rally_closed": 1}, "need": {"was": false, "now": false}})
	_check(o.rally_open and _gear(o.next(0.0, false, false)) == o.WARP, "closed and opened again in the gap: still open, one warp")
	var p := RallyQueue.new()
	p.adopt(false, false)
	p.backlog({"counts": {"landed": 3, "rally_opened": 1, "rally_closed": 1}, "need": {"was": false, "now": false}})
	_check(not p.rally_open and p.idle(), "a whole rally missed in the gap: nothing owed")
	var s := RallyQueue.new()
	s.adopt(true, true)
	s.backlog({"counts": {"landed": 0, "rally_opened": 0, "rally_closed": 0}, "need": {"was": true, "now": false}})
	_check(s.next(0.0, false, true).get("release", false), "a need that cleared in the gap: let go of the hold")


## The crew's quiet (YGG-32): all idle rests the ship, a job wakes it, and
## the need, the close and the mooring outrank the quiet.
func _quiet() -> void:
	var q := RallyQueue.new()
	q.adopt(true, false)
	q.set_quiet(true, "every team idle 5 min")
	var m := q.next(0.0, false, false, false)
	_check(m.get("rest", false) and "idle" in m["why"], "all idle, the rally open: rest (%s)" % m.get("why", ""))
	q.taken(m, 0.0)
	_check(q.next(1.0, false, false, true).is_empty(), "resting and still quiet: nothing owed")
	q.offer("landed", {"story": "YGG-9", "commit": "abc"})
	_check(q.next(2000.0, false, false, true).is_empty(), "a landing waits out the rest")
	q.set_quiet(false, "deft-pelican started a job")
	m = q.next(2001.0, false, false, true)
	_check(m.get("wake", false) and "deft-pelican" in m["why"], "a job: wake (%s)" % m.get("why", ""))
	q.taken(m, 2001.0)
	_check(_gear(q.next(2002.0, false, false, false)) == q.WARP, "awake, the landing's warp comes")
	# The need outranks the quiet: a squall from the rest, then a hold, never a rest.
	var n := RallyQueue.new()
	n.adopt(true, false)
	n.set_quiet(true)
	n.offer("need_set", {})
	m = n.next(0.0, false, false, true)
	_check(_gear(m) == n.SQUALL, "need while resting: the squall (%s)" % n.describe())
	n.taken(m, 0.0)
	_check(n.next(1.0, false, true, false).is_empty(), "holding for the need and quiet: still the hold, no rest")
	n.offer("need_cleared", {})
	m = n.next(2.0, false, true, false)
	_check(m.get("release", false), "need cleared: release first")
	n.taken(m, 2.0)
	_check(n.next(3.0, false, false, false).get("rest", false), "then, still quiet: rest")
	# The close outranks the quiet: arrival from the rest, and moored is no rest.
	var c := RallyQueue.new()
	c.adopt(true, false)
	c.set_quiet(true)
	c.offer("rally_closed", {})
	m = c.next(0.0, false, false, true)
	_check(_gear(m) == c.ARRIVE, "close while resting: arrival")
	c.taken(m, 0.0)
	_check(c.next(1.0, true, false, false).is_empty(), "moored and quiet: nothing owed, no rest")
	# No rally, no rest.
	var z := RallyQueue.new()
	z.adopt(false, false)
	z.set_quiet(true)
	_check(z.next(0.0, false, false, false).is_empty(), "quiet with no rally open: no rest")
