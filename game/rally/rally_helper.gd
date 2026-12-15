class_name HelperRallySource
extends RallySource
## The live rally: spawns helper/yggrally.py (installed as bin/yggrally by
## helper/build.sh) and reads its JSON lines on a thread, as Workspace reads
## yggapps. The helper is the only thing that touches the network; this
## node touches only its pipe.
##
## A helper that exits is reported as failed (Rally ghosts the teams) and
## respawned, 2 s apart and doubling, RESPAWN_TRIES times in a row; one that
## has run RESPAWN_SETTLED seconds has earned a fresh count. A helper that
## is missing fails once and is not retried. A respawned helper is given
## `--after <the last head seen>`, so what the gap hid arrives as one
## backlog line (YGG-13), never as a burst of events.

const HELPER := "res://bin/yggrally"
const RESPAWN_TRIES := 5
const RESPAWN_SETTLED := 60.0

var interval := 30
var probe := 10
## Extra arguments for the helper, such as ["--lamplighter", path].
var extra_args: PackedStringArray = []

var _proc: Dictionary = {}
var _thread: Thread
var _running := false
var _stopped := true
var _respawns := 0
var _spawned_at := 0.0
var _head := -1             # the newest record seq any line carried
## The arguments the helper was last started with (the probe reads them).
var last_args: PackedStringArray = []


func source_name() -> String:
	return "yggrally"


## Beside the executable in an exported app, else the project's bin/.
static func helper_path() -> String:
	var beside_exe := OS.get_executable_path().get_base_dir().path_join("yggrally")
	if FileAccess.file_exists(beside_exe):
		return beside_exe
	return ProjectSettings.globalize_path(HELPER)


func start() -> void:
	_stopped = false
	var path := helper_path()
	if not FileAccess.file_exists(path):
		failed.emit("the rally helper is missing at %s; run helper/build.sh" % path)
		return
	var args := PackedStringArray(["--interval", str(interval), "--probe", str(probe)])
	args.append_array(extra_args)
	if _head >= 0:
		args.append_array(["--after", str(_head)])
	last_args = args
	_proc = OS.execute_with_pipe(path, args)
	if _proc.is_empty():
		failed.emit("the rally helper could not be started")
		return
	_running = true
	_spawned_at = Time.get_ticks_msec() / 1000.0
	_thread = Thread.new()
	_thread.start(_read_loop)


func _read_loop() -> void:
	var pipe: FileAccess = _proc["stdio"]
	while _running and pipe.is_open():
		var text := pipe.get_line()
		if text.is_empty():
			# A pipe's end is never eof_reached() in Godot 4.7: get_line()
			# returns "" and get_error() goes to ERR_FILE_CANT_READ.
			if pipe.eof_reached() or pipe.get_error() != OK:
				break
			OS.delay_msec(10)
			continue
		_on_line.call_deferred(text)
	_on_closed.call_deferred()


func _on_line(text: String) -> void:
	if _stopped:
		return
	var d = JSON.parse_string(text)
	if d is Dictionary:
		if Time.get_ticks_msec() / 1000.0 - _spawned_at >= RESPAWN_SETTLED:
			_respawns = 0
		_note_head(d)
		line.emit(d)


func _note_head(d: Dictionary) -> void:
	var ledger = d.get("ledger")
	if ledger is Dictionary:
		_head = maxi(_head, int(ledger.get("head", -1)))
	for r in d.get("records", []):
		if r is Dictionary:
			_head = maxi(_head, int(r.get("seq", -1)))
	if d.has("to"):
		_head = maxi(_head, int(d["to"]))


func _on_closed() -> void:
	if _stopped or not _running:
		return
	_drop_pipe()
	if _respawns >= RESPAWN_TRIES:
		failed.emit("the rally helper exited; gave up after %d restarts" % _respawns)
		return
	var wait := 2.0 * pow(2.0, _respawns)
	_respawns += 1
	failed.emit("the rally helper exited; restarting it in %d s" % int(wait))
	get_tree().create_timer(wait).timeout.connect(func() -> void:
		if not _stopped and not _running:
			start())


## Close a pipe whose helper has already gone and join its reader.
func _drop_pipe() -> void:
	_running = false
	if _proc.has("stdio"):
		_proc["stdio"].close()
	if _thread and _thread.is_started():
		_thread.wait_to_finish()
	_proc = {}


## Order matters: kill (unblocks a blocking read), close, then join.
func stop() -> void:
	_stopped = true
	_running = false
	if _proc.has("pid"):
		OS.kill(_proc["pid"])
	if _proc.has("stdio"):
		_proc["stdio"].close()
	if _thread and _thread.is_started():
		_thread.wait_to_finish()
	_proc = {}


func _exit_tree() -> void:
	stop()
