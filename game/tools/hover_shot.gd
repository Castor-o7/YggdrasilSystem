extends SceneTree
## A still of the YGG-72 hover line on the synthetic calm rally, and one
## without it, to docs/stills/YGG-72/. The pointer is set (tree.pointer),
## not moved: Wayland won't warp it. Josh's prefs are never written; run it
## off his display with a scratch XDG_DATA_HOME, in a virtual KWin:
##   godot --display-driver wayland --path game --resolution 1440x900 \
##     -s res://tools/hover_shot.gd -- --rally-scripted calm
var _main: Node
var _t := 0.0
var _phase := 0

func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	_main.persist = false
	root.add_child(_main)

func _process(dt: float) -> bool:
	_t += dt
	var tree = _main.tree
	if _phase == 0 and _t > 24.0:
		_shot("no_hover.png")  # cropped with hover.png into strip.png
		for entry in tree._laid:
			if entry[2].id == "steely-ridge":
				var pts: PackedVector2Array = entry[4]
				tree.pointer = pts[pts.size() * 2 / 3]
		_phase = 1
	elif _phase == 1 and _t > 26.0:
		_shot("hover.png")
		print("hover: ", tree._hover_text, " at ", tree._hover_at, " k ", tree._hover_k)
		_phase = 2
		quit(0)
	return false

func _shot(name: String) -> void:
	var path := ProjectSettings.globalize_path("res://").path_join("../docs/stills/YGG-72").simplify_path().path_join(name)
	root.get_viewport().get_texture().get_image().save_png(path)
	print("shot ", path)
