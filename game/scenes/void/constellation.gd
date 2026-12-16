extends Node2D
## Leg 2, why (docs/rally-bridge/06-why-and-how-hard.md): a SKETCH (YGG-67),
## not yet wired into the cockpit. The voyage's legs are waypoints, faint
## stars above the crown, each a small glyph; each working branch draws a
## hairline thread up to the leg its story serves. Which teams serve which
## goal, and which leg has nobody on it, read without a word.
##
## No exposition: a star says its leg's state by light alone (passed: a
## spent ring; the leg in hand: a lit glyph with a glow; ahead: a faint
## glyph), and a leg nobody serves is an empty socket. Words come only on
## demand: `hover_leg` shows the one line a hover would.
##
## The tree's child, drawn in its coordinates, so threads leave the real
## buds. Inputs are explicit until the RAL leg tag lands (jade-blenny):
##   legs      [{id, title, state: "done" | "now" | "ahead"}], voyage order
##   team_leg  team name -> leg id; a team with no leg draws no thread
## Three variants, for Josh to choose from:
##   "arc"       a shallow arc of waypoints over the crown, voyage order left to right
##   "meridian"  the waypoints stacked along the heading, straight up the
##               trunk's axis, receding into the distance; threads converge
##               on the axis like a mast's shrouds
##   "orbit"     a tilted ring of waypoints in the crown's own perspective,
##               the leg in hand at the front; straight threads, each
##               carrying a mote while its team works

const GLYPH_SCALE := 1.7
const THREAD_ALPHA := 0.32
const MOTE_PERIOD := 3.5      # seconds for a mote to climb a thread
const SEGMENTS := 24
const TILT := 0.8           # the orbit leans its back up, so the ring reads as one

var tree: Node2D
var variant := "arc"
var legs: Array = []
var team_leg: Dictionary = {}
## The leg whose one line shows, as a hover would; "" for none.
var hover_leg := ""

var _t := 0.0
var _glyph_cache: Dictionary = {}
var _font: Font


func _ready() -> void:
	_font = Palette.FONT


func _process(dt: float) -> void:
	_t += dt
	queue_redraw()   # a sketch: the real one redraws on change, motes on their own node


func _draw() -> void:
	if tree == null or legs.is_empty():
		return
	var laid: Array = tree._laid
	if laid.is_empty():
		return
	var top := INF
	var lo := INF
	var hi := -INF
	for entry in laid:
		var tip: Vector2 = entry[4][-1]
		for p in [tip] + Array(tree._twig_ends(entry)):
			top = minf(top, p.y)
			lo = minf(lo, p.x)
			hi = maxf(hi, p.x)
	var cx: float = tree._os.x
	var stars := _place(top, cx, hi - lo)
	if variant == "orbit":
		_orbit_path(stars)
	# Threads first, under the stars.
	var served := {}
	for entry in laid:
		var app = entry[2]
		var leg := str(team_leg.get(_team(app), ""))
		if leg == "" or not stars.has(leg) or entry[1].life < 0.5:
			continue
		served[leg] = int(served.get(leg, 0)) + 1
		_thread(entry, stars[leg])
	for leg in legs:
		_star(leg, stars[leg["id"]], int(served.get(leg["id"], 0)))
	if hover_leg != "" and stars.has(hover_leg):
		_hover_line(hover_leg, stars[hover_leg])


func _team(app) -> String:
	var n = app.get("name")
	return str(n) if n != null and str(n) != "" else str(app.id)


## Each leg's place: {"at": Vector2, "k": scale, "p3": Vector3 or null}.
func _place(top: float, cx: float, span: float) -> Dictionary:
	var out := {}
	var n := legs.size()
	var now := 0
	for i in n:
		if legs[i]["state"] == "now":
			now = i
	match variant:
		"meridian":
			# Passed legs lowest, nearest the crown; ahead ones recede upward.
			var y := top - 40.0
			for i in n:
				if i == now:
					y -= 30.0
				elif i > now:
					y -= 84.0 * pow(0.78, float(i - now - 1))
				out[legs[i]["id"]] = {"at": Vector2(cx, y), "k": pow(0.84, float(maxi(0, i - now)))}
				if i < now:
					y -= 30.0
		"orbit":
			var R := clampf(span * 0.62, 220.0, 360.0)
			var H: float = (tree._os.y - top) + 70.0 + TILT * R
			var step := TAU / float(maxi(n, 6))
			for i in n:
				var a := PI / 2.0 - float(i - now) * step
				var p3 := Vector3(R * cos(a), H - TILT * R * sin(a), R * sin(a))
				out[legs[i]["id"]] = {"at": tree._project(p3), "k": tree._scale(p3), "p3": p3}
		_:
			var W := clampf(span * 1.15, 420.0, 760.0)
			for i in n:
				var u := (float(i) / float(maxi(1, n - 1))) - 0.5 if n > 1 else 0.0
				var x := cx + W * u
				var y := top - 64.0 - 70.0 * (1.0 - 4.0 * u * u)
				out[legs[i]["id"]] = {"at": Vector2(x, y), "k": 1.0}
	return out


## The orbit's own path, barely there: dots around the ring the legs ride.
func _orbit_path(stars: Dictionary) -> void:
	var p3: Vector3 = stars[legs[0]["id"]]["p3"]
	var R := Vector2(p3.x, p3.z).length()
	var H := p3.y + TILT * p3.z
	for i in 72:
		var a := TAU * float(i) / 72.0
		var q := Vector3(R * cos(a), H - TILT * R * sin(a), R * sin(a))
		draw_circle(tree._project(q), 0.8, Palette.dim(Palette.color("light"), 0.10 + 0.08 * sin(a)))


func _thread(entry: Array, star: Dictionary) -> void:
	var app = entry[2]
	var tip: Vector2 = entry[4][-1]
	var near: float = entry[5]
	var working: bool = tree._bud(app) and not tree._dim(app)
	var col := Palette.color("core") if working else Palette.color("light")
	var alpha: float = THREAD_ALPHA * lerpf(0.6, 1.0, near) * (1.0 if working else 0.45) * entry[1].life
	var pts := PackedVector2Array()
	var end: Vector2 = star["at"]
	if variant == "orbit":
		var tip3: Vector3 = entry[3][-1]
		var p3: Vector3 = star["p3"]
		for s in SEGMENTS + 1:
			pts.append(tree._project(tip3.lerp(p3, float(s) / SEGMENTS)))
	else:
		var ctrl := Vector2(lerpf(tip.x, end.x, 0.15), lerpf(tip.y, end.y, 0.7))
		if variant == "meridian":
			ctrl = Vector2(lerpf(tip.x, end.x, 0.3), lerpf(tip.y, end.y, 0.85))
		for s in SEGMENTS + 1:
			var f := float(s) / SEGMENTS
			pts.append(tip.lerp(ctrl, f).lerp(ctrl.lerp(end, f), f))
	# Fade toward the star, so many threads meet softly, not as a knot.
	var cols := PackedColorArray()
	for s in pts.size():
		var f := float(s) / float(pts.size() - 1)
		cols.append(Palette.dim(col, alpha * (1.0 - 0.55 * f)))
	draw_polyline_colors(pts, cols, 1.0, true)
	if working and variant == "orbit":
		var f := fmod(_t / MOTE_PERIOD + float(abs(hash(_team(app))) % 97) / 97.0, 1.0)
		var at := pts[int(f * (pts.size() - 1))]
		draw_circle(at, 1.6, Palette.dim(Palette.color("core"), 0.6 * sin(PI * f)))


func _star(leg: Dictionary, star: Dictionary, served: int) -> void:
	var at: Vector2 = star["at"]
	var k: float = star["k"]
	var light := Palette.color("light")
	var gold := Palette.color("core")
	var frame := Palette.color("frame")
	var glyph := _glyph(str(leg["id"]))
	var tw := 0.85 + 0.15 * sin(_t * 1.3 + float(abs(hash(leg["id"])) % 11))
	match str(leg["state"]):
		"done":
			draw_arc(at, 7.0 * k, 0.0, TAU, 32, Palette.dim(frame, 0.35), 1.0, true)
			_draw_glyph(at, glyph, GLYPH_SCALE * 0.8 * k, Palette.dim(light, 0.18))
		"now":
			if tree._bloom != null:
				var r := (26.0 + 6.0 * float(mini(served, 4))) * k
				draw_texture_rect(tree._bloom, Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), false, Palette.dim(gold, 0.22 * tw))
			var s := 11.0 * k * tw
			draw_line(at - Vector2(0, s * 1.5), at + Vector2(0, s * 1.5), Palette.dim(gold, 0.35), 1.0, true)
			draw_line(at - Vector2(s, 0), at + Vector2(s, 0), Palette.dim(gold, 0.25), 1.0, true)
			_draw_glyph(at, glyph, GLYPH_SCALE * 1.15 * k, Palette.dim(Palette.emit(gold, 0.4), 0.9))
		_:
			_draw_glyph(at, glyph, GLYPH_SCALE * k, Palette.dim(light, (0.3 + 0.08 * float(mini(served, 3))) * tw))
	if served == 0 and leg["state"] != "done":
		# Nobody on it: an empty socket, a broken ring.
		for q in 4:
			var a0 := q * PI / 2.0 + 0.25
			draw_arc(at, 12.0 * k, a0, a0 + PI / 2.0 - 0.5, 8, Palette.dim(light, 0.22), 1.0, true)


func _hover_line(id: String, star: Dictionary) -> void:
	var title := ""
	for leg in legs:
		if leg["id"] == id:
			title = str(leg["title"]).to_upper()
	var at: Vector2 = star["at"] + Vector2(18.0 * star["k"], 4.0)
	draw_string(_font, at, title, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Palette.dim(Palette.color("light"), 0.8))


# --- The glyphs: the rings' grammar (sigil_block.gd), one per leg, seeded by its id.

func _glyph(id: String) -> Array:
	if _glyph_cache.has(id):
		return _glyph_cache[id]
	var rng := RandomNumberGenerator.new()
	rng.seed = abs(hash("leg:" + id))
	var strokes := []
	for k in rng.randi_range(2, 4):
		match rng.randi_range(0, 6):
			0: strokes.append(["line", Vector2(0, -4), Vector2(0, 4)])
			1: strokes.append(["line", Vector2(-2.5, -4), Vector2(2.5, 4)])
			2: strokes.append(["line", Vector2(-2.5, rng.randf_range(-3, 3)), Vector2(2.5, rng.randf_range(-3, 3))])
			3: strokes.append(["dot", Vector2(rng.randf_range(-2, 2), rng.randf_range(-3.5, 3.5)), Vector2.ZERO])
			4: strokes.append(["ring", Vector2(0, rng.randf_range(-2, 2)), Vector2(1.8, 0)])
			5: strokes.append(["line", Vector2(-2.5, -4), Vector2(2.5, -4)])
			6: strokes.append(["arc", Vector2(0, rng.randf_range(-1.5, 1.5)), Vector2(2.6, rng.randf_range(0, TAU))])
	_glyph_cache[id] = strokes
	return strokes


func _draw_glyph(at: Vector2, strokes: Array, s: float, col: Color) -> void:
	for st in strokes:
		var a: Vector2 = st[1]
		var b: Vector2 = st[2]
		match st[0]:
			"line":
				draw_line(at + a * s, at + b * s, col, 1.0, true)
			"dot":
				draw_circle(at + a * s, 0.9 * s * 0.6, col)
			"ring":
				draw_arc(at + a * s, b.x * s, 0.0, TAU, 16, col, 1.0, true)
			"arc":
				draw_arc(at + a * s, b.x * s, b.y, b.y + PI, 12, col, 1.0, true)
