// An ordinary material laid on rock (CaveDressing.give): its colour, picture, normal map, roughness, how
// metallic it is and how many pictures go to a metre. COAT(name) declares one, COAT_AT looks at it projected from the three axes,
// COAT_LAID by UVs in metres.

// The blend between the axes is kept narrow.
vec3 triplanar_weights(vec3 n) {
	vec3 w = pow(abs(n), vec3(4.0));
	w /= w.x + w.y + w.z;
	w = max(w - 0.03, 0.0);
	return w / (w.x + w.y + w.z);
}

struct Coat {
	vec3 color;
	vec3 normal;  // the world's
	float rough;
	float metal;
};

#define COAT(name) \
uniform bool name##_on = false; \
uniform vec3 name##_tint : source_color = vec3(1.0); \
uniform sampler2D name##_picture : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable; \
uniform sampler2D name##_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable; \
uniform float name##_bumps = 0.0; \
uniform float name##_rough = 1.0; \
uniform float name##_metal = 0.0; \
uniform float name##_repeat = 1.0;

#define COAT_AT(name, at, n, w) coat_at(name##_picture, name##_normal, name##_tint, name##_bumps, name##_rough, name##_metal, (at) * name##_repeat, n, w)
#define COAT_LAID(name, uv, at, n) coat_laid(name##_picture, name##_normal, name##_tint, name##_bumps, name##_rough, name##_metal, (uv) * name##_repeat, at, n)

// A normal map's lean: across and up its picture.
vec2 coat_lean(vec2 seen, float strong) {
	return (seen * 2.0 - 1.0) * vec2(1.0, -1.0) * strong;
}

Coat coat_at(sampler2D picture, sampler2D bumps, vec3 tint, float strong, float rough, float metal, vec3 at, vec3 n, vec3 w) {
	Coat seen = Coat(vec3(0.0), vec3(0.0), rough, metal);
	vec3 dx = dFdx(at);
	vec3 dy = dFdy(at);
	for (int axis = 0; axis < 3; axis++) {
		if (w[axis] <= 0.0) {
			continue;
		}
		// Pictures stand upright on walls: up in the world is up in them, and down is their second axis.
		vec2 turned = axis == 1 ? vec2(1.0) : vec2(1.0, -1.0);
		vec2 uv = (axis == 0 ? at.zy : axis == 1 ? at.xz : at.xy) * turned;
		vec2 across = (axis == 0 ? dx.zy : axis == 1 ? dx.xz : dx.xy) * turned;
		vec2 down = (axis == 0 ? dy.zy : axis == 1 ? dy.xz : dy.xy) * turned;
		seen.color += textureGrad(picture, uv, across, down).rgb * tint * w[axis];
		vec3 lean = vec3(0.0);
		if (strong > 0.0) {
			vec2 by = coat_lean(textureGrad(bumps, uv, across, down).rg, strong) * turned;
			lean = axis == 0 ? vec3(0.0, by.y, by.x) : axis == 1 ? vec3(by.x, 0.0, by.y) : vec3(by.x, by.y, 0.0);
		}
		seen.normal += normalize(n + lean) * w[axis];
	}
	seen.normal = normalize(seen.normal);
	return seen;
}

Coat coat_laid(sampler2D picture, sampler2D bumps, vec3 tint, float strong, float rough, float metal, vec2 uv, vec3 at, vec3 n) {
	Coat seen = Coat(texture(picture, uv).rgb * tint, n, rough, metal);
	if (strong > 0.0) {
		// Which way the picture's two axes go in the world, from how both change over the screen.
		vec3 at_x = dFdx(at);
		vec3 at_y = dFdy(at);
		vec2 uv_x = dFdx(uv);
		vec2 uv_y = dFdy(uv);
		float turn = uv_x.x * uv_y.y - uv_x.y * uv_y.x;
		if (abs(turn) > 1e-12) {
			vec3 across = (at_x * uv_y.y - at_y * uv_x.y) * sign(turn);
			vec3 down = (at_y * uv_x.x - at_x * uv_y.x) * sign(turn);
			vec2 by = coat_lean(texture(bumps, uv).rg, strong);
			seen.normal = normalize(n + normalize(across - n * dot(n, across)) * by.x + normalize(down - n * dot(n, down)) * by.y);
		}
	}
	return seen;
}

Coat coat_mix(Coat a, Coat b, float share) {
	return Coat(mix(a.color, b.color, share), normalize(mix(a.normal, b.normal, share)), mix(a.rough, b.rough, share), mix(a.metal, b.metal, share));
}
