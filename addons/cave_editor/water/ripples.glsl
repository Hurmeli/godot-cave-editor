#[compute]
#version 450
// One step of the rings on the water round the camera (CaveRipples): height (r) and speed (g) of the
// surface, and foam (b). The square of cells moves along with the camera, in whole cells.
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(rgba16f, set = 0, binding = 0) uniform restrict readonly image2D from;
layout(rgba16f, set = 0, binding = 1) uniform restrict writeonly image2D to;
layout(set = 0, binding = 2) uniform sampler2D pool;  // how deep the water is; 0 or less: none
struct Body {
	vec4 before;  // x, z (cells), radius (cells), how far it presses the water down (metres)
	vec4 now;
};
layout(std430, set = 0, binding = 3) restrict readonly buffer Bodies {
	Body bodies[];
};
layout(push_constant, std430) uniform Push {
	vec2 pool_from;  // the square's corner in the pool's picture (0 to 1), and a cell's width there
	vec2 pool_cell;
	ivec2 moved;  // how far the square has moved since the last step (cells)
	int cells;
	int count;
	float stiff;
	float damp;
	float foam_stays;
	float unused;
} push;

float pressed(vec2 at, vec4 body) {
	vec2 away = (at - body.xy) / max(body.z, 0.01);
	return body.w * exp(-dot(away, away) * 1.5);
}

float deep_at(ivec2 at) {
	return textureLod(pool, push.pool_from + (vec2(at) + 0.5) * push.pool_cell, 0.0).r;
}

vec4 was(ivec2 at) {
	at += push.moved;
	if (any(lessThan(at, ivec2(0))) || any(greaterThanEqual(at, ivec2(push.cells)))) {
		return vec4(0.0);
	}
	return imageLoad(from, at);
}

void main() {
	ivec2 at = ivec2(gl_GlobalInvocationID.xy);
	float deep = deep_at(at);
	if (deep <= 0.0) {
		imageStore(to, at, vec4(0.0));
		return;
	}
	vec4 here = was(at);
	float round = 0.0;
	ivec2 ways[4] = ivec2[](ivec2(1, 0), ivec2(-1, 0), ivec2(0, 1), ivec2(0, -1));
	for (int k = 0; k < 4; k++) {
		// A shore sends the wave back: no slope across it.
		round += deep_at(at + ways[k]) > 0.0 ? was(at + ways[k]).r : here.r;
	}
	// Slower where it is shallow.
	float stiff = push.stiff * clamp(deep / 0.8, 0.12, 1.0);
	here.g += (round - 4.0 * here.r) * stiff;
	here.g *= push.damp;
	here.r += here.g;
	float churned = 0.0;
	for (int k = 0; k < push.count; k++) {
		float change = pressed(vec2(at), bodies[k].before) - pressed(vec2(at), bodies[k].now);
		here.r += change;
		churned += abs(change);
	}
	here.r *= 0.9995;
	here.b = max(here.b * push.foam_stays - 0.0004, 0.0) + churned * 5.0 + max(abs(here.g) - 0.012, 0.0) * 1.5;
	// Nothing comes back from the square's edge.
	vec2 edge = vec2(min(at, ivec2(push.cells - 1) - at));
	float inside = smoothstep(0.0, 24.0, min(edge.x, edge.y));
	here.rg *= mix(0.9, 1.0, inside);
	imageStore(to, at, vec4(clamp(here.rg, -1.0, 1.0), min(here.b, 1.0), 0.0));
}
