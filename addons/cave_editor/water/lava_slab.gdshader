// A slab of crust afloat on lava (LavaSlab): black and cracked as a CaveRoom's crust is (cave_rock.gdshader).
// Its cracks, or with the test textures the hollows of the photographed rock, glow the brighter the nearer
// the lava they are, so one sees it sink.
shader_type spatial;

#include "res://addons/cave_editor/water/lava.gdshaderinc"

uniform float level;  // the lava's (the world's y)
uniform vec2 pattern;  // where of all crust it is a piece
varying vec3 world;
varying vec3 own;

void vertex() {
	own = VERTEX;
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = own.xz + own.y * vec2(0.6, -0.4) + pattern;
	vec2 bent = p + (vec2(lava_noise(p * 0.7), lava_noise(p * 0.7 + 31.7)) - 0.5) * 1.6;
	float border = lava_plates(bent * 1.1, 0.0);
	float fine = lava_noise(p * 5.0) * 0.6 + lava_noise(p * 13.0) * 0.4;
	float over = world.y - level + (fine - 0.5) * 0.1;
	float crack = 1.0 - smoothstep(0.02, 0.12, border + fine * 0.04);
	vec3 made = vec3(0.075, 0.066, 0.064) * (0.4 + fine) * mix(0.3, 1.0, smoothstep(0.0, 0.16, border));
	float cold = 0.22;
	if (lava_pictured()) {
		vec4 more = texture(debug_lava_packed, p / LAVA_ROCK);
		made = lava_rock(p) * mix(1.0, more.a, 0.7);
		crack = 1.0 - smoothstep(0.1, 0.3, more.b);
		cold = 0.0;
	}
	float hot = mix(0.62, cold, smoothstep(0.08, 0.42, over)) * crack;
	hot = max(hot, 0.7 * (1.0 - smoothstep(0.0, 0.13, over)));
	ALBEDO = made;
	EMISSION = lava_color(hot * (0.9 + 0.1 * sin(TIME * 0.8 + pattern.x))) * smoothstep(0.1, 0.3, hot);
	ROUGHNESS = 1.0;
}
