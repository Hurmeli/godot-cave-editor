// Hot air over lava (CaveLava): what is seen through it trembles, more the more of it the eye looks through.
// Drawn as the box round that air, over the picture as it is before anything see-through (sparks, steam,
// water) comes on top.
shader_type spatial;
render_mode unshaded, fog_disabled, cull_front, depth_draw_never, depth_test_disabled, shadows_disabled;

#include "res://addons/cave_editor/water/lava.gdshaderinc"

uniform sampler2D screen : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D pool : filter_linear, repeat_disable;  // as lava.gdshader's
uniform sampler2D current : filter_linear, repeat_disable;
uniform vec2 pool_corner;
uniform vec2 pool_size = vec2(1.0);
uniform bool flowing = false;
uniform bool cools = false;
uniform vec2 heights;  // the lowest lava, and the top of the air over the highest (the world's y)
uniform float level;
uniform float reach = 60.0;  // no further than this from the camera (metres)
varying vec3 world;

const int STEPS = 12;
// It thins out by this height (metres), and through so much of it things tremble by two thirds of all.
const float THINS = 1.1;
const float FULL = 3.0;
// By this at most (radians), rising so fast (m/s).
const float SHAKES = 0.0055;
const float RISES = 1.3;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// From -1 to 1 either way, in waves so many a metre.
vec2 shake(vec3 at, float often) {
	float up = at.y * 0.55 - TIME * RISES;
	return vec2(lava_noise(vec2(at.x, up) * often) + lava_noise(vec2(at.z + 31.7, up * 1.13) * often),
			lava_noise(vec2(at.z, up) * often + 71.3) + lava_noise(vec2(at.x + 13.1, up * 1.13) * often + 47.9)) - 1.0;
}

void fragment() {
	vec3 eye = CAMERA_POSITION_WORLD;
	vec3 way = normalize(world - eye);
	vec4 seen = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, max(textureLod(scene_depth, SCREEN_UV, 0.0).r, 0.000001), 1.0);
	float away = length(seen.xyz / seen.w);
	vec3 a = (vec3(pool_corner.x, heights.x, pool_corner.y) - eye) / way;
	vec3 b = (vec3(pool_corner.x + pool_size.x, heights.y, pool_corner.y + pool_size.y) - eye) / way;
	vec3 first = min(a, b);
	vec3 last = max(a, b);
	float from = max(max(first.x, max(first.y, first.z)), 0.0);
	float to = min(min(last.x, min(last.y, last.z)), away);
	if (to <= from) {
		discard;
	}
	float hot = 0.0;
	float middle = 0.0;
	for (int k = 0; k < STEPS; k++) {
		float t = mix(from, to, (float(k) + 0.5) / float(STEPS));
		vec3 at = eye + way * t;
		vec2 uv = (at.xz - pool_corner) / pool_size;
		vec2 here = textureLod(pool, uv, 0.0).rg;
		float over = at.y - level - (flowing ? textureLod(current, uv, 0.0).a : 0.0);
		float air = smoothstep(-0.4, 0.3, here.r) * smoothstep(-0.2, 0.2, over) * exp(-max(over, 0.0) / THINS);
		air *= cools ? mix(0.35, 1.0, here.g) : 1.0;
		hot += air;
		middle += air * t;
	}
	if (hot < 0.01) {
		discard;
	}
	middle /= hot;
	hot *= (to - from) / float(STEPS);
	vec3 at = eye + way * middle;
	// The small waves close by only: further off they are finer than the picture.
	vec2 by = shake(at, 1.3) + shake(at, 4.2) * 0.8 * smoothstep(32.0, 8.0, middle);
	by *= SHAKES * smoothstep(reach, reach * 0.6, middle) * (1.0 - exp(-hot / FULL)) * vec2(PROJECTION_MATRIX[0][0], PROJECTION_MATRIX[1][1]) * 0.5;
	// Nothing nearer than the hot air is drawn into it.
	vec2 bent = SCREEN_UV + by;
	vec4 there = INV_PROJECTION_MATRIX * vec4(bent * 2.0 - 1.0, max(textureLod(scene_depth, bent, 0.0).r, 0.000001), 1.0);
	ALBEDO = textureLod(screen, length(there.xyz / there.w) < from ? SCREEN_UV : bent, 0.0).rgb;
}
