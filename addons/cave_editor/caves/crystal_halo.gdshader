// The light a crystal gives the air round it (CaveCrystal), as in dust: drawn as a box round it, additive.
// How much of it lies along each line of sight is worked out for light that thins by the square of the
// distance, from the eye to what stands in the way, so one can stand in it; and only air the crystal shines
// on has any: behind rock there is none. In the box's own space it is a ball of radius 1, whatever the
// crystal's size.
shader_type spatial;
render_mode unshaded, blend_add, cull_front, depth_draw_never, depth_test_disabled, shadows_disabled, fog_disabled;

uniform sampler2D depth : hint_depth_texture, filter_nearest, repeat_disable;
// How far its light gets every way before it meets rock (CaveCrystal.shade), 1 the ball's edge: the ways
// laid out on a square (octahedral).
uniform sampler2D reach : hint_default_white, filter_linear, repeat_disable;
uniform vec3 color : source_color = vec3(0.3, 0.62, 1.0);
uniform float strong = 1.1;
// Its bright middle, a share of the whole.
const float CORE = 0.16;
// Looks along a line of sight, each for as much of the light as the next.
const int LOOKS = 12;
// Its shadows' edges are this soft.
const float SOFT = 0.07;

varying vec3 own;
varying vec3 eye;

void vertex() {
	own = VERTEX;
	eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

float shone_on(vec3 at) {
	float far = length(at);
	vec3 way = at / max(abs(at.x) + abs(at.y) + abs(at.z), 0.0001);
	vec2 on = way.y >= 0.0 ? way.xz : (1.0 - abs(way.zx)) * mix(vec2(-1.0), vec2(1.0), greaterThanEqual(way.xz, vec2(0.0)));
	float gets = textureLod(reach, on * 0.5 + 0.5, 0.0).r;
	return gets > 0.99 ? 1.0 : 1.0 - smoothstep(gets, gets + SOFT, far);
}

void fragment() {
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, texture(depth, SCREEN_UV).r, 1.0);
	vec3 line = own - eye;
	float far = length(line);
	vec3 way = line / far;
	// Along this line, how far off its middle is, how far past it, and where the ball begins and ends.
	float middle = -dot(eye, way);
	float off = length(eye + way * middle);
	float half_way = sqrt(max(1.0 - off * off, 0.0));
	float from = max(middle - half_way, 0.0);
	float to = min(middle + half_way, far * (behind.z / behind.w) / VERTEX.z);
	if (to <= from) {
		discard;
	}
	float core = sqrt(off * off + CORE * CORE);
	float first = atan((from - middle) / core);
	float last = atan((to - middle) / core);
	float lit = 0.0;
	for (int k = 0; k < LOOKS; k++) {
		float along = middle + core * tan(mix(first, last, (float(k) + 0.5) / float(LOOKS)));
		lit += shone_on(eye + way * along);
	}
	lit *= (last - first) / float(LOOKS) / core * CORE / PI;
	float edge = clamp(1.0 - off * off, 0.0, 1.0);
	ALBEDO = color * strong * lit * edge * edge;
}
