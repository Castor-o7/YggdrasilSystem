extends Node
## Zen's KWin borders scripts (YGG-55): which windows they take the frame
## off and give it back to. Reads the scripts as desk.gd writes them,
## never against KWin: nothing is loaded, no window is touched. The real-window test is a nested
## `kwin_wayland --virtual` (see YGG-55's submission).
## Run: godot --headless --path game res://tools/zen_borders_probe.tscn

const DESK := preload("res://scripts/desk.gd")

var _checks := 0
var _failed := 0


func _ready() -> void:
	var on: String = DESK.BORDERS_JS
	var off: String = DESK.CLOTHE_JS % (DESK.BORDERS_PLUGIN + "_off")
	_check("zen and its undo match the same windows", on.contains(DESK.FRAMED_JS) and off.contains(DESK.FRAMED_JS))
	_check("Konsole is still matched", DESK.FRAMED_JS.contains("\"org.kde.konsole\"") and DESK.FRAMED_JS.contains("\"konsole\""))
	_check("the viewer by its RAL-211 class", DESK.FRAMED_JS.contains("cls == \"local.rally.view\""))
	_check("today's viewer by class or instance rally, titled Rally",
		DESK.FRAMED_JS.contains("(cls == \"rally\" || inst == \"rally\") && String(w.caption).indexOf(\"Rally\") == 0"))
	_check("classes are read lowercased (KWin gives \"Rally\")", DESK.FRAMED_JS.contains("String(w.resourceClass).toLowerCase()"))
	_check("a title that comes late is matched again", on.contains("captionChanged.connect"))
	_check("only normal windows", DESK.FRAMED_JS.contains("if (!w.normalWindow) return false;"))
	_check("the undo puts frames back and unloads itself", off.contains("w.noBorder = false") and off.contains("\"%s_off\"" % DESK.BORDERS_PLUGIN))
	print("zen_borders_probe: %d checks, %d failed" % [_checks, _failed])
	get_tree().quit(1 if _failed > 0 else 0)


func _check(what: String, ok: bool) -> void:
	_checks += 1
	if not ok:
		_failed += 1
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
