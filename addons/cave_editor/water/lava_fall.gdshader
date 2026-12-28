// Lava falling free (WaterFall with `lava`): a thick rope of it that draws out as it falls faster, darker
// strands of skin along it.
shader_type spatial;
render_mode cull_disabled, unshaded, shadows_disabled;

#include "res://addons/cave_editor/water/lava.gdshaderinc"

uniform float flows = 1.0;  // the share of a free fall's speed it is drawn at (CaveLava.FLOWS)

// UV: once round it, the seconds since the edge. UV2: 1 for the core, how far down (0 to 1).

// Noise that meets itself after `round_it` cells across.
float ring(vec2 p, float round_it) {
	vec2 cell = floor(p);
	vec2 f = p - cell;
	f = f * f * (3.0 - 2.0 * f);
	float left = mod(cell.x, round_it);
	float right = mod(cell.x + 1.0, round_it);
	return mix(mix(lava_hash(vec2(left, cell.y)), lava_hash(vec2(right, cell.y)), f.x),
			mix(lava_hash(vec2(left, cell.y + 1.0)), lava_hash(vec2(right, cell.y + 1.0)), f.x), f.y);
}

void vertex() {
	float left_at = UV.y - TIME * flows;
	float loose = smoothstep(0.1, 1.2, UV.y);
	VERTEX += NORMAL * (ring(vec2(UV.x * 5.0, left_at * 2.2), 5.0) - 0.55) * 0.4 * loose;
	VERTEX.x += (lava_noise(vec2(0.0, left_at * 1.3)) - 0.5) * 0.3 * loose;
	VERTEX.z += (lava_noise(vec2(9.0, left_at * 1.5)) - 0.5) * 0.3 * loose;
}

void fragment() {
	vec2 at = vec2(UV.x, UV.y - TIME * flows);
	float strands = ring(vec2(at.x * 9.0, at.y * 1.6), 9.0) * 0.5 + ring(vec2(at.x * 23.0, at.y * 4.0 + 7.0), 23.0) * 0.32 + ring(vec2(at.x * 47.0, at.y * 11.0 + 3.0), 47.0) * 0.18;
	float edge = 1.0 - abs(dot(normalize(NORMAL), normalize(VIEW)));
	ALBEDO = lava_color(clamp(1.25 - strands * 1.05 - edge * 0.25, 0.1, 1.0));
}
