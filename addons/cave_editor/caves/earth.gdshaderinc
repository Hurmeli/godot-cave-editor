// Where loose ground has gathered on a cave's floors (CaveEarth): red how much times green, the share of the
// value that is over a floor.
global uniform sampler3D cave_earth : filter_linear, repeat_disable;
global uniform mat4 cave_earth_place;  // the world to the picture, 0 to 1
global uniform bool cave_earth_on;

// How much there is at a place on rock that faces along `normal` (both the world's), 0 to 1.
float cave_earth_at(vec3 at, vec3 normal) {
	float level = smoothstep(0.72, 0.92, normal.y);
	if (!cave_earth_on || level <= 0.0) {
		return 0.0;
	}
	vec3 uvw = (cave_earth_place * vec4(at + vec3(0.0, 1.0, 0.0), 1.0)).xyz;
	if (any(lessThan(uvw, vec3(0.0))) || any(greaterThan(uvw, vec3(1.0)))) {
		return 0.0;
	}
	vec2 seen = textureLod(cave_earth, uvw, 0.0).rg;
	return seen.g > 0.02 ? seen.r / seen.g * level : 0.0;
}
