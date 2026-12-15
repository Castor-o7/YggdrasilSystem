extends Node
## HelperRallySource end to end: spawns bin/yggrally (helper/build.sh), waits
## for its first state line, checks Rally names itself from it ("rally" with
## the service up, "none" with a reason without it), then stops it and checks
## the helper process is gone. Also checks a missing helper fails at once.
## Exits 1 on any failure. Needs no service: down is a valid answer.
##   godot --headless --path game res://tools/rally_helper_probe.tscn

var _fails := 0


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		print("FAIL: ", what)


func _ready() -> void:
	var failures: Array = []
	Rally.failed.connect(func(why: String) -> void: failures.append(why))
	var src := Rally.use_helper()
	var waited := 0.0
	# The first state line: the service read, up or down with its reason.
	while Rally.reason("service") == "not read yet" and not Rally.up("service") and waited < 60.0:
		await get_tree().create_timer(0.25).timeout
		waited += 0.25
	_check(Rally.up("service") or Rally.reason("service") != "not read yet", "a state line within 60 s")
	var service_up := Rally.up("service")
	print("rally_helper_probe: first line after %.1f s; service %s; source_name %s; teams %d; marshal %s" % [
		waited, "up" if service_up else "down (%s)" % Rally.reason("service"),
		Rally.source_name, Rally.alive_apps().size(),
		"up" if Rally.up("marshal") else "down (%s)" % Rally.reason("marshal")])
	if service_up:
		_check(Rally.source_name == "rally", "service up: source_name rally")
		_check(Rally.state.has("rally") and Rally.state.has("ledger") and int(Rally.state["ledger"].get("head", 0)) > 0,
			"service up: rally and ledger read")
		for t in Rally.alive_apps():
			_check(t is Rally.Team and not t.name.is_empty(), "a live team is a named Rally.Team")
	else:
		_check(Rally.source_name == "none" and Rally.reason("service") != "", "service down: none, with a reason")
	var pid: int = src._proc.get("pid", 0)
	_check(pid > 0 and OS.is_process_running(pid), "the helper runs")
	Rally.stop()
	await get_tree().create_timer(0.5).timeout
	# Not OS.is_process_running: it errors on a pid already reaped.
	if OS.get_name() == "Linux":
		_check(pid > 0 and not DirAccess.dir_exists_absolute("/proc/%d" % pid), "stop() ends the helper")
	_check(Rally.source_name == "none" and Rally.alive_apps().is_empty(), "stopped: none, ghosts only")
	_check(failures.is_empty(), "no failure while it ran (got %s)" % [failures])

	# A helper that isn't there fails once, with where it looked.
	var missing := HelperRallySource.new()
	missing.set_script(load("res://rally/rally_helper.gd"))
	var lost: Array = []
	missing.failed.connect(func(why: String) -> void: lost.append(why))
	var real := HelperRallySource.helper_path()
	DirAccess.rename_absolute(real, real + ".away")
	add_child(missing)
	missing.start()
	DirAccess.rename_absolute(real + ".away", real)
	_check(lost.size() == 1 and lost[0].contains("missing"), "a missing helper fails at once (got %s)" % [lost])
	missing.queue_free()

	print("rally_helper_probe: %s" % ("ok" if _fails == 0 else "%d failed" % _fails))
	get_tree().quit(1 if _fails > 0 else 0)
