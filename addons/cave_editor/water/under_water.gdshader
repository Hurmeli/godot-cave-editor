// The picture as an eye under water has it: lost in the colour of
// the water a few metres off, and blurred, more so far away. Over all of it, by the CaveWaterBody the
// camera is in; the surface itself is drawn after it (water.gdshader).
shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled;


uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap, repeat_disable;
#include "res://addons/cave_editor/water/under_water.gdshaderinc"
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
// Halvings of the picture close by and far off, at 1080 lines, and how soon it is the second
// (per metre).
uniform vec2 blur = vec2(0.6, 3.4);
uniform float blurs_by = 0.13;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	float raw = textureLod(scene_depth, SCREEN_UV, 0.0).r;
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, max(raw, 0.000001), 1.0);
	view.xyz /= view.w;
	vec3 way = normalize((INV_VIEW_MATRIX * vec4(view.xyz, 0.0)).xyz);
	float away = length(view.xyz);
	if (way.y > 0.001) {  // no further than the surface
		away = min(away, max(level - CAMERA_POSITION_WORLD.y, 0.0) / way.y);
	}
	float halvings = max(mix(blur.x, blur.y, 1.0 - exp(-away * blurs_by)) + log2(VIEWPORT_SIZE.y / 1080.0), 0.0);
	vec2 reach = exp2(halvings) * 0.5 / VIEWPORT_SIZE;
	vec3 sum = vec3(0.0);
	for (int x = -1; x <= 1; x++) {
		for (int y = -1; y <= 1; y++) {
			float weight = (2.0 - abs(float(x))) * (2.0 - abs(float(y))) / 16.0;
			sum += textureLod(screen, SCREEN_UV + vec2(float(x), float(y)) * reach, halvings).rgb * weight;
		}
	}
	vec3 near = round_here(SCREEN_UV, VIEWPORT_SIZE);
	vec3 clear = exp(-away / clear_to);
	ALBEDO = sum * clear + water_itself(way, CAMERA_POSITION_WORLD.y, near) * (1.0 - clear) * speckle(FRAGCOORD.xy);
}
