extends Node
## The first voyage's dry run (YGG-36, docs/rally-bridge/05-first-voyage.md):
## plays the scripted voyage_day through the whole cockpit, in real time, in
## a window, and keeps a still a few seconds after each change of movement
## (gear, rest, moored), plus the cruise with four teams and with one. Once
## moored it opens the day again, the next morning: the departure from the
## berth, with the destination's plate (YGG-35). Stills
## and a log go to screenshots/first-voyage/. Josh's prefs are neither read
## nor written.
##   godot --path game res://tools/voyage_shots.tscn -- --rally-scripted voyage_day --rest-after=15

const NEXT_DAY := 155.0
const END := 190.0
const SETTLE := 3.0
const FIXED := {30.0: "cruise, four teams", 85.0: "cruise, one team"}

var _main: Node
var _drive: Node
var _voyage: Node
var _t := 0.0
var _last := ""
var _due: Array = []        # [at, label]
var _shots: Array = []      # [name, Image]
var _log: PackedStringArray = []
var _next_day := false


func _ready() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	_main.persist = false
	add_child(_main)
	var bridge: Node = _main.get_node("Void").bridge
	_drive = bridge.get_parent().get_node("Drive")
	_voyage = bridge.get_parent().get_node("Voyage")
	for at in FIXED:
		_due.append([at, FIXED[at]])


func _state() -> String:
	var s: String = _drive.gear_name()
	if _voyage.resting():
		s += " (rest)"
	if _voyage.moored():
		s += " (moored)"
	return s


func _process(dt: float) -> void:
	_t += dt
	var now := _state()
	if now != _last:
		_log.append("%6.1f s  %s  crew %d" % [_t, now, Rally.running_count()])
		_due.append([_t + SETTLE, now])
		_last = now
	for d in _due.duplicate():
		if _t >= d[0]:
			_due.erase(d)
			_snap(d[1])
	if _t >= NEXT_DAY and not _next_day:
		_next_day = true
		_log.append("%6.1f s  the next morning: voyage_day again" % _t)
		Rally.use_synthetic("voyage_day")
	if _t >= END:
		set_process(false)
		_finish()


func _snap(label: String) -> void:
	await RenderingServer.frame_post_draw
	var name := "%03d-%s" % [int(_t), label.to_lower().replace(" ", "-").replace("(", "").replace(")", "").replace(",", "")]
	_shots.append([name, get_viewport().get_texture().get_image()])
	_log.append("%6.1f s  still %s.png  crew %d  rest %s" % [_t, name, Rally.running_count(), _voyage.resting()])


func _finish() -> void:
	var dir := ProjectSettings.globalize_path("res://../screenshots/first-voyage")
	DirAccess.make_dir_recursive_absolute(dir)
	var hdr: bool = ProjectSettings.get_setting("rendering/viewport/hdr_2d", false)
	for s in _shots:
		var img: Image = s[1]
		if hdr:
			# Linear light to sRGB per pixel, after the run so its clock isn't held up.
			for y in img.get_height():
				for x in img.get_width():
					img.set_pixel(x, y, img.get_pixel(x, y).linear_to_srgb())
		img.save_png("%s/%s.png" % [dir, s[0]])
	var f := FileAccess.open("%s/log.txt" % dir, FileAccess.WRITE)
	f.store_string("\n".join(_log) + "\n")
	f.close()
	print("voyage_shots: %d stills in %s" % [_shots.size(), dir])
	print("\n".join(_log))
	get_tree().quit(0)
