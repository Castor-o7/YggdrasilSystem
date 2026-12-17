extends Node
## The trunk's service label (YGG-76). Josh: the trunk's MARSHAL read as
## another team's, beside the marshal team's own node. On the live helper
## (read-only, as the cockpit runs it): the trunk's name is said as a
## service, smaller than any team's, and never as a team's bare name.
## Windowed it keeps a still of the trunk in screenshots/trunk/: plain.png
## around the node and plain_wide.png across the bottom of the window.
##   godot --headless --path game res://tools/trunk_label_probe.tscn
## Exits 1 on any failure.

const TREE := preload("res://scenes/void/tree.gd")

var _fails := 0
var _checks := 0
var _main: Node


func _ready() -> void:
	OS.low_processor_usage_mode = false
	_main = load("res://scenes/main.tscn").instantiate()
	_main.persist = false
	add_child(_main)
	var tree: Node2D = _main.tree
	_check(TREE.ROOT_SIZE < TREE.LABEL_SIZE, "the service's name is smaller than a team's (%d < %d)" % [TREE.ROOT_SIZE, TREE.LABEL_SIZE])
	_main.set_rally(true)        # rally mode on the live helper, as R does (persist is off)
	var waited := 0.0
	while (Rally.state.get("teams", []) as Array).is_empty() and waited < 60.0:
		await get_tree().create_timer(0.25).timeout
		waited += 0.25
	waited = 0.0
	while not tree._rally and waited < 30.0:            # the swap waits for the tree to fade out
		await get_tree().create_timer(0.25).timeout
		waited += 0.25
	_check(tree._rally, "the tree is in rally mode")
	if DisplayServer.get_name() != "headless":
		await get_tree().create_timer(10.0).timeout     # the branches growing in
	var names := PackedStringArray()
	for team in Rally.state.get("teams", []):
		names.append(str(team.get("name", "")).to_upper())
	print("  live teams: %s" % ", ".join(names))
	var said: String = TREE.root_text()
	_check(said == "marshal service", "the trunk says %s" % said)
	_check(not names.has(said.to_upper()) and said.to_upper() != TREE.ROOT_NAME,
		"the trunk's name isn't a team's bare name")
	await _still(tree, "plain")
	Rally.stop()
	print("trunk_label_probe: %d checks, %d failed" % [_checks, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


func _still(tree: Node2D, name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	for i in 20:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var dir := ProjectSettings.globalize_path("res://../screenshots/trunk")
	DirAccess.make_dir_recursive_absolute(dir)
	var os: Vector2 = tree.get_global_transform_with_canvas() * tree._os
	var w := img.get_width()
	var h := img.get_height()
	var x0 := clampi(int(os.x) - 360, 0, w - 720)
	var y0 := clampi(int(os.y) - 380, 0, h - 440)
	img.get_region(Rect2i(x0, y0, 720, 440)).save_png("%s/%s.png" % [dir, name])
	img.get_region(Rect2i(0, h - 520, w, 520)).save_png("%s/%s_wide.png" % [dir, name])


func _check(ok: bool, what: String) -> void:
	_checks += 1
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1
