// A cloud of steam in a FogVolume (CaveSteam): thickest in its middle, nothing at its edge, torn, rising.
shader_type fog;

#include "res://addons/cave_editor/water/lava.gdshaderinc"

uniform float thick = 0.5;
uniform vec3 pale = vec3(0.0);  // light of its own, a little

float billows(vec3 p) {
	float low = floor(p.y);
	return mix(lava_noise(p.xz + low * 17.3), lava_noise(p.xz + (low + 1.0) * 17.3), smoothstep(0.0, 1.0, p.y - low));
}

void fog() {
	vec3 p = WORLD_POSITION - vec3(0.0, TIME * 1.1, 0.0);
	float torn = billows(p * 0.75) * 0.6 + billows(p * 1.9 + 7.0) * 0.4;
	vec3 off = (UVW - 0.5) * 2.0;
	DENSITY = thick * max(1.0 - dot(off, off), 0.0) * smoothstep(0.2, 0.75, torn) * 2.0;
	ALBEDO = vec3(1.0);
	EMISSION = pale;
}
