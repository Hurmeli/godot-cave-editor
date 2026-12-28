// The surface of liquid lava (CaveLava): bright, with a dark skin on it that drifts, wrinkles
// and tears, bubbles that rise and burst, and the hotter the faster and steeper it runs.
shader_type spatial;
render_mode cull_disabled, unshaded, shadows_disabled;

#include "res://addons/cave_editor/water/lava.gdshaderinc"

uniform sampler2D pool : filter_linear, repeat_disable;  // how deep it is (metres); less than 0 beside that: not drawn
uniform vec2 pool_corner;  // where that lies in the world, and how large it is
uniform vec2 pool_size = vec2(1.0);
uniform bool flowing = false;
uniform bool cools = false;  // water runs into it: the depth's second part is 0 where it has a skin, 1 where it is hot
uniform sampler2D current : filter_linear, repeat_disable;  // x and z (m/s), how steep, how high
uniform sampler2D course : filter_linear, repeat_disable;  // how far along it is at its usual pace, and how far left of its middle (metres)
uniform float pace = 0.0;  // that pace (m/s), as slow as lava runs; 0: not known
uniform sampler2D shore : filter_linear, repeat_disable;  // how far its edge is (metres)
varying vec3 world;

// Still lava drifts all the same, all of it one way (m/s), swaying as far as this (metres) in eddies this
// wide; and its skin tears and closes, about so many times a second.
const vec2 DRIFTS = vec2(0.045, 0.025);
const float SWAYS = 2.4;
const float EDDIES = 7.0;
const float TURNS = 0.015;  // the eddies, as many times a second
const float TEARS = 0.02;
// Where it runs, its skin is drawn out along its way this many times.
const float DRAWN = 1.9;
// Bubbles: one at a time in each square this wide (metres), this large (metres).
const float BUBBLES = 2.6;
const float BUBBLE = 0.34;

// Along its shore it has cooled to a crust that holds on to the rock, so wide (metres; the least and the
// most), which creeps out and is torn off again by this much, so many times a second.
const vec2 CRUST = vec2(0.18, 0.62);
const float CREEPS = 0.25;
const float CREEPING = 0.04;

float layers(vec2 p) {
	return lava_noise(p) * 0.53 + lava_noise(p * 2.13 + 11.7) * 0.29 + lava_noise(p * 4.51 + 5.3) * 0.18;
}

// How hot the surface is at a place of its own, which drifts. No copy of it is ever faded into another:
// that showed as a pulse all over the lake. It changes by itself instead.
float heat_at(vec2 at) {
	vec2 bent = at + (vec2(lava_noise(at * 0.31), lava_noise(at * 0.31 + 31.7)) - 0.5) * 4.0;
	float fine = layers(bent * 1.7);
	float skin = smoothstep(0.42, 0.62, lava_alive(bent * 0.42, TEARS) * 0.6 + lava_noise(bent * 0.9 + 11.7) * 0.4 + (fine - 0.5) * 0.3);
	float torn = 1.0 - smoothstep(0.0, 0.16, lava_plates(bent * 0.75 + fine * 0.4, TEARS));
	return mix(0.72 + (fine - 0.5) * 0.7, max(0.06 + (fine - 0.4) * 0.35, torn * 0.62), skin);
}

// Where the surface at a place in still lava was carried from.
vec2 lies(vec2 at) {
	return at - DRIFTS * TIME + (vec2(lava_alive(at / EDDIES, TURNS), lava_alive(at / EDDIES + 23.0, TURNS)) - 0.5) * SWAYS;
}

// What a bubble does to the heat here: a dark dome with a bright foot, then a bright ring that opens.
float bubble(vec2 at) {
	vec2 cell = floor(at / BUBBLES);
	float lasts = 3.0 + 4.0 * lava_hash(cell + 3.0);
	float clock = TIME / lasts + lava_hash(cell + 9.0);
	float turn = floor(clock);
	float age = (clock - turn) * lasts;
	vec2 middle = (cell + 0.25 + 0.5 * vec2(lava_hash(cell + turn * 7.0), lava_hash(cell + turn * 7.0 + 91.0))) * BUBBLES;
	float large = BUBBLE * (0.35 + 0.65 * lava_hash(cell + turn * 3.0 + 41.0));
	float far = distance(at, middle) / large;
	if (age < 1.3) {
		float up = smoothstep(0.0, 1.3, age);
		return up * ((1.0 - smoothstep(0.55, 0.8, far)) * -0.25 + (1.0 - smoothstep(0.0, 0.3, abs(far - 0.95))) * 0.4);
	}
	float open = (age - 1.3) * 3.5;
	return exp(-open * 1.6) * (1.0 - smoothstep(0.0, 0.55, abs(far - 0.6 - open * 0.55))) * 0.7 + exp(-open * 3.0) * (1.0 - smoothstep(0.0, 0.9, far)) * 0.5;
}

// The crust along the shore, `off` metres from it: x how much of it there is here, y how far in it one is,
// from its torn side (0) to the rock (1), z how far beyond it (metres).
vec3 crust_at(vec2 at, float off, float runs) {
	float wide = mix(CRUST.x, CRUST.y, smoothstep(0.2, 0.8, lava_noise(at * 0.55 + 3.1)));
	wide += (lava_alive(at * 1.1 + 7.7, CREEPING) - 0.5) * CREEPS + (layers(at * 2.3) - 0.5) * 0.33;
	wide = max(wide * mix(1.0, 0.65, runs), 0.1);
	return vec3(1.0 - smoothstep(wide - 0.07, wide + 0.05, off), clamp(1.0 - off / wide, 0.0, 1.0), max(off - wide, 0.0));
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float deep = texture(pool, (world.xz - pool_corner) / pool_size).r;
	float heaves = (lava_noise(world.xz * 0.45 + vec2(TIME * 0.11, -TIME * 0.07)) - 0.5) * 0.16 * smoothstep(0.0, 1.2, deep);
	VERTEX.y += heaves;
	world.y += heaves;
}

void fragment() {
	vec2 uv = (world.xz - pool_corner) / pool_size;
	vec2 here = texture(pool, uv).rg;
	float runs = 0.0;
	float steep = 0.0;
	if (flowing) {
		if (here.g < 0.0) {
			discard;  // past the edge it falls from
		}
		vec4 here_runs = texture(current, uv);
		runs = pace > 0.0 ? smoothstep(0.05, 0.35, length(here_runs.xy)) : 0.0;
		steep = here_runs.b;
	}
	vec2 still = lies(world.xz);
	vec2 ran = still;
	float heat = runs < 1.0 ? heat_at(still) : 0.0;
	if (runs > 0.0) {
		// Along its course by when it was here: it draws out where it runs faster, and never starts anew.
		vec2 on = texture(course, uv).rg;
		ran = vec2((on.x - TIME * pace) / DRAWN, on.y);
		heat = mix(heat, heat_at(ran), runs);
	}
	heat += bubble(world.xz) * smoothstep(0.2, 0.8, here.r) * (1.0 - steep);
	heat = mix(heat, 0.62 + heat * 0.4, steep * 0.8);
	if (cools) {
		// Black plates, a dull glow between them; with the test textures in the hollows of the photographed rock.
		vec2 bent = world.xz + (vec2(lava_noise(world.xz * 0.6), lava_noise(world.xz * 0.6 + 31.7)) - 0.5) * 1.8;
		float skin = 1.0 - smoothstep(0.03, 0.16, lava_plates(bent * 0.7, 0.0) + layers(world.xz * 3.0) * 0.06);
		if (lava_pictured()) {
			skin = 1.0 - smoothstep(0.1, 0.42, texture(debug_lava_packed, world.xz / LAVA_ROCK).b + (layers(world.xz * 0.8) - 0.5) * 0.25);
		}
		float hot = smoothstep(0.1, 0.9, here.g + (layers(world.xz * 0.5) - 0.5) * 0.7);
		heat = mix(skin * 0.55, heat, hot);
	}
	vec3 rock = vec3(0.0);
	if (lava_pictured()) {
		// Its folds lie on the skin, lit by the glow round them, and the heat comes up between them.
		rock = mix(lava_rock(still), lava_rock(ran), runs);
		heat += (0.2 - sqrt(rock.g)) * 1.5;  // half of the picture is darker than that
		rock *= vec3(2.6, 0.62, 0.25) * (1.0 - smoothstep(0.15, 0.5, heat));
	}
	// Its shore: the nearer, the cooler; here and there a tear that glows, then the crust, red where it is
	// torn and black on to the rock. All of it by the heat: the light itself darkened, yellow turned olive.
	float off = texture(shore, uv).r;
	if (off < 1.9) {
		vec3 crust = crust_at(world.xz, off, max(runs, steep));
		heat = clamp(heat, 0.0, 1.0) - 0.3 * (1.0 - smoothstep(0.1, 1.25, off));
		float torn = smoothstep(0.35, 0.7, lava_alive(world.xz * 0.8 + 41.0, CREEPING));
		heat = mix(heat, max(heat, 0.72), (1.0 - smoothstep(0.0, 0.22, crust.z)) * mix(0.1, 0.9, torn));
		float fine = lava_noise(world.xz * 5.0) * 0.6 + lava_noise(world.xz * 13.0) * 0.4;
		vec2 bent = world.xz + (vec2(lava_noise(world.xz * 0.9), lava_noise(world.xz * 0.9 + 31.7)) - 0.5) * 1.2;
		float border = lava_plates(bent * 1.6, 0.0);
		float cools_to = 1.0 - smoothstep(0.0, 0.6, crust.y + (fine - 0.5) * 0.4);
		float crack = 1.0 - smoothstep(0.02, 0.15, border + fine * 0.05);
		heat = mix(heat, max(cools_to * mix(0.12, 0.4, torn), crack * mix(0.18, 0.55, cools_to)), crust.x);
		// Unshaded, so it is as light, and as red, as the lamps over the lava would make it.
		vec3 cold = (lava_pictured() ? lava_rock(world.xz) * vec3(0.8, 0.13, 0.02) : vec3(0.085, 0.014, 0.002) * (0.3 + fine)) * mix(0.3, 1.0, smoothstep(0.0, 0.18, border));
		rock = mix(rock, cold, crust.x);
	}
	vec3 seen = lava_color(clamp(heat, 0.0, 1.0)) + rock;
	ALBEDO = seen;
}
