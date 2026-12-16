extends Node
## The destination (YGG-34, M6): the gate for a rally's opening names it.
## The plate's lines from a name; then the synthetic "voyage" rally, which
## opens at 5 s, played through Rally into the void's Bridge, Voyage, Drive
## and Gate a second at a time, as bridge_probe does; then the same rally
## joined mid-way, where no gate is owed and so no plate. Prints each check
## and exits 1 on any failure.
##   godot --headless --path game res://tools/destination_probe.tscn

const GATE := preload("res://scenes/void/gate.gd")

var _failed := 0
var _checks := 0


func _ready() -> void:
	Rally.set_process(false)
	_check("number, title, sub-line", GATE.plate_lines("0xC Yggdrasil: the rally bridge") == ["DESTINATION · 0xC", "YGGDRASIL", "THE RALLY BRIDGE"])
	_check("no colon: the whole rest is the title", GATE.plate_lines("0xD Cat club") == ["DESTINATION · 0xD", "CAT CLUB", ""])
	_check("no number: the tag alone", GATE.plate_lines("Meow") == ["DESTINATION", "MEOW", ""])
	_check("edges trimmed", GATE.plate_lines("  0x1F  Far :  away  ") == ["DESTINATION · 0x1F", "FAR", "AWAY"])

	# The opening.
	var v := _fresh()
	var gate = v.get_node("Gate")
	v.bridge.set_on(true)
	var src: SyntheticRallySource = Rally.use_synthetic("voyage")
	src.set_process(false)
	var at := _run_until(src, v, 20, func(): return v.drive.gear == v.drive.GATE)
	_check("the rally opens: the gate (at %d s)" % at, at >= 5 and at <= 7)
	_check("the queue kept the name", v.bridge.queue.destination == SyntheticRallySource.NAME)
	_check("its plate names it", gate.destination == SyntheticRallySource.NAME)
	_check("a scripted rally's plate says SIM", gate.sim)
	_check("the scripted rally carries its full name", SyntheticRallySource.NAME.begins_with("0xC ") and ":" in SyntheticRallySource.NAME)
	# Through the sequence: it lands in cruise, the gate dissolves, the plate goes.
	_run_until(src, v, 60, func(): return v.drive.gear != v.drive.GATE)
	for i in 3:
		gate._process(1.0)
	_check("after the gate the plate is cleared", gate.destination.is_empty())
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
	_check("joined mid-rally: no gate, no plate", w.drive.gear != w.drive.GATE and w.get_node("Gate").destination.is_empty())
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
		v.get_node("Gate")._process(1.0)
		if done.call():
			return i + 1
	return -1


func _check(what: String, ok: bool) -> void:
	_checks += 1
	if not ok:
		_failed += 1
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
