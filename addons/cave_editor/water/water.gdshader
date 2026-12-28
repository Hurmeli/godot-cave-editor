// The surface of still water (CaveWaterBody): what lies under it, bent and darker with
// depth; what it mirrors, found by a ray over the picture, the engine's sky where that finds
// nothing; waves by the wind, and the rings of whoever moves in it (CaveRipples).
shader_type spatial;
// It writes its depth: of one river the parts further off, a fall's face and what runs below it, were
// painted over the edge in front of them.
render_mode cull_disabled, depth_draw_always;


uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap, repeat_disable;
#include "res://addons/cave_editor/water/under_water.gdshaderinc"
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D pool : filter_linear, repeat_disable;  // how deep it is (metres), how much of the waves runs there
uniform vec2 pool_corner;  // where that lies in the world, and how large it is
uniform vec2 pool_size = vec2(1.0);
uniform sampler2D ripples : filter_linear, repeat_disable;  // height, speed, foam
uniform vec2 ripples_corner;
uniform float ripples_side = 0.0;  // 0: none
uniform float waves = 0.0;  // metres, about, from trough to crest
uniform float now = 0.0;  // seconds
uniform float rain = 0.0;  // 0 to 1
uniform bool eye_under = false;  // the camera is in this water
uniform bool flowing = false;  // a river
uniform sampler2D current : filter_linear, repeat_disable;  // x and z (m/s), how white, how high
// The body of whoever looks, from the head to the feet: seen as it is, not bent.
uniform bool own_here = false;
uniform vec3 own_head;
uniform vec3 own_feet;
// How far each colour is seen down into it from above (metres): less than under it, in a cave.
uniform vec3 clear_down = vec3(1.7, 3.4, 3.8);
uniform float open_sky = 1.0;  // 0 in a cave: the engine would light it by the sky, and mirror it
varying vec3 world;
varying vec2 incline;  // the slope of a river's surface
varying float glint_far;
varying float glints;  // how much of the light's own mirror image

// The waves: the way each goes, its length (metres), its share. Up and down only, so that a
// script can work out the same surface (CaveWaterBody.wave_at, SWELL: keep them alike). They go about the
// wind's way (0.8, 0.6), fanned out: two at right angles made squares.
const vec4 WAVES[7] = { vec4(0.91, 0.42, 9.0, 0.3), vec4(0.49, 0.87, 6.1, 0.22), vec4(1, -0.02, 4.3, 0.17), vec4(0.7, 0.72, 2.9, 0.12),
		vec4(0.11, 0.99, 1.9, 0.09), vec4(0.99, 0.17, 1.25, 0.06), vec4(-0.15, 0.99, 0.8, 0.04) };
const int STEPS = 40;
// The sun or the moon in it: no brighter than this, of its light, and wider the further off, where
// waves too small to see spread it.
const float GLINT = 1.6;
// Raindrops' rings, three grids of them over each other: a cell takes one drop after another, each
// somewhere else in it. How wide a cell is (metres), how many drops it takes in a second.
const vec2 RAINS[3] = { vec2(0.75, 1.1), vec2(0.53, 1.4), vec2(0.38, 1.8) };
// Rings are drawn up to here (metres off), the second time as many times larger and fewer, for further
// off, where the small ones would only flicker (three times as far as the 16 m it was).
const vec2 RINGS_TO = vec2(7.0, 20.0);
const vec2 LARGE_RINGS_FROM = vec2(6.0, 18.0);
const vec2 LARGE_RINGS_TO = vec2(30.0, 55.0);
const float LARGE_RINGS = 2.4;
const vec2 GLINT_ROUGH = vec2(0.07, 0.22);
// Own arms reach this far from that line, and past the second it is bent as all else (metres).
const vec2 OWN = vec2(0.95, 1.25);
// In a cave, where no sky shows the surface, a thin film on it does: how much of it at most, and how
// fast it drifts on still water (m/s).
const float FILM = 0.3;
const float DRIFTS = 0.04;
// White water is lit by so much of the day round it, and not by the engine's bounced light: that is read
// from the rock behind the water, whose every dent it then shows (a fall looked broken by it).
const float WHITE_LIT = 0.6;
// Water this steep falls (its slope): white all over, and it frays at its sides (so deep, in metres)
// instead of ending in a straight edge of glass.
const vec2 FALLING = vec2(1.0, 2.4);
// Already bending down to it (its slope) it ends where it is not deep, or it stands out over the edge's rock.
const vec2 BENDING = vec2(0.25, 0.7);
const vec2 FRAYS = vec2(0.55, 0.3);

float hash(vec2 p) {
	uvec2 q = uvec2(ivec2(p) + ivec2(1 << 20));
	uint n = q.x * 1597334673u ^ q.y * 3812015801u;
	n = (n ^ (n >> 15u)) * 2246822519u;
	return float((n ^ (n >> 13u)) & 65535u) / 65535.0;
}

float noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = p - cell;
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(cell), hash(cell + vec2(1.0, 0.0)), f.x), mix(hash(cell + vec2(0.0, 1.0)), hash(cell + vec2(1.0, 1.0)), f.x), f.y);
}

// `finest`: waves shorter than this are left out (far off they would only flicker).
float wave_height(vec2 at, float finest) {
	float up = 0.0;
	// No crest is straight or as high all along: the water's plan is bent, slowly from place to place.
	vec2 bend = vec2(sin(at.y * 0.19 + 1.3 * sin(at.x * 0.11)), sin(at.x * 0.16 + 1.7 + 1.1 * sin(at.y * 0.13)));
	at += bend * 1.6;
	for (int k = 0; k < 7; k++) {
		float n = TAU / WAVES[k].z;
		float phase = dot(at, normalize(WAVES[k].xy)) * n - sqrt(9.8 * n) * now;
		up += (exp(sin(phase) - 1.0) - 0.45) * WAVES[k].w * smoothstep(finest, finest * 2.0, WAVES[k].z)
				* (1.0 + 0.45 * (k % 2 == 0 ? bend.x : -bend.y));
	}
	return up * waves;
}

float deep_at(vec2 at) {
	return texture(pool, (at - pool_corner) / pool_size).r;
}

float open_at(vec2 at) {
	return texture(pool, (at - pool_corner) / pool_size).g;
}

// Broken water, 0 to 1.
float chop(vec2 at) {
	return noise(at * 1.6) * 0.55 + noise(at * 4.1 + 7.3) * 0.45;
}

// The film: in patches on still water,
float film(vec2 at) {
	at += (vec2(noise(at * 0.9), noise(at * 0.9 + 17.0)) - 0.5) * 1.4;  // or the noise's squares show
	float lies = noise(at * 3.1) * 0.5 + noise(vec2(at.x * 0.8 - at.y * 0.6, at.x * 0.6 + at.y * 0.8) * 7.3) * 0.3 + noise(at * 17.0 + 3.1) * 0.2;
	return smoothstep(0.42, 0.86, lies) * smoothstep(0.3, 0.7, noise(at * 0.45 + 9.0));
}

// and drawn out into streaks along a current.
float streaks(vec2 at, vec2 way) {
	float drawn = 0.0;
	at = vec2(at.x * 0.8 - at.y * 0.6, at.x * 0.6 + at.y * 0.8) * 6.7;
	way = vec2(way.x * 0.8 - way.y * 0.6, way.x * 0.6 + way.y * 0.8) * 0.47;
	for (int k = -7; k <= 7; k++) {  // in steps shorter than what it draws out, or that shows as beads
		drawn += noise(at + way * float(k)) * (8.0 - abs(float(k)));
	}
	return smoothstep(0.46, 0.66, drawn / 64.0) * 1.2;
}

// 0 at one's own body, 1 away from it.
float off_own(vec3 at) {
	if (!own_here) {
		return 1.0;
	}
	vec3 line = own_feet - own_head;
	float along = clamp(dot(at - own_head, line) / max(dot(line, line), 0.01), 0.0, 1.0);
	return smoothstep(OWN.x, OWN.y, distance(at, own_head + line * along));
}

vec3 rings_at(vec2 at) {
	vec2 uv = (at - ripples_corner) / max(ripples_side, 0.01);
	if (ripples_side <= 0.0 || any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
		return vec3(0.0);
	}
	return textureLod(ripples, uv, 0.0).rgb;
}

// The slope raindrops give the surface, and how white it is there: where one lands, and on the rings.
// `large`: times as large as they are.
vec3 raindrops(vec2 at, float large) {
	at /= large;
	vec3 all = vec3(0.0);
	for (int k = 0; k < 3; k++) {
		float side = RAINS[k].x;
		float turned = float(k) * 0.9 + 0.3;
		mat2 turn = mat2(vec2(cos(turned), sin(turned)), vec2(-sin(turned), cos(turned)));
		vec2 p = turn * at / side;
		vec2 cell = floor(p);
		float time = now * RAINS[k].y + hash(cell + float(k) * 71.0);
		float drop = mod(floor(time), 1024.0);
		float age = fract(time);
		vec2 own = cell + vec2(drop * 37.0, drop * 91.0) + float(k) * 13.0;
		if (hash(own) > rain) {
			continue;
		}
		vec2 way = (p - cell - vec2(0.3) - 0.4 * vec2(hash(own + 5.0), hash(own + 9.0))) * side;
		float far = length(way);
		float edge = age * 0.3 * side;
		float off = (far - edge) / (0.008 + 0.014 * age);
		float left = (1.0 - age) * smoothstep(0.0, 0.08, age);
		all.xy += (way * turn) / max(far, 0.004) * sin(off * 1.8) * exp(-off * off * 0.5) * left * 0.9;
		all.z = max(all.z, max(exp(-far * far / 0.00012) * smoothstep(0.14, 0.02, age), 0.3 * exp(-off * off * 1.5) * left * left));
	}
	return all;
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float up = wave_height(world.xz, 0.0) * smoothstep(0.0, 1.5, deep_at(world.xz)) * open_at(world.xz);
	incline = NORMAL.xz / max(NORMAL.y, 0.05);
	if (flowing) {  // white water stands in humps
		vec4 here = texture(current, (world.xz - pool_corner) / pool_size);
		up += here.b * 0.22 * (noise(world.xz * 0.9 + vec2(now * 0.7, -now * 0.5)) - 0.5) * smoothstep(0.0, 0.5, deep_at(world.xz));
	}
	VERTEX.y += up;
	world.y += up;
}

vec3 seen(vec2 uv, float raw, mat4 inverse_projection) {
	vec4 at = inverse_projection * vec4(uv * 2.0 - 1.0, raw, 1.0);
	return at.xyz / at.w;
}

// The picture at `uv`, softer by this many halvings.
vec3 soft(vec2 uv, float halvings, vec2 pixel) {
	return (textureLod(screen, uv + pixel * vec2(0.5, 0.25), halvings).rgb + textureLod(screen, uv + pixel * vec2(-0.25, 0.5), halvings).rgb
			+ textureLod(screen, uv + pixel * vec2(-0.5, -0.25), halvings).rgb + textureLod(screen, uv + pixel * vec2(0.25, -0.5), halvings).rgb) * 0.25;
}

// What the surface mirrors downward to an eye under it: the bed and what stands on it, where the
// picture has it, else the water itself.
vec3 mirrored_below(vec3 from, vec3 way, vec3 itself, mat4 projection, mat4 inverse_projection, vec2 pixel) {
	float here = 0.0;
	float reach = 0.4;
	vec2 hit = vec2(-1.0);
	float far = 0.0;
	for (int k = 0; k < 14; k++) {
		here += reach;
		vec3 at = from + way * here;
		vec4 clip = projection * vec4(at, 1.0);
		vec2 uv = clip.xy / clip.w * 0.5 + 0.5;
		if (at.z > -0.05 || any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
			break;
		}
		vec3 there = seen(uv, textureLod(scene_depth, uv, 0.0).r, inverse_projection);
		if (there.z > at.z) {
			bool met = there.z - at.z < reach * 2.0 + 0.6;
			if (met || hit.x < 0.0) {  // or passed behind it: that will do if nothing is met
				hit = uv;
				far = here;
			}
			if (met) {  // between this step and the last: nearer, or the steps show as terraces
				float before = here - reach;
				for (int n = 0; n < 5; n++) {
					float middle = (before + far) * 0.5;
					vec3 point = from + way * middle;
					clip = projection * vec4(point, 1.0);
					uv = clip.xy / clip.w * 0.5 + 0.5;
					if (seen(uv, textureLod(scene_depth, uv, 0.0).r, inverse_projection).z > point.z) {
						far = middle;
						hit = uv;
					} else {
						before = middle;
					}
				}
				break;
			}
		}
		reach *= 1.22;
	}
	if (hit.x < 0.0) {
		return itself;
	}
	vec2 edge = smoothstep(vec2(0.0), vec2(0.15), hit) * smoothstep(vec2(0.0), vec2(0.15), 1.0 - hit);
	vec3 clear = exp(-far / clear_to) * edge.x * edge.y;
	return soft(hit, 3.5, pixel * 11.0) * clear + itself * (1.0 - clear);
}

void fragment() {
	if (open_at(world.xz) < 0.0) {
		discard;  // past the edge it falls from (WaterFall), or over lava (CaveSteam)
	}
	float far_off = -VERTEX.z;
	float deep = deep_at(world.xz);
	float calm = smoothstep(0.0, 1.5, deep);
	// The slope of the surface, by two points of it either way.
	float e = max(0.06, far_off * 0.004);
	float finest = far_off * 0.012;
	vec2 east = vec2(e, 0.0);
	vec2 south = vec2(0.0, e);
	vec2 slope = vec2(wave_height(world.xz - east, finest) - wave_height(world.xz + east, finest),
			wave_height(world.xz - south, finest) - wave_height(world.xz + south, finest)) * mix(0.25, 1.0, calm) * open_at(world.xz) / (2.0 * e);
	float r = 0.0625;
	vec3 rings = rings_at(world.xz);
	// None at the very edge, where they end at once.
	slope += smoothstep(0.02, 0.25, deep) * vec2(rings_at(world.xz - vec2(r, 0.0)).r - rings_at(world.xz + vec2(r, 0.0)).r,
			rings_at(world.xz - vec2(0.0, r)).r - rings_at(world.xz + vec2(0.0, r)).r) / (2.0 * r);
	// A river carries its surface along: the same broken water twice, each let go of and taken up
	// again in turn, so that neither is drawn out for long.
	float white = 0.0;
	float on_it = 0.0;
	float runs = 0.0;
	float strand = 1.0;  // how light the white water is here
	float frays = 1.0;
	float falling = 0.0;
	float bending = 0.0;
	if (flowing) {
		vec4 here = texture(current, (world.xz - pool_corner) / pool_size);
		float speed = length(here.xy);
		slope += incline;
		vec3 face = cross(dFdx(world), dFdy(world));  // as steep as it is drawn, at the fall's sides too
		float steep = max(length(incline), length(face.xz) / max(abs(face.y), 1e-6));
		falling = smoothstep(FALLING.x, FALLING.y, steep);
		bending = smoothstep(BENDING.x, BENDING.y, length(incline));
		frays = 1.0 - max(falling, bending);
		if (speed > 0.02 || here.b > 0.02) {
			float turns = 0.5;
			float first = fract(now * turns);
			float second = fract(first + 0.5);
			float share = abs(first * 2.0 - 1.0);
			vec2 a = world.xz - here.xy * (first - 0.5) / turns;
			vec2 b = world.xz - here.xy * (second - 0.5) / turns + vec2(37.3, 11.7);
			float d = max(0.05, far_off * 0.004);
			float middle = mix(chop(a), chop(b), share);
			vec2 broken = middle - vec2(mix(chop(a + vec2(d, 0.0)), chop(b + vec2(d, 0.0)), share), mix(chop(a + vec2(0.0, d)), chop(b + vec2(0.0, d)), share));
			slope += broken / d * (0.02 * smoothstep(0.0, 0.4, speed) + 0.035 * min(speed, 3.0) + 0.09 * here.b) * smoothstep(0.0, 0.4, deep) / (1.0 + far_off * 0.03);
			float torn = mix(noise(a * 2.3) * 0.5 + noise(a * 7.0) * 0.3 + noise(a * 19.0) * 0.2, noise(b * 2.3) * 0.5 + noise(b * 7.0) * 0.3 + noise(b * 19.0) * 0.2, share);
			float whole = max(clamp(here.b + 0.12 * smoothstep(1.2, 2.6, speed), 0.0, 1.0), falling);
			strand = mix(0.72, 1.04, smoothstep(0.3, 0.68, mix(torn, mix(noise(a * 9.0), noise(b * 9.0), share), 0.45)));
			frays = mix(1.0, smoothstep(0.0, FRAYS.y, deep - FRAYS.x * (1.0 - torn) * mix(0.5, 1.0, falling)), max(falling, bending));
			white = smoothstep(0.72 - whole * 0.6, 0.98 - whole * 0.5, torn) * smoothstep(0.0, 0.2, whole);
			if (open_sky < 1.0 && speed > 0.03) {
				runs = smoothstep(0.03, 0.3, speed);
				on_it = mix(streaks(a, here.xy / speed), streaks(b, here.xy / speed), share) * runs;
			}
		}
	}
	if (open_sky < 1.0 && runs < 1.0) {
		on_it += film(world.xz + vec2(DRIFTS, DRIFTS * 0.6) * now) * (1.0 - runs);
	}
	on_it *= FILM * (1.0 - open_sky) * smoothstep(0.02, 0.3, deep) / (1.0 + far_off * 0.04);
	float landing = 0.0;
	vec3 drops = vec3(0.0);
	if (rain > 0.0 && far_off < RINGS_TO.y) {
		drops = raindrops(world.xz, 1.0) * smoothstep(RINGS_TO.y, RINGS_TO.x, far_off);
	}
	if (rain > 0.0 && far_off > LARGE_RINGS_FROM.x && far_off < LARGE_RINGS_TO.y) {
		drops += raindrops(world.xz + 31.7, LARGE_RINGS) * smoothstep(LARGE_RINGS_FROM.x, LARGE_RINGS_FROM.y, far_off) * smoothstep(LARGE_RINGS_TO.y, LARGE_RINGS_TO.x, far_off);
	}
	if (rain > 0.0) {
		if (flowing) {  // a current tears them
			drops *= smoothstep(1.4, 0.3, length(texture(current, (world.xz - pool_corner) / pool_size).xy));
		}
		slope += drops.xy;
		landing = drops.z;
	}
	vec3 up = normalize(vec3(slope.x, 1.0, slope.y));
	vec3 normal = normalize((VIEW_MATRIX * vec4(up, 0.0)).xyz);
	vec3 eye = normalize(-VERTEX);
	bool under = eye_under;  // not by FRONT_FACING: far off one sees crests from their other side
	if (under) {
		normal = -normal;
	}
	normal = normalize(mix(normal, eye, max(0.02 - dot(normal, eye), 0.0)));  // never turned away
	// What is seen through it, bent by the surface; not what stands in front of the water.
	float bends_it = own_here ? off_own((INV_VIEW_MATRIX * vec4(seen(SCREEN_UV, textureLod(scene_depth, SCREEN_UV, 0.0).r, INV_PROJECTION_MATRIX), 1.0)).xyz) : 1.0;
	vec2 bent = SCREEN_UV + up.xz * vec2(1.0, -1.0) * 0.35 / max(far_off, 1.0) * bends_it;
	vec3 behind = seen(bent, textureLod(scene_depth, bent, 0.0).r, INV_PROJECTION_MATRIX);
	if (behind.z > VERTEX.z || own_here && bends_it > 0.5 && off_own((INV_VIEW_MATRIX * vec4(behind, 1.0)).xyz) < 0.5) {
		bent = SCREEN_UV;
		behind = seen(bent, textureLod(scene_depth, bent, 0.0).r, INV_PROJECTION_MATRIX);
	}
	float through = under ? 0.0 : distance(behind, VERTEX);
	vec3 clear = exp(-through * frays / clear_down);
	vec3 below = textureLod(screen, bent, 0.0).rgb * clear;
	float fresnel = 0.02 + 0.98 * pow(1.0 - clamp(dot(normal, eye), 0.0, 1.0), 5.0);
	// What it mirrors: a ray over the picture. Passing behind something, it goes on, but should it
	// find nothing else, that is what it mirrors.
	vec3 mirrored = vec3(0.0);
	float found = 0.0;
	if (!under) {
		// Never down into the water: a steep wave far off mirrors what is low, not what is under it.
		vec3 way = (INV_VIEW_MATRIX * vec4(reflect(-eye, normal), 0.0)).xyz;
		way.y = abs(way.y);
		way = normalize((VIEW_MATRIX * vec4(way, 0.0)).xyz);
		float reach = max(0.15, far_off * 0.012);
		float before = 0.0;
		float jitter = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
		vec2 passed = vec2(-1.0);
		vec2 hit = vec2(-1.0);
		for (int k = 0; k < STEPS; k++) {
			float here = reach * (1.0 + jitter * 0.12);
			vec3 at = VERTEX + way * here;
			if (at.z > -0.05) {
				break;
			}
			vec4 clip = PROJECTION_MATRIX * vec4(at, 1.0);
			vec2 uv = clip.xy / clip.w * 0.5 + 0.5;
			if (uv.y < 0.0 || uv.y > 1.0) {
				break;
			}
			uv.x = clamp(uv.x, 0.004, 0.996);  // what is beside the picture goes on as it is at its edge
			vec3 there = seen(uv, textureLod(scene_depth, uv, 0.0).r, INV_PROJECTION_MATRIX);
			// Nothing under the water: that is what is seen through it.
			if (there.z > at.z && (INV_VIEW_MATRIX * vec4(there, 1.0)).y > (flowing ? world.y - 0.1 : level)) {
				if (there.z - at.z < (here - before) * 1.5 + 0.4) {
					float low = before;
					float high = here;
					for (int n = 0; n < 5; n++) {
						float middle = (low + high) * 0.5;
						at = VERTEX + way * middle;
						clip = PROJECTION_MATRIX * vec4(at, 1.0);
						uv = clip.xy / clip.w * 0.5 + 0.5;
						uv.x = clamp(uv.x, 0.004, 0.996);
						if (seen(uv, textureLod(scene_depth, uv, 0.0).r, INV_PROJECTION_MATRIX).z > at.z) {
							high = middle;
						} else {
							low = middle;
						}
					}
					hit = uv;
					break;
				}
				if (there.z < VERTEX.z) {  // what stands nearer than the water is not mirrored here
					passed = uv;
				}
			}
			before = here;
			reach *= 1.19;
		}
		if (hit.x < 0.0) {
			hit = passed;
			// The sky, where the picture has it: with its clouds, which the engine's own lacks.
			vec4 clip = PROJECTION_MATRIX * vec4(way, 0.0);
			vec2 uv = clip.xy / clip.w * 0.5 + 0.5;
			uv.x = clamp(uv.x, 0.004, 0.996);
			if (clip.w > 0.0 && uv.y > 0.0 && uv.y < 1.0 && textureLod(scene_depth, uv, 0.0).r <= 0.0) {
				hit = uv;
			}
		}
		if (hit.x >= 0.0) {
			found = smoothstep(0.0, 0.08, hit.y) * smoothstep(0.0, 0.08, 1.0 - hit.y);
			mirrored = min(rain > 0.0 ? soft(hit, 3.0 * rain, 5.0 * rain / VIEWPORT_SIZE) : textureLod(screen, hit, 0.0).rgb, vec3(4.0));
		}
	}
	float shore = under ? 1.0 : smoothstep(0.0, mix(0.1, 0.05, falling), through) * frays;
	if (max(falling, bending) > 0.5 && shore < 0.12) {
		discard;  // or it lies on the rock as a pane of glass
	}
	// Foam: where the water is churned, and a thin line of it along a shore with waves.
	vec2 drift = up.xz * 0.3 + vec2(0.05, -0.03) * now;
	float grain = 0.6 * noise(world.xz * 14.0 + drift) + 0.4 * noise(world.xz * 37.0 - drift);
	float line = smoothstep(0.12, 0.0, max(deep, 0.0) - wave_height(world.xz, 0.2) * 0.5) * smoothstep(0.03, 0.25, waves);
	float foam = clamp(smoothstep(0.35, 0.75, rings.b * 0.55 + grain * 0.6 - 0.12) * smoothstep(0.02, 0.2, rings.b) * 0.65
			+ line * smoothstep(0.35, 0.8, grain) * 0.5, 0.0, 0.75) * shore;
	foam = max(max(foam, white * 0.9 * shore), max(landing * 0.6, on_it * shore));
	NORMAL = normal;
	vec3 whitest = vec3(0.75) * strand;
	ALBEDO = mix(murk * (1.0 - clear.g) * shore, whitest, foam);
	ROUGHNESS = mix(0.06, 0.8, foam);
	SPECULAR = 0.36 * (1.0 - found) * shore * (1.0 - foam);  // 0.02 straight on, all of it at a low angle
	AO = open_sky * (1.0 - foam);  // of the sky's light and its mirror image only
	AO_LIGHT_AFFECT = 0.0;
	EMISSION = mix(below, mirrored * found, fresnel * shore) * (1.0 - foam) + whitest * daylight * (WHITE_LIT * foam * open_sky);
	if (under) {
		// From below: out through it straight up, and at a low angle a mirror of the water.
		float up_through = clamp(dot(normal, eye), 0.0, 1.0);
		float bends = 1.77 * (1.0 - up_through * up_through);  // the sine outside, squared
		float mirrors = bends >= 1.0 ? 1.0 : 0.02 + 0.98 * pow(1.0 - sqrt(1.0 - bends), 5.0);
		vec3 way = (INV_VIEW_MATRIX * vec4(-eye, 0.0)).xyz;
		vec3 near = round_here(SCREEN_UV, VIEWPORT_SIZE);
		vec3 clear_here = exp(-length(VERTEX) / clear_to);
		vec3 itself = water_itself(way, CAMERA_POSITION_WORLD.y, near);
		vec2 pixel = 1.0 / VIEWPORT_SIZE;
		vec3 out_there = soft(bent, 1.5, pixel * 3.0);
		vec3 down_way = reflect(-eye, normal);
		vec3 below_it = mirrors < 0.03 ? vec3(0.0) : mirrored_below(VERTEX, down_way, water_itself(vec3(way.x, -way.y, way.z), CAMERA_POSITION_WORLD.y, near),
				PROJECTION_MATRIX, INV_PROJECTION_MATRIX, pixel);
		ALBEDO = vec3(0.0);
		SPECULAR = 0.0;
		EMISSION = mix(out_there, below_it, mirrors) * clear_here + itself * (1.0 - clear_here) * speckle(FRAGCOORD.xy);
	}
	glint_far = far_off;
	glints = under ? 0.0 : shore * (1.0 - foam) * (1.0 - found);
}

void light() {
	float facing = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	DIFFUSE_LIGHT += facing * ATTENUATION * LIGHT_COLOR / PI;
	vec3 half_way = normalize(VIEW + LIGHT);
	float a = mix(GLINT_ROUGH.x, GLINT_ROUGH.y, smoothstep(5.0, 120.0, glint_far));
	a *= a;
	float h = clamp(dot(NORMAL, half_way), 0.0, 1.0);
	float d = h * h * (a * a - 1.0) + 1.0;
	float mirrors = 0.02 + 0.98 * pow(1.0 - clamp(dot(VIEW, half_way), 0.0, 1.0), 5.0);
	float shine = a * a / (PI * d * d) * mirrors * 0.25;
	SPECULAR_LIGHT += GLINT * shine / (GLINT + shine) * facing * glints * ATTENUATION * LIGHT_COLOR / PI;
}
