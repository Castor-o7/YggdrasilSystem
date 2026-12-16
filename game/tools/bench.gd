extends Node
## Idle-cost bench. Runs the cockpit windowed, with prefs untouched and
## no NERViewer docking, for a fixed time, and reports how much of one
## core it used (from ps) beside the frame rate it held. The zen paint
## and the window frames are off, so this is the resting cost of the
## void, the tree, the hull and the helper.
##
##   Godot --path game res://tools/bench.tscn -- --seconds 20 --fps 12
##   ... -- --desktop            over the desktop, as it really runs
##   ... -- --desktop --opaque   the same window without per-pixel alpha
##   Godot --path game --rendering-method mobile res://tools/bench.tscn -- --label mobile
##   Godot --path game --rendering-method gl_compatibility --rendering-driver opengl3 res://tools/bench.tscn -- --label gl
##   ... -- --voyage             with Voyage, the autopilot, flying
##   ... -- --rally-scripted calm  in rally mode on a synthetic scenario
##   ... -- --rally              in rally mode on the live rally (the yggrally
##                               helper's own CPU is not counted: this
##                               process's alone is)
##   ... -- --warmup 52 --seconds 22 --rally-scripted voyage_day --rest-after=15
##                               measure a stretch later in a run: here the
##                               voyage loop's rest (YGG-32), about 50 to 76 s;
##                               `rested` says whether Voyage rested at both ends
## The rally flags are main.gd's own; the bench only names the run by them.

var _warmup := 3.0
var _seconds := 20.0
var _fps := Pace.IDLE
var _label := "forward_plus"
var _desktop := false
var _opaque := false
var _voyage := false


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--seconds" and i + 1 < args.size():
			_seconds = float(args[i + 1])
		elif args[i] == "--warmup" and i + 1 < args.size():
			_warmup = float(args[i + 1])
		elif args[i] == "--fps" and i + 1 < args.size():
			_fps = int(args[i + 1])
		elif args[i] == "--label" and i + 1 < args.size():
			_label = args[i + 1]
		elif args[i] == "--desktop":
			_desktop = true
		elif args[i] == "--opaque":
			_opaque = true
		elif args[i] == "--voyage":
			_voyage = true
		elif args[i] == "--rally":
			_label += " rally:live"
		elif args[i] == "--rally-scripted" and i + 1 < args.size():
			_label += " rally:" + args[i + 1]
	Pace.idle_fps = _fps
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.persist = false
	add_child(main)
	if _desktop:
		main.set_desktop(true)
		_label += " desktop"
	if _opaque:
		get_window().transparent = false
		_label += " opaque"
	if _voyage:
		main.void_layer.voyage.toggle()
		_label += " voyage"
	await get_tree().create_timer(_warmup).timeout
	var voyage: Node = main.void_layer.voyage
	var rest0: bool = voyage.resting()
	var cpu0 := _cpu_seconds()
	var t0 := Time.get_ticks_usec()
	var frames0 := Engine.get_frames_drawn()
	await get_tree().create_timer(_seconds).timeout
	var cpu1 := _cpu_seconds()
	var wall := (Time.get_ticks_usec() - t0) / 1e6
	var frames := Engine.get_frames_drawn() - frames0
	var rest1: bool = voyage.resting()
	var drawn := "apps=%d (%s)" % [Workspace.alive_apps().size(), Workspace.source_name]
	if main.rally:
		drawn = "teams=%d (%s), %s" % [Rally.alive_apps().size(), Rally.source_name, drawn]
	if rest0 or rest1:
		drawn += ", rested %s" % ("at both ends" if rest0 and rest1 else "at the start only" if rest0 else "at the end only")
	print("bench: %s  fps=%d (held %.1f)  cpu=%.1f%% of one core  over %.0fs  %s" % [
		_label, _fps, frames / wall, (cpu1 - cpu0) / wall * 100.0, wall, drawn])
	get_tree().quit(0)


## This process's CPU time so far. On Linux from /proc (utime + stime, in
## clock ticks of 1/100 s): procps' ps prints whole seconds, a twentieth of
## a 20 s run. Elsewhere from ps (minutes:seconds.hundredths on macOS).
static func _cpu_seconds() -> float:
	# Through cat: Godot reads a /proc file as empty, its size being 0.
	var got := []
	var stat := ""
	if FileAccess.file_exists("/proc/self/stat") and OS.execute("/bin/cat", ["/proc/%d/stat" % OS.get_process_id()], got) == 0 and not got.is_empty():
		stat = str(got[0])
	if not stat.is_empty():
		# Fields after the command's closing paren; utime and stime are the
		# 14th and 15th of the whole line, the 12th and 13th after it.
		var rest := stat.substr(stat.rfind(")") + 2).split(" ")
		return (float(rest[11]) + float(rest[12])) / 100.0
	var out := []
	OS.execute("/bin/ps", ["-o", "time=", "-p", str(OS.get_process_id())], out)
	if out.is_empty():
		return 0.0
	var parts := str(out[0]).strip_edges().split(":")
	var s := 0.0
	for p in parts:
		s = s * 60.0 + float(p)
	return s
