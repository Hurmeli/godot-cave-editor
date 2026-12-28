// What water does to what is seen through it by an eye that is under it (under_water.gdshader,
// and water.gdshader from below). Include it after `screen`, the picture.
uniform vec3 clear_to = vec3(1.7, 3.4, 3.8);  // metres each colour is seen through it
uniform vec3 murk : source_color = vec3(0.02, 0.06, 0.07);
uniform vec3 daylight = vec3(0.0);  // that falls on it; none in a cave
uniform float level = 0.0;
uniform float gathers = 2.0;  // how much of the light round here it takes up: more in a cave, where it is all there is

// The colour of the water itself, seen a long way through this way: by the day, less the deeper
// the eye and more toward the surface; and by the light of what is round here (`near`), which
// is all there is in a cave.
vec3 water_itself(vec3 way, float eye_height, vec3 near) {
	// Much of an evening's red stays above.
	vec3 falls = mix(vec3(dot(daylight, vec3(0.2, 0.7, 0.1))), daylight, 0.3);
	vec3 day = falls * exp(-max(level - eye_height, 0.0) / (clear_to * 3.0)) * mix(0.45, 1.5, smoothstep(-0.8, 0.9, way.y));
	return murk * (day * 3.0 + near * gathers);
}

// The light of what is round here, from the picture made very small. Smoothed over its few large
// squares, or a single light in the dark glows as a box.
vec3 round_here(vec2 uv, vec2 size) {
	const float SMALL = 7.0;  // halvings
	vec2 square = exp2(SMALL) / size;
	vec3 sum = vec3(0.0);
	for (int x = -2; x <= 2; x++) {
		for (int y = -2; y <= 2; y++) {
			vec2 off = vec2(float(x), float(y));
			sum += textureLod(screen, clamp(mix(vec2(0.5), uv, 0.5) + off * square, 0.0, 1.0), SMALL).rgb * exp(-0.5 * dot(off, off));
		}
	}
	return sum / 6.17;
}

// So even a colour shows its steps; a grain hides them.
float speckle(vec2 pixel) {
	return 1.0 + (fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715)))) - 0.5) * 0.03;
}
