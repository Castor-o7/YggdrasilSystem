extends Node
## The watchman disc names the longest-stuck team (YGG-71), by the helper's
## one rule shared with the sap's bud: effort.stuck_since_ms, present while
## a claim has had no activity for 5+ min and its CPU is known and under 0.2
## cores (helper/yggrally.py, Feed._stuck).
##  1. Synthetic: the calm rally frozen (speed 0, so no line overwrites what
##     the probe sets), with stuck_since_ms put on its teams: none stuck
##     (no line, no filler, no QUIETEST), one, then two (the longest).
##  2. Live: the cockpit on the helper, read-only. The disc's line must name
##     the team the helper's own line calls longest stuck, or be absent when
##     the helper calls none stuck.
## Windowed it keeps stills of the disc in screenshots/stuck/.
##   godot --headless --path game res://tools/stuck_probe.tscn
## Exits 1 on any failure.

const WATCHMAN := preload("res://scenes/blocks/watchman.gd")

var _fails := 0
var _checks := 0
var _main: Node
var _w: SigilBlock


func _ready() -> void:
	OS.low_processor_usage_mode = false
	_main = load("res://scenes/main.tscn").instantiate()
	_main.persist = false
	add_child(_main)
	for c in _main.get_node("Hull").get_children():
		if c is SigilBlock and c.title == "watchman":
			_w = c
	var src := Rally.use_synthetic("calm")
	src.seek(10.0)
	src.speed = 0.0
	await _frames(60)          # the fade out of the stow
	var now_ms := Time.get_unix_time_from_system() * 1000.0
	_set_stuck({})
	var lines := _texts()
	_check(not _any(lines, "STUCK") and not _any(lines, "QUIETEST"), "none stuck: no line, no filler (%s)" % [lines])
	await _frames(2)
	_check(_dial()._stall_sweep() < 0.0 and _dial()._sweep < 0.0, "none stuck: the ring is calm, no sweep (%.2f)" % _dial()._sweep)
	await _still("none")
	_set_stuck({"deft-pelican": now_ms - 7.0 * 60000.0})
	lines = _texts()
	_check(_texts().has("STUCK DEFT-PELICAN"), "one stuck: named, no second clock beside the tree's (%s)" % [lines])
	await _frames(2)
	var window := float(Rally.state.get("stalls", {}).get("window_ms", 1800000)) / 1000.0
	var want_sweep := (7.0 * 60.0 - 300.0) / window
	_check(absf(_dial()._sweep - want_sweep) < 0.01, "one stuck: the ring sweeps its 2 min stuck over the %.0f min window (%.3f, want %.3f)" % [window / 60.0, _dial()._sweep, want_sweep])
	await _still("one")
	_set_stuck({"deft-pelican": now_ms - 7.0 * 60000.0, "steely-ridge": now_ms - 42.0 * 60000.0})
	lines = _texts()
	_check(lines.has("STUCK STEELY-RIDGE") and not _any(lines, "DEFT-PELICAN"), "two stuck: the longest (%s)" % [lines])
	await _frames(2)
	_check(_dial()._sweep >= 1.0, "two stuck: the longest is past the window, the ring full and warm (%.2f)" % _dial()._sweep)
	await _still("longest")

	Rally.use_helper()
	Rally.state["teams"] = []    # not the frozen synthetic's: wait for the helper's own
	var waited := 0.0
	# Until a line carries CPU (the helper's second roster read, ~30 s): before
	# it no team can be stuck, and "nobody" would be an empty answer.
	while not _has_cpu() and waited < 90.0:
		await get_tree().create_timer(0.25).timeout
		waited += 0.25
	if Rally.state.get("teams", []).is_empty():
		print("  live: no teams to read (service %s)" % ("up" if Rally.up("service") else "down"))
	elif not _has_cpu():
		_check(false, "live: a line with CPU within 90 s")
	else:
		var want := ""
		var oldest := INF
		for t in Rally.state["teams"]:
			var e = t.get("effort")
			if e is Dictionary and e.get("stuck_since_ms") != null and float(e["stuck_since_ms"]) < oldest:
				oldest = float(e["stuck_since_ms"])
				want = str(t["name"]).to_upper()
		print("  live: CPU after %.0f s; %s" % [waited, ", ".join(Rally.state["teams"].map(func(t): return "%s %s" % [t["name"], t.get("effort", {})]))])
		await _frames(4)
		lines = _texts()
		var got := ""
		for l in lines:
			if l.begins_with("STUCK "):
				got = l.get_slice(" ", 1)
		_check(got == want, "live: the disc names %s, the helper's longest stuck %s (%s)" % [
			got if got != "" else "nobody", want if want != "" else "nobody", lines])
		_check((want == "") == (_dial()._stall_sweep() < 0.0), "live: the ring agrees with the line (sweep %.2f)" % _dial()._stall_sweep())
		# YGG-73: a team parked in a Marshal wait is waiting on someone, not
		# stuck, whatever its quiet; and the disc gives no second clock.
		var parked := []
		for t in Rally.state["teams"]:
			var ses = t.get("session")
			if ses is Dictionary and str(ses.get("wake", "")) == "waiting":
				parked.append(str(t["name"]))
				_check(t.get("effort", {}).get("stuck_since_ms") == null,
					"live: %s is parked in a Marshal wait, so not stuck" % t["name"])
		print("  live: parked in a Marshal wait: %s" % [parked])
		var aged := lines.filter(func(l): return str(l).begins_with("STUCK ") and str(l).split(" ").size() != 2)
		_check(aged.is_empty(), "live: the disc's STUCK line carries no age (%s)" % [lines])
		await _still("live")
	Rally.stop()
	print("stuck_probe: %d checks, %d failed" % [_checks, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


static func _has_cpu() -> bool:
	for t in Rally.state.get("teams", []):
		if t is Dictionary and t.get("effort") is Dictionary and t["effort"].has("cpu"):
			return true
	return false


## Puts stuck_since_ms on the frozen state's teams by name; clears the rest.
func _set_stuck(by_name: Dictionary) -> void:
	for t in Rally.state.get("teams", []):
		var e: Dictionary = t.get("effort", {}) if t.get("effort") is Dictionary else {}
		e.erase("stuck_since_ms")
		if by_name.has(t["name"]):
			e["stuck_since_ms"] = by_name[t["name"]]
		t["effort"] = e
	_dial().queue_redraw()


func _dial() -> Node2D:
	return _w.get_node("Dial")


func _texts() -> Array:
	var out := []
	for l in _dial()._lines(Rally.state.get("waiting", {}).get("rows", []), true):
		out.append(str(l[0]))
	return out


static func _any(lines: Array, text: String) -> bool:
	for l in lines:
		if text in str(l):
			return true
	return false


func _still(name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await _frames(8)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var r := Rect2i(_w.get_global_transform_with_canvas() * Rect2(Vector2(-10, -10), _w.size + Vector2(20, 90)))
	img = img.get_region(r.intersection(Rect2i(Vector2i.ZERO, img.get_size())))
	var dir := ProjectSettings.globalize_path("res://../screenshots/stuck")
	DirAccess.make_dir_recursive_absolute(dir)
	img.save_png("%s/%s.png" % [dir, name])


func _check(ok: bool, what: String) -> void:
	_checks += 1
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame
