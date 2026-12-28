// How dark a cave is, for what is drawn far from the camera. The bounced light (SDFGI) is
// worked out on a grid that is coarser the further from the camera: beyond some 13 m its
// cells reach through the rock over a tunnel, so a tunnel's far end glows by daylight and
// goes dark as one comes near. So rock far away takes bounced light only by how far the
// sky is through the air (CaveDaylight). Near the camera nothing changes.
// Deep in a cave the engine is given no daylight to bounce, so none can leak: there what far rock throws
// back of a headlight is let be (cave_sunless, DayNight; 2026-12-26).

// Per texel: red the distance (1 is 64 m) times green, the share of it that is air.
// CaveDaylight sets these for the cave nearest the camera.
global uniform sampler3D cave_daylight : filter_linear, repeat_disable;
global uniform mat4 cave_daylight_place;  // the world to the picture, 0 to 1
global uniform bool cave_daylight_on;
global uniform float cave_sunless;  // 0 to 1

// Metres through the air to the open sky from a place in a cave; less than 0 where it is not known.
float cave_daylight_metres(vec3 at, vec3 normal) {
	vec3 uvw = (cave_daylight_place * vec4(at + normal, 1.0)).xyz;
	if (!cave_daylight_on || any(lessThan(uvw, vec3(0.0))) || any(greaterThan(uvw, vec3(1.0)))) {
		return -1.0;
	}
	vec2 seen = textureLod(cave_daylight, uvw, 0.0).rg;
	return seen.g > 0.02 ? seen.r / seen.g * 64.0 : 0.0;
}

// The share of the bounced light to take (AO), 0 to 1. normal: the world's, away from
// the rock; away: metres from the camera.
float cave_daylight_share(vec3 at, vec3 normal, float away) {
	float far = smoothstep(12.0, 20.0, away) * (1.0 - cave_sunless);
	if (far <= 0.0) {
		return 1.0;
	}
	float distant = max(cave_daylight_metres(at, normal), 0.0);
	float share = 1.0 - smoothstep(4.0, 24.0, distant);
	return mix(1.0, share * share, far);
}
