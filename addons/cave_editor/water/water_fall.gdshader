// Water falling free (WaterFall): white strands that come off the edge together,
// draw out as they fall faster and tear apart on the way. Solid or not there, never half seen
// through: so the water it falls into mirrors it and shows it from below.
shader_type spatial;
render_mode cull_disabled;

// UV: once round it, the seconds since the edge. UV2: 1 for the core, how far down (0 to 1).
varying float core;

float hash(vec2 p) {
	uvec2 q = uvec2(ivec2(p) + ivec2(1 << 20));
	uint n = q.x * 1597334673u ^ q.y * 3812015801u;
	n = (n ^ (n >> 15u)) * 2246822519u;
	return float((n ^ (n >> 13u)) & 65535u) / 65535.0;
}

// Noise that meets itself after `round_it` cells across.
float noise(vec2 p, float round_it) {
	vec2 cell = floor(p);
	vec2 f = p - cell;
	f = f * f * (3.0 - 2.0 * f);
	float left = mod(cell.x, round_it);
	float right = mod(cell.x + 1.0, round_it);
	return mix(mix(hash(vec2(left, cell.y)), hash(vec2(right, cell.y)), f.x), mix(hash(vec2(left, cell.y + 1.0)), hash(vec2(right, cell.y + 1.0)), f.x), f.y);
}

// The same water at the same (when it left the edge): it takes its strands along down.
float strands(vec2 at, float shift) {
	return noise(vec2(at.x * 11.0, at.y * 5.0 + shift), 11.0) * 0.45 + noise(vec2(at.x * 29.0, at.y * 11.0 + shift), 29.0) * 0.33 + noise(vec2(at.x * 67.0, at.y * 27.0 + shift), 67.0) * 0.22;
}

void vertex() {
	core = UV2.x;
	float left_at = UV.y - TIME;
	float loose = mix(0.25, 1.0, smoothstep(0.1, 1.2, UV.y));
	VERTEX += NORMAL * (noise(vec2(UV.x * 5.0, left_at * 3.0 + core * 17.0), 5.0) - 0.45) * 0.45 * loose;
	VERTEX.x += (noise(vec2(0.0, left_at * 1.7), 3.0) - 0.5) * 0.35 * loose;
	VERTEX.z += (noise(vec2(1.0, left_at * 1.9 + 40.0), 3.0) - 0.5) * 0.35 * loose;
}

void fragment() {
	vec2 at = vec2(UV.x, UV.y - TIME);
	float here = strands(at, core * 31.0);
	float torn = mix(mix(0.36, 0.56, smoothstep(0.05, 0.9, UV.y)), mix(0.22, 0.36, smoothstep(0.1, 1.2, UV.y)), core);
	float grain = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715)))) - 0.5;
	if (here + grain * 0.03 < torn) {
		discard;
	}
	float thick = smoothstep(torn, torn + 0.3, here);
	float e = 0.006;
	float across = strands(at + vec2(e, 0.0), core * 31.0) - here;
	vec3 aside = normalize(cross(NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz) + vec3(1e-4));
	vec3 out_ = NORMAL + aside * across * 6.0;
	NORMAL = normalize(normalize(dot(out_, VIEW) < 0.0 ? -out_ : out_) + VIEW * 0.5);
	BACKLIGHT = vec3(0.35);  // light goes through it
	ALBEDO = mix(vec3(0.6, 0.69, 0.72), vec3(0.85), thick) * mix(0.62, 1.0, smoothstep(0.0, 0.45, UV.y));  // at the edge still as the river
	ROUGHNESS = 0.45;
	SPECULAR = 0.3;
	AO = 0.0;  // of the sky's light: it falls in caves
	AO_LIGHT_AFFECT = 0.0;
}
