extends Node
## desk.gd's _kwin_run against KWin's script-ID collision (YGG-41), with
## throwaway scripts only: probes e and f are loaded, e is unloaded out of
## order, so the next load is handed f's id. _kwin_run must then run its
## own script d and leave f alone. Each probe unloads itself when it runs,
## so "still loaded" means "never ran". Needs KWin (Plasma 6); elsewhere it
## says so and passes. Never calls Scripting.start(), never runs a path
## that is not a probe's. helper/kwin_id_check.py is yggapps' twin.
##   godot --headless --path game res://tools/kwin_run_probe.tscn

const Desk := preload("res://scripts/desk.gd")
const SELF_UNLOAD := "callDBus(\"org.kde.KWin\", \"/Scripting\", \"org.kde.kwin.Scripting\", \"unloadScript\", \"%s\");\n"

var _fails := 0
var _checks := 0


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_fails += 1
	print("%s %s" % ["ok  " if ok else "FAIL", what])


func _loaded(name: String) -> bool:
	return Desk._qdbus(["org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting.isScriptLoaded", name]) == "true"


func _ready() -> void:
	# The helper's give-up reaches the band, and its first answer clears it.
	Workspace.stop()
	Workspace._on_line('{"fault": "KWin script id collision, gave up after 8"}')
	_check(Register._items.has(Workspace.FAULT_KEY), "a helper's fault line goes on the register")
	Workspace._on_line('{"kwin": "answered"}')
	_check(not Register._items.has(Workspace.FAULT_KEY), "KWin's first answer clears it")
	if OS.get_name() != "Linux" or Desk._qdbus(["org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting.isScriptLoaded", "x"]) == "":
		print("kwin_run_probe: no KWin here; the KWin checks are skipped")
		print("kwin_run_probe: %d checks, %d failed" % [_checks, _fails])
		get_tree().quit(1 if _fails > 0 else 0)
		return
	var tag := "ygg_runprobe_%d_" % OS.get_process_id()
	var e := tag + "e"
	var f := tag + "f"
	var d := tag + "d"
	var paths := {}
	for n in [e, f]:
		var p := ProjectSettings.globalize_path("user://%s.js" % n)
		var fa := FileAccess.open(p, FileAccess.WRITE)
		fa.store_string(SELF_UNLOAD % n)
		fa.close()
		paths[n] = p
	var ide := int(Desk._qdbus(["org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting.loadScript", paths[e], e]))
	var idf := int(Desk._qdbus(["org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting.loadScript", paths[f], f]))
	Desk._kwin_unload(e)
	print("e=%d f=%d, e unloaded; KWin's next id is its count, so d is likely handed f's (timing: an unload lands later)" % [ide, idf])
	var before := Desk._kwin_paths()
	_check(before.has(idf), "f's path Script%d is there before d loads" % idf)
	var ran := Desk._kwin_run(SELF_UNLOAD % d, d)
	_check(ran, "_kwin_run answered every step")
	await get_tree().create_timer(1.0).timeout
	_check(not _loaded(d), "d ran (it unloaded itself)")
	_check(_loaded(f), "f did not run (still loaded)")
	var fillers_left := 0
	for n in Desk.KWIN_TRIES:
		if _loaded("%s_filler%d" % [d, n]):
			fillers_left += 1
	_check(fillers_left == 0, "no filler of d's left loaded")
	for n in [d, e, f]:
		Desk._kwin_unload(n)
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://%s.js" % n))
	print("kwin_run_probe: %d checks, %d failed" % [_checks, _fails])
	get_tree().quit(1 if _fails > 0 else 0)
