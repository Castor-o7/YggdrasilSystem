class_name Ink
## Where text's ink falls, from the font's own glyph bounds (YGG-59), so a
## sigil's core can sit on its ring's centre by what's drawn, not by the line
## box. A line box carries the descender's room and the advance's side
## bearings, so text centred by it sits a pixel or more off, and a container
## wider than its square grows to one side. Measured headless too: FreeType
## renders the glyphs on the CPU.

static var _cache := {}


## The ink of `text` at `size`, relative to its baseline origin (x 0 at the
## pen's start, y 0 on the baseline, up negative). Empty for blank text.
static func bounds(font: Font, text: String, size: int) -> Rect2:
	var key := "%d|%d|%s" % [font.get_instance_id(), size, text]
	if _cache.has(key):
		return _cache[key]
	var ts := TextServerManager.get_primary_interface()
	var line := TextLine.new()
	line.add_string(text, font, size)
	var x := 0.0
	var box := Rect2()
	var first := true
	for g in ts.shaped_text_get_glyphs(line.get_rid()):
		var frid: RID = g["font_rid"]
		var idx: int = g["index"]
		var at := Vector2i(size, 0)
		if frid.is_valid():
			ts.font_render_glyph(frid, at, idx)
			var sz: Vector2 = ts.font_get_glyph_size(frid, at, idx)
			if sz.x > 0.0 and sz.y > 0.0:
				var glyph := Rect2(Vector2(x, 0.0) + g["offset"] + ts.font_get_glyph_offset(frid, at, idx), sz)
				box = glyph if first else box.merge(glyph)
				first = false
		x += float(g["advance"]) * int(g.get("repeat", 1))
	if _cache.size() > 512:
		_cache.clear()
	_cache[key] = box
	return box


## The baseline origin that puts the ink of `text` centred on `at`.
static func centred(font: Font, text: String, size: int, at: Vector2) -> Vector2:
	var box := bounds(font, text, size)
	if not box.has_area():
		return at
	return at - box.get_center()


## A Label's ink in `to`'s coordinates: each line as the Label lays it out
## (centred across its width, lines down from its top or centred in its
## height by its vertical alignment), from the glyphs. Empty when hidden or
## blank.
static func label_box(label: Label, to: CanvasItem) -> Rect2:
	if not label.is_visible_in_tree() or label.text.strip_edges().is_empty():
		return Rect2()
	var font := label.get_theme_font("font")
	var size := label.get_theme_font_size("font_size")
	var spacing := float(label.get_theme_constant("line_spacing"))
	var lines := label.text.split("\n")
	var step := font.get_height(size) + spacing
	var total := step * lines.size() - spacing
	var top := 0.0
	match label.vertical_alignment:
		VERTICAL_ALIGNMENT_CENTER:
			top = (label.size.y - total) * 0.5
		VERTICAL_ALIGNMENT_BOTTOM:
			top = label.size.y - total
	var into := to.get_global_transform().affine_inverse() * label.get_global_transform()
	var out := Rect2()
	var first := true
	for i in lines.size():
		var line: String = lines[i]
		var ink := bounds(font, line, size)
		if not ink.has_area():
			continue
		var w := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var x := 0.0
		match label.horizontal_alignment:
			HORIZONTAL_ALIGNMENT_CENTER:
				x = (label.size.x - w) * 0.5
			HORIZONTAL_ALIGNMENT_RIGHT:
				x = label.size.x - w
		var origin := Vector2(x, top + step * i + font.get_ascent(size))
		var r := into * Rect2(origin + ink.position, ink.size)
		out = r if first else out.merge(r)
		first = false
	return out
