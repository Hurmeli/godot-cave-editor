// The mist that hangs over a fall's foot (WaterFall): soft round puffs that face the camera, lit from
// any side, thin where they meet something or come near the eye. In shadow like all else, or the sun
// would light it through the rock.
shader_type spatial;
render_mode cull_disabled, depth_draw_never;

#include "res://addons/cave_editor/water/lava.gdshaderinc"

uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform float thick = 0.24;
uniform vec3 tint = vec3(0.75, 0.8, 0.82);
uniform float sky = 0.0;  // how much of the sky's light falls on it: none in a cave
uniform float level = -1e6;  // of the water it stands on: that is not in the depth picture, and would cut it off
uniform float torn = 0.0;  // 0: a soft ball, 1: a ragged billow, each its own

varying flat float own;

void vertex() {
	own = INSTANCE_CUSTOM.x;  // the angle its maker gave it
	float size = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * size, INV_VIEW_MATRIX[1] * size, INV_VIEW_MATRIX[2] * size, MODEL_MATRIX[3]);
}

void fragment() {
	vec4 there = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, textureLod(scene_depth, SCREEN_UV, 0.0).r, 1.0);
	float behind = VERTEX.z - there.z / there.w;
	float round_it = smoothstep(0.5, 0.05, length(UV - 0.5));
	if (torn > 0.0) {
		vec2 across = mat2(vec2(cos(own), sin(own)), vec2(-sin(own), cos(own))) * (UV - 0.5) + own * 7.0;
		float rags = lava_noise(across * 3.0 + TIME * 0.12) * 0.6 + lava_noise(across * 7.0 - TIME * 0.2) * 0.4;
		round_it *= mix(1.0, smoothstep(0.25, 0.75, rags) * 1.5, torn);
	}
	round_it *= smoothstep(0.0, 0.9, (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).y - level);
	ALBEDO = tint;
	ALPHA = round_it * thick * COLOR.a * smoothstep(0.0, 0.7, behind) * smoothstep(0.4, 2.0, -VERTEX.z);
	AO = sky;
	AO_LIGHT_AFFECT = 0.0;
}

void light() {
	DIFFUSE_LIGHT += ATTENUATION * LIGHT_COLOR / PI;
}
