// What an eye in lava sees (only with damage off, or flying through rock).
shader_type spatial;
render_mode unshaded, depth_test_disabled, cull_disabled, fog_disabled;

#include "res://addons/cave_editor/water/lava.gdshaderinc"

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	ALBEDO = lava_color(0.62 + 0.25 * lava_noise(SCREEN_UV * 4.0 + TIME * 0.2));
}
