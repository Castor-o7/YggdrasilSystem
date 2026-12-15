extends Node
## Rally mode (YGG-9): the toggle's source swap on T's fade, and what the
## prefs keep. Drives main.gd directly with persist off, so neither Josh's
## prefs nor the desk are touched; the prefs are read and written through
## a ConfigFile of its own. Prints each check and exits 1 on any failure.
## Run: godot --headless --path game res://tools/rally_mode_probe.tscn

var _failed := 0
var _checks := 0


func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.persist = false
	add_child(main)
	var tree: Node2D = main.tree
	_check("starts on the workspace, out of rally mode", tree.source == Workspace and not main.rally)
	_check("Rally is inert out of rally mode", Rally.source() == null)

	# R on a synthetic rally: the source swaps only at the bottom of the fade.
	main._rally_scenario = "calm"
	main.set_rally(true)
	_check("R starts the rally", Rally.source() != null)
	_step(main, 4)
	_check("mid-fade the tree still draws the workspace", tree.source == Workspace and main._tree_alpha > 0.0)
	_step(main, 6)
	_check("at the bottom of the fade it draws the rally", tree.source == Rally)
	Rally.source().seek(20.0)
	_step(main, 40)
	_check("and fades back in with the teams", main._tree_alpha == 1.0 and tree._branches.size() >= 4)
	main.set_rally(false)
	_check("R off stops the rally", Rally.source() == null)
	_step(main, 20)
	_check("and the workspace is back, the teams forgotten", tree.source == Workspace and not tree._branches.has("deft-pelican"))
	# Stowed: the source changes once the stow fade is done, with no fade back.
	main.set_tree(false)
	main.set_rally(true)
	_step(main, 10)
	_check("a stowed tree swaps and stays stowed", tree.source == Rally and main._tree_alpha == 0.0)
	main.set_rally(false)
	main.set_tree(true)
	_step(main, 10)

	# The prefs keep what R set, never what the args asked.
	var other: Node = load("res://scenes/main.tscn").instantiate()
	other.persist = false
	add_child(other)
	other._rally_args(PackedStringArray(["--rally-scripted", "calm"]))
	_check("--rally-scripted turns rally mode on", other.rally and other._rally_scenario == "calm")
	other.set_tree(false)   # any save: T, H, C, ...
	var cfg := ConfigFile.new()
	other._write_rally(cfg)
	_check("a save after --rally writes rally off", cfg.get_value("look", "rally") == false)
	var fresh: Node = load("res://scenes/main.tscn").instantiate()
	fresh.persist = false
	add_child(fresh)
	fresh._read_rally(cfg)
	_check("so the next plain launch is out of rally mode", not fresh.rally)
	other._rally_args(PackedStringArray(["--rally"]))
	_check("--rally turns rally mode on", other.rally)
	other.set_rally(false)
	other.set_rally(true)
	other._write_rally(cfg)
	_check("R writes rally on", cfg.get_value("look", "rally") == true)
	fresh._read_rally(cfg)
	_check("and the next launch reads it", fresh.rally)
	fresh.set_rally(false)
	fresh._write_rally(cfg)
	_check("R off writes it off", cfg.get_value("look", "rally") == false)

	Rally.stop()
	print("rally_mode_probe: %d checks, %d failed" % [_checks, _failed])
	get_tree().quit(1 if _failed > 0 else 0)


func _step(main: Node, n: int) -> void:
	for i in n:
		main._swap_tree(0.1)
		main.tree.modulate.a = main._tree_alpha
		main.tree._sync(0.1)


func _check(what: String, ok: bool) -> void:
	_checks += 1
	if not ok:
		_failed += 1
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
