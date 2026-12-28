// What lava looks like by how hot it is (CaveLava, LavaFall's column, cooled lava): 0 a dark skin,
// 1 fresh from below. Its own light, so nothing else lights it. Hardly any blue, and not too bright: the
// tonemapping (AgX) pales what is bright. What it still takes, ColourLook gives back.

float lava_hash(vec2 p) {
	uvec2 q = uvec2(ivec2(p) + ivec2(1 << 20));
	uint n = q.x * 1597334673u ^ q.y * 3812015801u;
	n = (n ^ (n >> 15u)) * 2246822519u;
	return float((n ^ (n >> 13u)) & 65535u) / 65535.0;
}

float lava_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = p - cell;
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(lava_hash(cell), lava_hash(cell + vec2(1.0, 0.0)), f.x), mix(lava_hash(cell + vec2(0.0, 1.0)), lava_hash(cell + vec2(1.0, 1.0)), f.x), f.y);
}

// The same, alive: every corner of it swells and sinks by itself, some `turns` times a second, so that it
// changes everywhere a little and nowhere all at once.
float lava_alive(vec2 p, float turns) {
	vec2 cell = floor(p);
	vec2 f = p - cell;
	f = f * f * (3.0 - 2.0 * f);
	vec4 n = vec4(lava_hash(cell), lava_hash(cell + vec2(1.0, 0.0)), lava_hash(cell + vec2(0.0, 1.0)), lava_hash(cell + vec2(1.0, 1.0)));
	n = 0.5 + 0.42 * sin(TAU * (n * 7.0 + TIME * turns * (0.6 + 0.8 * fract(n * 13.0))));
	return mix(mix(n.x, n.y, f.x), mix(n.z, n.w, f.x), f.y);
}

// How near a border between plates of the skin: 0 on it. They shoulder each other about, `turns` times a
// second.
float lava_plates(vec2 p, float turns) {
	vec2 cell = floor(p);
	float first = 8.0;
	float second = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 c = cell + vec2(float(i), float(j));
			vec2 n = vec2(lava_hash(c), lava_hash(c + 57.0));
			vec2 to = c + (turns > 0.0 ? 0.5 + 0.42 * sin(TAU * (n * 5.0 + TIME * turns * (0.6 + 0.8 * n.yx))) : n) - p;
			float far = dot(to, to);
			if (far < first) {
				second = first;
				first = far;
			} else if (far < second) {
				second = far;
			}
		}
	}
	return sqrt(second) - sqrt(first);
}

// The test textures (V, Game.DEBUG_LAVA): a photograph of lava rock in place of what is made here.
global uniform int debug_surface;
global uniform int debug_lava;  // 1: it is there
global uniform sampler2D debug_lava_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
global uniform sampler2D debug_lava_packed : hint_default_black, filter_linear_mipmap_anisotropic, repeat_enable;
const float LAVA_ROCK = 3.0;  // metres a repeat

bool lava_pictured() {
	return debug_surface == 2 && debug_lava == 1;
}

vec3 lava_rock(vec2 p) {
	return texture(debug_lava_texture, p / LAVA_ROCK).rgb;
}

vec3 lava_color(float heat) {
	vec3 skin = vec3(0.022, 0.004, 0.002);
	vec3 dull = vec3(0.3, 0.014, 0.0);
	vec3 hot = vec3(2.1, 0.34, 0.0);
	vec3 fresh = vec3(4.6, 1.9, 0.05);
	vec3 seen = mix(skin, dull, smoothstep(0.05, 0.35, heat));
	seen = mix(seen, hot, smoothstep(0.3, 0.65, heat));
	return mix(seen, fresh, smoothstep(0.65, 1.0, heat));
}
