extends Node
## Every sigil's core sits on its ring's centre (YGG-59; Josh: "the centering
## of some of the glyph cores is a little off center (chrono specifically)").
## For each SigilBlock it measures the core's ink (SigilBlock.core_ink: the
## Labels' glyphs, or what a dial says it drew) against the block's centre,
## within 1 px on each axis: out of rally mode, linked to a rally, and with
## none open. Exits 1 on any failure.
##   godot --headless --path game res://tools/core_probe.tscn
## Windowed it also keeps a still of each disc, a hairline cross on the
## ring's centre, in screenshots/cores/<label>-<block>.png (`-- --label X`),
## and checks a Label core (the chrono, the NERViewer dock) from the pixels
## too: the drawn core's box against the drawn rings' box, within 1 px, so
## the ink model isn't marking its own work (see _pixels). A block past the
## screen's edge (the NERViewer dock at the right) is measured on what shows,
## so it's checked by the model only.
## The dials' cores are only drawn in rally mode.

const TOLERANCE := 1.0

var _fails := 0
var _checks := 0
var _label := "after"
var _headless := false
var _main: Node


func _ready() -> void:
	OS.low_processor_usage_mode = false
	var args := OS.get_cmdline_user_args()
	var at := args.find("--label")
	if at >= 0 and at + 1 < args.size():
		_label = args[at + 1]
	_headless = DisplayServer.get_name() == "headless"
	_main = load("res://scenes/main.tscn").instantiate()
	_main.persist = false
	add_child(_main)
	await _frames(12)
	await _measure("plain", ["chrono", "nerviewer"])

	var src := Rally.use_synthetic("calm")
	src.seek(10.0)
	await _frames(40)   # the rally blocks fade out of the stow
	await _measure("rally", ["chrono", "nerviewer", "watchman", "lamplighter"])

	src = Rally.use_synthetic("voyage")
	src.seek(2.0)
	await _frames(12)
	await _measure("none-open", ["chrono"])

	Rally.stop()
	print("core_probe: %d checks, %d failed" % [_checks, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


func _measure(state: String, titles: Array) -> void:
	for b in _blocks():
		if not b.title in titles:
			continue
		var centre: Vector2 = b.size * 0.5
		var ink: Rect2 = b.core_ink() if b.has_method("core_ink") else Rect2()
		var off := ink.get_center() - centre
		_check(ink.has_area(), "%s %s: a core to measure" % [state, b.title])
		if ink.has_area():
			_check(absf(off.x) <= TOLERANCE and absf(off.y) <= TOLERANCE,
				"%s %s: the core's ink centred within %.0f px (off by %.2f, %.2f)" % [state, b.title, TOLERANCE, off.x, off.y])
		if not _headless:
			await _still(b, "%s-%s-%s" % [_label, state, b.title])
			if b.title == "chrono" or (b.title == "nerviewer" and Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size).encloses(_screen_rect(b).grow(16.0))):
				await _pixels(b, "%s %s" % [state, b.title])


func _blocks() -> Array:
	var out := []
	for b in _main.get_node("Hull").get_children():
		if b is SigilBlock and b.visible:
			out.append(b)
	return out


## The disc as drawn, cropped about its drawn rings' centre, with a hairline
## cross through that centre.
func _still(b: SigilBlock, name: String) -> void:
	var rings := await _drawn(b, b.get_node("Rings"))
	if not rings.has_area():
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var crop := Rect2i(Vector2i((rings.get_center() - b.size * 0.5).round()), Vector2i(b.size))
	img = img.get_region(crop.intersection(Rect2i(Vector2i.ZERO, img.get_size())))
	img.convert(Image.FORMAT_RGBA8)
	var hdr: bool = ProjectSettings.get_setting("rendering/viewport/hdr_2d", false)
	if hdr:
		for y in img.get_height():
			for x in img.get_width():
				img.set_pixel(x, y, img.get_pixel(x, y).linear_to_srgb())
	var c := Vector2i((rings.get_center() - Vector2(crop.position)).floor())
	var cross := Color(1.0, 0.25, 0.25, 0.9)
	for i in img.get_width():
		img.set_pixel(i, c.y, img.get_pixel(i, c.y).lerp(cross, 0.5))
	for j in img.get_height():
		img.set_pixel(c.x, j, img.get_pixel(c.x, j).lerp(cross, 0.5))
	var dir := ProjectSettings.globalize_path("res://../screenshots/cores")
	DirAccess.make_dir_recursive_absolute(dir)
	img.save_png("%s/%s.png" % [dir, name])


## The core against its rings from the pixels alone, so the ink model isn't
## marking its own work: the tree paused so nothing moves, and for each of
## the content and the rings a frame with it and one without; the box of
## what differs is its drawn extent. The rings are drawn about the block's
## centre, so their box's centre is where the core belongs.
func _pixels(b: SigilBlock, what: String) -> void:
	var core := await _drawn(b, b.content)
	var rings := await _drawn(b, b.get_node("Rings"))
	_check(core.has_area() and rings.has_area(), "%s: the core and the rings in the pixels" % what)
	if not (core.has_area() and rings.has_area()):
		return
	var off := core.get_center() - rings.get_center()
	_check(absf(off.x) <= TOLERANCE and absf(off.y) <= TOLERANCE,
		"%s: the drawn core centred on the drawn rings within %.0f px (off by %.1f, %.1f)" % [what, TOLERANCE, off.x, off.y])


## The box, in viewport pixels, of what `node` adds to the frame near `b`.
func _drawn(b: SigilBlock, node: CanvasItem) -> Rect2:
	get_tree().paused = true
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var with_it := get_viewport().get_texture().get_image()
	node.visible = false
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var without := get_viewport().get_texture().get_image()
	node.visible = true
	get_tree().paused = false
	var rect := Rect2i(_screen_rect(b).grow(16.0)).intersection(Rect2i(Vector2i.ZERO, with_it.get_size()))
	var lo := Vector2i(1 << 20, 1 << 20)
	var hi := Vector2i(-1, -1)
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var a := with_it.get_pixel(x, y)
			var c := without.get_pixel(x, y)
			if absf(a.r - c.r) + absf(a.g - c.g) + absf(a.b - c.b) > 0.02:
				lo = Vector2i(mini(lo.x, x), mini(lo.y, y))
				hi = Vector2i(maxi(hi.x, x), maxi(hi.y, y))
	if hi.x < 0:
		return Rect2()
	return Rect2(Vector2(lo), Vector2(hi - lo + Vector2i.ONE))


## The block where the viewport draws it: its canvas transform included,
## which get_global_rect leaves out.
func _screen_rect(b: SigilBlock) -> Rect2:
	return b.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, b.size)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame
