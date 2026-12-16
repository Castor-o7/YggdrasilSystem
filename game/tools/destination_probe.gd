extends Node
## The destination (YGG-34, M6): the gate for a rally's opening names it.
## The plate's lines from a name; then the synthetic "voyage" rally, which
## opens at 5 s, played through Rally into the void's Bridge, Voyage, Drive
## and Gate a second at a time, as bridge_probe does; then the same rally
## joined mid-way, where no gate is owed and so no plate. Prints each check
## and exits 1 on any failure.
##   godot --headless --path game res://tools/destination_probe.tscn

const PLATE := preload("res://scenes/void/plate.gd")

var _failed := 0
var _checks := 0


func _ready() -> void:
	Rally.set_process(false)
	_check("number, title, sub-line", PLATE.plate_lines("0xC Yggdrasil: the rally bridge") == ["DESTINATION · 0xC", "YGGDRASIL", "THE RALLY BRIDGE"])
	_check("no colon: the whole rest is the title", PLATE.plate_lines("0xD Cat club") == ["DESTINATION · 0xD", "CAT CLUB", ""])
	_check("no number: the tag alone", PLATE.plate_lines("Meow") == ["DESTINATION", "MEOW", ""])
	_check("edges trimmed", PLATE.plate_lines("  0x1F  Far :  away  ") == ["DESTINATION · 0x1F", "FAR", "AWAY"])

	# The opening.
	var v := _fresh()
	var plate = v.get_node("Plate")
	v.bridge.set_on(true)
	var src: SyntheticRallySource = Rally.use_synthetic("voyage")
	src.set_process(false)
	var at := _run_until(src, v, 20, func(): return v.drive.gear == v.drive.GATE)
	_check("the rally opens: the gate (at %d s)" % at, at >= 5 and at <= 7)
	_check("the queue kept the name", v.bridge.queue.destination == SyntheticRallySource.NAME)
	_check("its plate names it", plate.destination == SyntheticRallySource.NAME and plate._gear == v.drive.GATE)
	_check("a scripted rally's plate says SIM", plate.sim)
	_check("the scripted rally carries its full name", SyntheticRallySource.NAME.begins_with("0xC ") and ":" in SyntheticRallySource.NAME)
	# Through the sequence: it lands in cruise, and the plate goes with the return.
	_run_until(src, v, 60, func(): return v.drive.gear != v.drive.GATE)
	_run_until(src, v, 2, func(): return false)
	_check("after the gate the plate is cleared", plate.destination.is_empty())

	# Berthed after the close (D9), the next rally opens as a departure: Josh's
	# every day. The departure carries the plate, held into the first leg.
	_run_until(src, v, 120, func(): return v.drive.berthed and v.voyage.moored())
	_check("moored after the close", v.drive.berthed and v.voyage.moored())
	Rally.event.emit("rally_opened", {"kind": "rally_opened", "rally": "0xD Cat club: the feed"})
	var dep := _run_until(src, v, 5, func(): return v.drive.gear == v.drive.DEPART)
	_check("moored, a rally opens: the departure (in %d s)" % dep, dep > 0)
	_check("the departure's plate names it", plate.destination == "0xD Cat club: the feed" and plate._gear == v.drive.DEPART)
	_run_until(src, v, 2, func(): return false)
	_check("lettered in", plate._alpha >= 0.99)
	var left := _run_until(src, v, 40, func(): return v.drive.gear != v.drive.DEPART)
	_check("it holds through the departure (%d s)" % left, left > 0 and plate._alpha >= 0.99)
	# Clear of the port, the gate still owed for the opening (YGG-15): the
	# same plate runs on through it, not lettered in again.
	var g := _run_until(src, v, int(PLATE.HOLD_INTO), func(): return v.drive.gear == v.drive.GATE)
	_check("the gate follows the departure, and the plate stays up through it", g > 0 and plate._gear == v.drive.GATE and plate._alpha >= 0.99)
	_run_until(src, v, 40, func(): return v.drive.gear != v.drive.GATE)
	_run_until(src, v, 2, func(): return false)
	_check("then it goes out with the gate's return", plate.destination.is_empty() and not plate.visible)

	# A departure with no gate after it (say the pilot takes the helm): the
	# plate holds HOLD_INTO into the leg, then goes out over OUT.
	var p2 = v.get_node("Plate")
	p2.show_for("0xE Solo", v.drive.DEPART, false)
	p2._t = 2.0
	v.drive.shift(v.drive.CRUISE)
	p2._process(1.0)
	p2._process(PLATE.HOLD_INTO - 2.0)
	_check("no gate after: held into the leg", p2._alpha >= 0.99)
	p2._process(PLATE.OUT + 1.0)
	_check("no gate after: then out", p2.destination.is_empty())
	v.bridge.set_on(false)
	Rally.stop()
	v.queue_free()

	# Joined mid-rally: no gate, so nothing to name.
	var w := _fresh()
	var src2: SyntheticRallySource = Rally.use_synthetic("voyage")
	src2.set_process(false)
	src2.seek(20.0)
	w.bridge.set_on(true)
	_run_until(src2, w, 6, func(): return false)
	_check("joined mid-rally: no gate, no plate", w.drive.gear != w.drive.GATE and w.get_node("Plate").destination.is_empty())
	w.bridge.set_on(false)
	Rally.stop()
	w.queue_free()

	print("destination_probe: %d checks, %d failed" % [_checks, _failed])
	get_tree().quit(1 if _failed > 0 else 0)


func _fresh() -> Node:
	var v: Node = load("res://scenes/void/void.tscn").instantiate()
	add_child(v)
	v.set_process(false)
	return v


## A second at a time, as frames would, until `done` or `seconds`; the
## second it was done at, or -1.
func _run_until(src, v: Node, seconds: int, done: Callable) -> int:
	for i in seconds:
		src._process(1.0)
		Rally._process(1.0)
		v.drive._process(1.0)
		v.voyage._process(1.0)
		v.bridge._process(1.0)
		v.get_node("Plate")._process(1.0)
		if done.call():
			return i + 1
	return -1


func _check(what: String, ok: bool) -> void:
	_checks += 1
	if not ok:
		_failed += 1
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
