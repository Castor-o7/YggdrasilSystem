extends Node2D
## The gate: Cowboy Bebop's astral gate as the drive's gear 6. A ring far
## ahead on the heading grows as we close on it (constant speed through
## depth, so it swells slowly and then rushes), we pass through, and the
## tunnel is rings rushing past with gold beacons and the walls' hairlines
## converging on the vanishing point. The middle stays open: down a tunnel
## the center is the far end. On any other shift the piece dissolves.
## Drawn, not shaded, in the tree's perspective.
##
## The portal (Josh, 2026-09-10): the ring holds a disc of deep blue, a
## lighter rim inside the ring and a soft halo outside it, that goes
## opaque as we close and has covered the whole frame by the pass; then
## hyperspace is washed in the same blue, easing from full to a tint and
## fading out through the return.

const CAM := 1100.0
const Z_FAR := 7000.0
const Z_PASS := 380.0
const R_GATE := 320.0
const R_TUNNEL := 300.0
const RINGS := 9
const RING_FAR := 5200.0
const RING_NEAR := 220.0
const TUNNEL_SPEED := 1400.0   # depth units per second at full transit speed
const RAYS := 12
const DISSOLVE := 1.0
const SPIN := 0.06             # radians per second the gate turns
## The portal: how much of the ring it fills, how far its halo reaches
## (as a multiple of the portal's radius), and the hyperspace wash.
const PORTAL_FRACTION := 0.94
const HALO_REACH := 1.5
const TINT_ALPHA := 0.35
const TINT_IN := 1.5           # seconds for the wash to ease from full to the tint

## The destination plate (YGG-34, M6): when a rally opens, the gate names
## where we're going for the length of its sequence. It is Eva's lettering
## on a sortie (NERViewer references/, "PROTECT NO. 666 / on MAGI-01
## ORIGINAL"): a hairline plate, a small tag above, the name in the display
## face, a sub-line under it. Kept short (Josh's rule): the rally's name is
## split at its colon, "0xC Yggdrasil: the rally bridge" giving the tag
## DESTINATION · 0xC, the title YGGDRASIL and the sub-line THE RALLY BRIDGE.
const PLATE_TITLE := 34
const PLATE_SMALL := 9
const PLATE_PAD := Vector2(22.0, 14.0)
const PLATE_CORNER := 10.0
const PLATE_MAX := 560.0         # the title shrinks to keep within this
const PLATE_IN := 1.2            # seconds to letter in at the approach's start

static var _portal_tex: GradientTexture2D

## Set by main when a rally opens in rally mode; cleared when the gate has
## dissolved, so an ordinary gate under Voyage stays unlabelled.
var destination := ""
## A scripted rally's plate says SIM, as the chrono does.
var sim := false

var _vis := 0.0
var _phase := ""
var _phase_t := 0.0
var _tunnel := 0.0
var _spin := 0.0


func _process(dt: float) -> void:
	var d = get_parent().drive
	if d == null:
		return
	var on: bool = d.gear == d.GATE
	if on:
		_phase = d.phase
		_phase_t = d.phase_t
	_vis = move_toward(_vis, 1.0 if on else 0.0, dt / DISSOLVE)
	_spin += SPIN * dt
	if _phase != "approach":
		_tunnel += TUNNEL_SPEED * dt * clampf(d.speed / d.GATE_TRANSIT_SPEED, 0.15, 1.0)
	visible = _vis > 0.0
	if not visible and not on:
		destination = ""
	if visible:
		queue_redraw()


## A rally's name as the plate shows it: [tag, title, sub]. The number is
## the name's first word when it starts 0x; the title is what follows, up to
## a colon; the sub-line is the rest. All upper case, edges trimmed.
static func plate_lines(name: String) -> Array:
	var words := name.strip_edges().split(" ", false)
	var number := ""
	if not words.is_empty() and words[0].to_lower().begins_with("0x"):
		number = words[0]
		words.remove_at(0)
	var rest := " ".join(words)
	var title := rest
	var sub := ""
	var colon := rest.find(":")
	if colon >= 0:
		title = rest.left(colon)
		sub = rest.substr(colon + 1)
	var tag := "DESTINATION" if number.is_empty() else "DESTINATION · %s" % number
	return [tag, title.strip_edges().to_upper(), sub.strip_edges().to_upper()]


func _draw() -> void:
	var d = get_parent().drive
	var c: Vector2 = get_parent().vp()
	match _phase:
		"approach":
			var z := lerpf(Z_FAR, Z_PASS, clampf(_phase_t / d.GATE_APPROACH, 0.0, 1.0))
			_draw_gate(c, z, _vis)
		"transit":
			_draw_tint(lerpf(1.0, TINT_ALPHA, smoothstep(0.0, TINT_IN, _phase_t)) * _vis)
			_draw_tunnel(c, _vis)
		"return":
			var left := 1.0 - clampf(_phase_t / d.GATE_RETURN, 0.0, 1.0)
			_draw_tint(TINT_ALPHA * left * _vis)
			_draw_tunnel(c, _vis * left)
	if not destination.is_empty():
		_draw_plate(c, _plate_alpha(d))


## In over the approach's first seconds, held through the transit, out with
## the return.
func _plate_alpha(d) -> float:
	match _phase:
		"approach":
			return _vis * smoothstep(0.0, PLATE_IN, _phase_t)
		"transit":
			return _vis
		"return":
			return _vis * (1.0 - clampf(_phase_t / d.GATE_RETURN, 0.0, 1.0))
	return 0.0


func _draw_plate(c: Vector2, a: float) -> void:
	if a <= 0.001:
		return
	var lines := plate_lines(destination)
	if sim:
		lines[0] += " · SIM"
	var font: Font = Palette.FONT
	var display: Font = Palette.DISPLAY
	var light := Palette.color("light")
	var frame := Palette.color("frame")
	var size := PLATE_TITLE
	var tw := display.get_string_size(lines[1], HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	while tw > PLATE_MAX and size > 16:
		size -= 2
		tw = display.get_string_size(lines[1], HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var tag_w := font.get_string_size(lines[0], HORIZONTAL_ALIGNMENT_LEFT, -1, PLATE_SMALL).x
	var sub_w := font.get_string_size(lines[2], HORIZONTAL_ALIGNMENT_LEFT, -1, PLATE_SMALL).x
	var w := maxf(tw, maxf(tag_w, sub_w)) + PLATE_PAD.x * 2.0
	var title_h := float(size)
	var h := PLATE_PAD.y * 2.0 + PLATE_SMALL + 8.0 + title_h + (PLATE_SMALL + 8.0 if not lines[2].is_empty() else 0.0)
	var r := Rect2(c - Vector2(w, h) * 0.5, Vector2(w, h))
	# The ground under it, so the tunnel's lines never run through the letters.
	draw_rect(r, Palette.dim(Palette.color("ground"), 0.7 * a))
	draw_rect(r, Palette.dim(frame, 0.55 * a), false, 1.0, true)
	for k in 4:
		var p := Vector2(r.position.x if k % 2 == 0 else r.end.x, r.position.y if k < 2 else r.end.y)
		var sx := 1.0 if k % 2 == 0 else -1.0
		var sy := 1.0 if k < 2 else -1.0
		draw_line(p, p + Vector2(sx * PLATE_CORNER, 0), Palette.dim(light, 0.8 * a), 1.0, true)
		draw_line(p, p + Vector2(0, sy * PLATE_CORNER), Palette.dim(light, 0.8 * a), 1.0, true)
	var y := r.position.y + PLATE_PAD.y + PLATE_SMALL
	draw_string(font, Vector2(c.x - tag_w * 0.5, y), lines[0], HORIZONTAL_ALIGNMENT_LEFT, -1, PLATE_SMALL, Palette.dim(light, 0.55 * a))
	y += 8.0 + title_h * 0.82
	draw_string(display, Vector2(c.x - tw * 0.5, y), lines[1], HORIZONTAL_ALIGNMENT_LEFT, -1, size, Palette.dim(light, 0.95 * a))
	if not lines[2].is_empty():
		y += 8.0 + PLATE_SMALL + title_h * 0.18
		draw_string(font, Vector2(c.x - sub_w * 0.5, y), lines[2], HORIZONTAL_ALIGNMENT_LEFT, -1, PLATE_SMALL, Palette.dim(light, 0.6 * a))


## The portal's blue: the frame color deepened toward the ground.
static func portal_color() -> Color:
	return Palette.color("frame").lerp(Palette.color("ground"), 0.45)


## One radial texture, built once: the deep disc, a lighter rim just
## inside the ring's edge (at 1 / HALO_REACH of the texture's radius), and
## the halo falling off outside it. Real alpha, as every glow here.
static func _portal_texture() -> GradientTexture2D:
	if _portal_tex == null:
		var deep := portal_color()
		var rim := Palette.color("frame").lerp(Palette.color("light"), 0.35)
		var halo := Palette.color("frame")
		var edge := 1.0 / HALO_REACH
		var g := Gradient.new()
		g.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_LINEAR
		g.offsets = PackedFloat32Array([0.0, edge * 0.84, edge * 0.97, edge, edge + 0.04, edge + 0.14, edge + 0.24, 1.0])
		g.colors = PackedColorArray([
			deep, deep, rim, rim,
			Palette.dim(halo, 0.4), Palette.dim(halo, 0.14), Palette.dim(halo, 0.04), Palette.dim(halo, 0.0)])
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(0.5, 0.0)
		t.width = 512
		t.height = 512
		_portal_tex = t
	return _portal_tex


## The wash over hyperspace: the whole frame in the portal's blue.
func _draw_tint(alpha: float) -> void:
	if alpha <= 0.001:
		return
	draw_rect(Rect2(Vector2.ZERO, get_parent().size), Palette.dim(portal_color(), alpha), true)


## The gate at depth z: outer and inner rings, spokes between them, dashes
## outside, gold beacons at the spoke tips, three pylons. Far away it is
## thin and dim; near, wide and bright.
func _draw_gate(c: Vector2, z: float, vis: float) -> void:
	var frame := Palette.color("frame")
	var light := Palette.color("light")
	var gold := Palette.color("core")
	var breathe := 0.85 + 0.15 * Palette.breath()
	var r := R_GATE * CAM / z
	var near := 1.0 - clampf(z / Z_FAR, 0.0, 1.0)
	var a := lerpf(0.2, 1.0, near) * vis * breathe
	var w := lerpf(0.7, 1.6, near)
	# The portal, under the ring's lines: translucent far off, opaque well
	# before the pass, so by the pass the whole frame is its blue.
	var reach := r * PORTAL_FRACTION * HALO_REACH
	var opacity := lerpf(0.3, 1.0, smoothstep(Z_FAR, 1200.0, z)) * vis
	draw_texture_rect(_portal_texture(), Rect2(c - Vector2.ONE * reach, Vector2.ONE * reach * 2.0), false, Color(1.0, 1.0, 1.0, opacity))
	draw_arc(c, r, 0.0, TAU, 160, Palette.dim(frame, 0.6 * a), w, true)
	draw_arc(c, r * 0.9, 0.0, TAU, 160, Palette.dim(frame, 0.3 * a), w * 0.8, true)
	for i in 8:
		var dir := Vector2.from_angle(_spin + i * TAU / 8.0)
		draw_line(c + dir * r * 0.9, c + dir * r, Palette.dim(light, 0.5 * a), w, true)
		draw_circle(c + dir * r * 1.06, 1.2 + 1.2 * near, Palette.dim(gold, 0.85 * a))
	var step := TAU / 24.0
	for i in 24:
		var a0 := -_spin * 0.5 + i * step
		draw_arc(c, r * 1.04, a0, a0 + step * 0.45, 8, Palette.dim(frame, 0.35 * a), w * 0.8, true)
	for i in 3:
		var dir := Vector2.from_angle(_spin * 0.3 + i * TAU / 3.0 - PI * 0.5)
		draw_line(c + dir * r, c + dir * r * 1.18, Palette.dim(light, 0.45 * a), w, true)
		var t := c + dir * r * 1.18
		draw_line(t + dir.orthogonal() * 4.0 * (1.0 + near), t - dir.orthogonal() * 4.0 * (1.0 + near), Palette.dim(light, 0.45 * a), w, true)


## Hyperspace: rings cycling from far to near, six beacons each, and the
## walls as rays converging on the far end.
func _draw_tunnel(c: Vector2, vis: float) -> void:
	var frame := Palette.color("frame")
	var gold := Palette.color("core")
	var breathe := 0.85 + 0.15 * Palette.breath()
	var span := RING_FAR - RING_NEAR
	for i in RAYS:
		var dir := Vector2.from_angle(_spin * 0.5 + i * TAU / RAYS)
		draw_line(c + dir * 230.0, c + dir * 1400.0, Palette.dim(frame, 0.12 * vis * breathe), 0.8, true)
	for i in RINGS:
		var z := RING_NEAR + fposmod(-_tunnel + i * span / RINGS, span)
		var r := R_TUNNEL * CAM / z
		# Rings fade in only once they are wider than the clear middle.
		var a := smoothstep(2400.0, 1400.0, z) * smoothstep(RING_NEAR, 700.0, z) * vis * breathe
		var w := lerpf(0.7, 1.5, 1.0 - z / RING_FAR)
		draw_arc(c, r, 0.0, TAU, 128, Palette.dim(frame, 0.4 * a), w, true)
		for k in 6:
			var dir := Vector2.from_angle(_spin * 3.0 + k * TAU / 6.0 + i * 0.37)
			draw_line(c + dir * (r - 4.0), c + dir * (r + 4.0), Palette.dim(gold, 0.7 * a), w, true)
