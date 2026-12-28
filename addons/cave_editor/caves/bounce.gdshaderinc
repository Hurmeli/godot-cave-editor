// The light of a cave's crystals and lava that its rock throws back (CaveBounce): baked, so it is the same
// from near and far and never comes through rock. As light of its own (EMISSION): the engine's bounced
// light would take the place of what is given as ambient light.

// Per value: the light from all sides, and in alpha the share of it that is air, which it is multiplied by;
// and which side it comes from, and in alpha how near the nearest crystal is.
global uniform sampler3D cave_bounce : filter_linear, repeat_disable;
global uniform sampler3D cave_bounce_ways : filter_linear, repeat_disable;
global uniform mat4 cave_bounce_place;  // the world to the picture, 0 to 1
global uniform bool cave_bounce_on;

// How much of it falls on something at a place on rock that faces along `normal`, and there itself along
// `facing` (the world's). `perspective`:
// the projection's last number, 1 where the engine looks at the rock for its own bounced light: that is
// not to throw this back a second time.
vec3 cave_bounce_light(vec3 at, vec3 normal, vec3 facing, float perspective) {
	if (!cave_bounce_on || perspective > 0.5) {
		return vec3(0.0);
	}
	vec3 uvw = (cave_bounce_place * vec4(at + normal, 1.0)).xyz;
	if (any(lessThan(uvw, vec3(0.0))) || any(greaterThan(uvw, vec3(1.0)))) {
		return vec3(0.0);
	}
	vec4 light = textureLod(cave_bounce, uvw, 0.0);
	if (light.a < 0.02) {
		return vec3(0.0);
	}
	vec3 way = textureLod(cave_bounce_ways, uvw, 0.0).rgb / light.a * 2.0 - 1.0;
	return light.rgb / light.a * max(1.0 + 2.0 * dot(way, facing), 0.0);
}

// How far the nearest crystal is from a place on rock (metres), CRYSTALS_KNOWN if further.
const float CRYSTALS_KNOWN = 8.0;

float cave_crystal_off(vec3 at, vec3 normal) {
	vec3 uvw = (cave_bounce_place * vec4(at + normal, 1.0)).xyz;
	if (!cave_bounce_on || any(lessThan(uvw, vec3(0.0))) || any(greaterThan(uvw, vec3(1.0)))) {
		return CRYSTALS_KNOWN;
	}
	float air = textureLod(cave_bounce, uvw, 0.0).a;
	return air < 0.02 ? CRYSTALS_KNOWN : CRYSTALS_KNOWN * (1.0 - textureLod(cave_bounce_ways, uvw, 0.0).a / air);
}
