shader_type canvas_item;
// The Yggdrasil void: a triangular lattice of hairlines in two layers,
// pale nodes where they cross, and a starfield in depth that the ship
// flies through: stars are born near the vanishing point ahead and run
// outward, faster and brighter as they near the rim. The lattice is the
// far fabric; it slides only when the bow swings.
// The middle of the frame stays nearly clear so real windows can live
// there; the edges and the bottom, where the hull will be, are denser.
//
// Everything is drawn with real alpha. There is no glow pass in this
// project (macOS drops its alpha), so any halo is drawn here by hand.

uniform vec2 res = vec2(1440.0, 900.0);
uniform vec4 ground : source_color = vec4(0.02, 0.027, 0.051, 1.0);
uniform float ground_alpha : hint_range(0.0, 1.0) = 1.0;
uniform vec4 line_color : source_color = vec4(0.435, 0.498, 0.659, 1.0);
uniform vec4 light_color : source_color = vec4(0.863, 0.902, 1.0, 1.0);
uniform vec4 gold_color : source_color = vec4(0.949, 0.831, 0.541, 1.0);
uniform float lattice_alpha : hint_range(0.0, 1.0) = 0.16;
uniform float center_clear : hint_range(0.0, 1.0) = 0.12;
uniform float breath : hint_range(0.0, 1.0) = 0.0;
// How far above SDR white the screen can show right now (Palette.headroom):
// 1.0 is none. Only the star heads and the seam's core spend it.
uniform float headroom = 1.0;
// The clock for every rhythm in here (the stars' twinkle, the nebula's
// inner drift), fed by Void and wrapped on CLOCK_PERIOD, which every
// rhythm divides exactly, so the wrap is invisible. The engine's TIME
// rolls over hourly and would cut them all at once.
uniform float clock = 0.0;
// The fabric slides only when the bow swings: an offset per lattice
// layer from the vanishing point's lean (far layer in its rotated space).
uniform vec2 near_off = vec2(0.0);
uniform vec2 far_off = vec2(0.0);
// Forward flight. The stars are depth slices cycling from far to near,
// projected through the vanishing point `vp`; `travel` is depth crossed
// (wraps each 1.0) and `blur` the depth a star crosses in one streak.
uniform vec2 vp = vec2(720.0, 450.0);
uniform float travel = 0.0;
uniform float blur = 0.0;
// The warp seam: within `sweep` px of the vanishing point the star field
// is seed_b (the new space blooming out of the point), and a ring of pale
// light rides the seam. A negative sweep is none.
uniform vec2 heading = vec2(0.87, -0.48);
uniform float seed_a = 0.0;
uniform float seed_b = 0.0;
uniform float sweep = -1.0e9;
uniform float sweep_glow : hint_range(0.0, 1.0) = 0.0;
// The nebula (gear 4): how far in we are, 0..1, eased by Void.
uniform float nebula : hint_range(0.0, 1.0) = 0.0;
uniform float cloud_travel = 0.0;   // the clouds' own depth travel, wraps each 1.0
uniform vec4 cool_color : source_color = vec4(0.62, 0.94, 0.78, 1.0);
uniform vec4 alarm_color : source_color = vec4(1.0, 0.48, 0.1, 1.0);
// The ring plane (gear 5): how far in, the plane's travel (world units,
// wrapped by Void) and the units crossed in one streak.
uniform float ring : hint_range(0.0, 1.0) = 0.0;
uniform float plane_travel = 0.0;
uniform float plane_smear = 0.0;

const float PULSE_BASE = 0.05;         // rad/s; CLOCK_PERIOD in Void is TAU / this
const int LAYERS = 6;
const int CLOUDS = 3;                  // nebula depth slices
const float PLANE_F = 900.0;           // focal length for the ring plane, px
const float PLANE_FH = 10800.0;        // focal length times the ship's height above the plane
const float PLANE_CELL = 3.0;          // world units; Void wraps travel on a multiple
const float PLANE_WRAP = 1024.0;       // cells per wrap: Void's PLANE_WRAP, kept in step
const float PLANE_FAR = 400.0;         // depth beyond which the plane is only its horizon
const float CELL = 150.0;
const float Z_MIN = 0.08;
const float STREAK_CAP = 0.9 * CELL;   // keeps a streak inside the 3x3 search

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

// Smooth value noise and three octaves of it, for the nebula.
// Each far corner is hashed from floor(i + 1.5), never as i + 1: hash21 is
// chaotic in fp32 rounding at these arguments, and a compiler may fold
// (i + 1) * k into i * k + k, so a cell's far corner stopped matching the
// next cell's near one and the clouds broke into blocks along the lattice
// (NVIDIA on Vulkan, found 2026-09-29; Metal kept them equal). The floor()
// blocks that fold. It is taken from i, not from p: just below a power of
// two, p + 1 rounds up into the next binade and floor(p + 1) lands on
// i + 2, which flashed a one-pixel column of contour for one frame. i is an
// exact integer, so i + 1.5 is exact and its floor is exactly i + 1.
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(floor(i + vec2(1.5, 0.5)));
	float c = hash21(floor(i + vec2(0.5, 1.5)));
	float d = hash21(floor(i + vec2(1.5, 1.5)));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 3; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(17.1, 9.3);
		a *= 0.5;
	}
	return v;
}

vec4 over(vec4 dst, vec4 src) {
	float a = src.a + dst.a * (1.0 - src.a);
	vec3 rgb = a > 0.0 ? (src.rgb * src.a + dst.rgb * dst.a * (1.0 - src.a)) / a : vec3(0.0);
	return vec4(rgb, a);
}

vec2 rot(vec2 p, float ang) {
	float c = cos(ang);
	float s = sin(ang);
	return vec2(c * p.x - s * p.y, s * p.x + c * p.y);
}

// Three families of hairlines sixty degrees apart. `lines` is the line
// coverage, `nodes` the coverage where all three cross.
void lattice(vec2 p, float spacing, float width, out float lines, out float nodes) {
	float acc = 0.0;
	float node = 1.0;
	for (int i = 0; i < 3; i++) {
		float ang = float(i) * PI / 3.0;
		vec2 d = vec2(cos(ang), sin(ang));
		float t = dot(p, d) / spacing;
		float f = abs(fract(t) - 0.5) * spacing;
		acc += 1.0 - smoothstep(0.0, width, f);
		node *= 1.0 - smoothstep(0.0, width * 3.2, f);
	}
	lines = clamp(acc, 0.0, 1.0);
	nodes = node;
}

// The starfield: each depth slice is a jittered grid on the far plane;
// a pixel maps onto slice z at q = (p - vp) * z, so as z shrinks the
// grid swells on screen and its stars run outward from the vanishing
// point, near ones fast and far ones slow. A star trails a streak toward
// where it was one blur ago (nearer the vanishing point), fading to the
// tail. `gold` is 1 for the rare warm ones.
void stars(vec2 p, vec2 origin, float depth, float smear, float t, float seed, out float pin, out float halo, out float gold) {
	pin = 0.0;
	halo = 0.0;
	gold = 0.0;
	vec2 rel = p - origin;
	for (int L = 0; L < LAYERS; L++) {
		float z = fract((float(L) + 0.5) / float(LAYERS) - depth);
		if (z < Z_MIN) {
			continue;
		}
		float lseed = seed + float(L) * 19.7;
		vec2 q = rel * z;
		vec2 id = floor(q / CELL);
		float fade = smoothstep(1.0, 0.8, z) * smoothstep(Z_MIN, Z_MIN + 0.08, z);
		float near = 1.0 - z;
		for (int y = -1; y <= 1; y++) {
			for (int x = -1; x <= 1; x++) {
				vec2 n = id + vec2(float(x), float(y));
				float h = hash21(n + lseed);
				if (h < 0.58) {
					continue;
				}
				vec2 off = vec2(hash21(n + lseed + 7.1), hash21(n + lseed + 3.7));
				vec2 head = (n + off) * CELL;
				float f = z / (z + smear);
				f = max(f, 1.0 - min(STREAK_CAP / max(length(head), 1.0), 1.0));
				vec2 seg = head * f - head;
				float l2 = dot(seg, seg);
				float u = l2 > 0.0 ? clamp(dot(q - head, seg) / l2, 0.0, 1.0) : 0.0;
				float d = length(q - (head + seg * u)) / z;
				float dh = length(q - head) / z;
				float pulse = 0.7 + 0.3 * sin(t * PULSE_BASE * (4.0 + floor(h * 6.0)) + h * 6.2831);
				float k = pulse * (0.7 + 0.3 * breath) * fade * (0.3 + 0.7 * near);
				// A star with a tail, not a line: the head is a round bead,
				// the tail thins to a point and keeps its light until near
				// the tip (Trev's note, 2026-09-10: cruise did not read as
				// faster than idle; Josh's, the same night: not lines).
				float r0 = 0.7 + 1.0 * near;
				float r = r0 * (1.0 - 0.55 * u);
				float tail = 1.0 - 0.7 * u * u;
				float pn = (1.0 - smoothstep(r * 0.6, r + 0.9, d)) * k * tail;
				pn += (1.0 - smoothstep(0.0, r0 * 1.4, dh)) * k * 0.6;
				float hl = (1.0 - smoothstep(0.0, 6.0 + 10.0 * near, dh)) * 0.3 * k;
				float g = step(0.92, h);
				pin += pn;
				halo += hl;
				gold = max(gold, g * (pn + hl));
			}
		}
	}
	pin = clamp(pin, 0.0, 1.0);
	halo = clamp(halo, 0.0, 1.0);
}

// The ring plane: a flat field of particles below the bow's height. A
// pixel dy below the horizon sees the plane at depth PLANE_FH / dy; its
// world position is (x * depth / PLANE_F, depth + travel). Particles sit on a
// jittered grid in that world and are projected back, each trailing a
// streak toward where it was one smear ago (farther, so nearer the
// horizon). Near the horizon the plane thins to haze and a line.
void ring_plane(vec2 p, vec2 origin, float trav, float smear, out float pin, out float gold) {
	pin = 0.0;
	gold = 0.0;
	float dy = p.y - origin.y;
	if (dy <= 0.5) {
		return;
	}
	float z = PLANE_FH / dy;
	vec2 w = vec2((p.x - origin.x) * z / PLANE_F, z + trav);
	vec2 id = floor(w / PLANE_CELL);
	float depth_fade = smoothstep(PLANE_FAR, PLANE_FAR * 0.3, z);
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 n = id + vec2(float(x), float(y));
			// Hashed on the cell modulo Void's wrap of plane_travel, so the
			// wrap re-rolls no particle (an absolute cell re-rolled the whole
			// field every ~4 min in the ring).
			vec2 hn = vec2(n.x, mod(n.y, PLANE_WRAP));
			float h = hash21(hn + 3.3);
			if (h < 0.72) {
				continue;
			}
			vec2 off = vec2(hash21(hn + 5.1), hash21(hn + 8.7));
			vec2 hw = (n + off) * PLANE_CELL;
			float zs = hw.y - trav;
			if (zs < 0.05) {
				continue;
			}
			vec2 head = origin + vec2(hw.x * PLANE_F / zs, PLANE_FH / zs);
			float zt = zs + smear;
			vec2 tail = origin + vec2(hw.x * PLANE_F / zt, PLANE_FH / zt);
			vec2 seg = tail - head;
			float l2 = dot(seg, seg);
			float u = l2 > 0.0 ? clamp(dot(p - head, seg) / l2, 0.0, 1.0) : 0.0;
			float d = length(p - (head + seg * u));
			float near = clamp(30.0 / zs, 0.0, 1.0);
			float r = 0.6 + 1.4 * near;
			float k = depth_fade * (0.35 + 0.65 * near) * (0.75 + 0.25 * h);
			float pn = (1.0 - smoothstep(r * 0.6, r + 0.9, d)) * k * (1.0 - 0.8 * u);
			pin += pn;
			gold = max(gold, step(0.94, h) * pn);
		}
	}
	pin = clamp(pin, 0.0, 1.0);
}

void fragment() {
	vec2 p = UV * res;
	float t = clock;
	vec2 aspect = vec2(1.0, res.y / res.x);
	vec2 c = (UV - 0.5) * aspect * 2.0;
	// How far from the clear middle: 0 at center, 1 at the rim.
	float rim = smoothstep(0.35, 1.05, length(c));
	// The bottom band, where the hull will sit, is the brightest part.
	float bottom = smoothstep(0.62, 1.0, UV.y);
	// The lattice alone is the windshield's frame, not a veil over it: the
	// outer strip of the sides and corners and the bottom tenth, nothing in
	// between. It once took the stars' reach (rim and bottom above) with a
	// center_clear floor everywhere, until Josh trimmed it (2026-09-30).
	float mask = max(smoothstep(0.85, 1.1, length(c)), smoothstep(0.9, 1.0, UV.y) * 0.85);

	vec4 dst = vec4(ground.rgb, ground_alpha);

	// Far layer: wide, faint, rotated; the fabric, still unless the bow swings.
	float l2, n2;
	vec2 p2 = rot(p, PI / 6.0) + far_off;
	lattice(p2, 236.0, 1.1, l2, n2);
	dst = over(dst, vec4(line_color.rgb, l2 * lattice_alpha * 0.45 * mask));
	dst = over(dst, vec4(light_color.rgb, n2 * lattice_alpha * 1.2 * mask));

	// Near layer: the main lattice.
	float l1, n1;
	vec2 p1 = p + near_off;
	lattice(p1, 96.0, 1.0, l1, n1);
	float breathe = 0.85 + 0.15 * breath;
	dst = over(dst, vec4(line_color.rgb, l1 * lattice_alpha * mask * breathe));
	dst = over(dst, vec4(light_color.rgb, n1 * lattice_alpha * 2.2 * mask * breathe));

	// The nebula: cloud density on CLOUDS depth slices flown through like
	// the stars, drawn as a faint haze in the cool color with hairline
	// contours where the density steps, the densest cores warmed toward
	// alarm. `cloud` is the density here, which dims the stars inside it.
	float cloud = 0.0;
	if (nebula > 0.001) {
		float mask_n = mix(0.16, 1.0, max(rim, bottom));
		for (int L = 0; L < CLOUDS; L++) {
			float z = fract((float(L) + 0.5) / float(CLOUDS) - cloud_travel);
			float fade = smoothstep(1.0, 0.75, z) * smoothstep(0.1, 0.3, z);
			vec2 q = (p - vp) * z * 0.0035 + vec2(float(L) * 31.7, float(L) * 12.9) + vec2(sin(t * PULSE_BASE), cos(t * PULSE_BASE * 2.0)) * 0.3;
			float v = fbm(q);
			float dens = smoothstep(0.42, 0.78, v) * fade;
			float core = smoothstep(0.64, 0.86, v);
			vec3 tint = mix(cool_color.rgb, alarm_color.rgb, core * 0.55);
			// Haze.
			dst = over(dst, vec4(tint, dens * 0.11 * nebula * mask_n));
			// Contours: hairlines on the density's steps, only inside the cloud.
			float lv = v * 7.0;
			float edge = abs(fract(lv) - 0.5);
			float line = 1.0 - smoothstep(0.0, fwidth(lv) * 1.4, edge);
			float inside = smoothstep(0.4, 0.55, v) * fade;
			dst = over(dst, vec4(tint, line * inside * 0.28 * nebula * mask_n));
			cloud += dens;
		}
		cloud = clamp(cloud, 0.0, 1.0) * nebula;
	}

	// The stars. A warp seam splits the field: the stars behind the plane are new.
	float along = length(p - vp);
	float seed = along < sweep ? seed_b : seed_a;
	float pin, halo, gold;
	stars(p, vp, travel, blur, t, seed, pin, halo, gold);
	vec3 star_rgb = mix(light_color.rgb, gold_color.rgb, gold);
	float star_mask = mix(center_clear * 2.0, 1.0, max(rim, bottom));
	float clear = 1.0 - 0.65 * cloud;
	dst = over(dst, vec4(star_rgb, halo * 0.5 * star_mask * clear));
	dst = over(dst, vec4(star_rgb * mix(1.0, headroom, pin), pin * 0.85 * star_mask * clear));

	// The ring plane, over the stars (it is near), with its horizon: a
	// hairline at the bow's height and a soft band of haze just below it.
	if (ring > 0.001) {
		float ppin, pgold;
		ring_plane(p, vp, plane_travel, plane_smear, ppin, pgold);
		float plane_mask = mix(0.18, 1.0, max(rim, bottom));
		vec3 plane_rgb = mix(light_color.rgb, gold_color.rgb, pgold);
		dst = over(dst, vec4(plane_rgb, ppin * 0.6 * ring * plane_mask));
		float dyh = p.y - vp.y;
		float hline = 1.0 - smoothstep(0.0, 1.3, abs(dyh));
		float hz = exp(-abs(dyh) / 8.0) * step(0.0, dyh);
		float hmask = mix(0.55, 1.0, max(rim, bottom));
		dst = over(dst, vec4(light_color.rgb, (hz * 0.22 + hline * 0.45) * ring * hmask));
	}

	// The light on the seam: a soft band, brightest at its core, a ring
	// growing out of the vanishing point past the frame (a cutscene, so
	// the middle is not spared, only softened).
	float band = exp(-abs(along - sweep) / 26.0);
	float core = exp(-abs(along - sweep) / 3.0);
	float seam_mask = mix(0.45, 1.0, max(rim, bottom));
	dst = over(dst, vec4(light_color.rgb, band * 0.28 * sweep_glow * seam_mask));
	dst = over(dst, vec4(light_color.rgb * headroom, core * 0.8 * sweep_glow * seam_mask));

	COLOR = dst;
}
