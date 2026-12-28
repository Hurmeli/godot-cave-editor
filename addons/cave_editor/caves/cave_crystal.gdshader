// A glowing crystal (CaveCrystal): lit from within, each face by its angle to the eye, so
// that the facets show; it takes no light from outside worth seeing.
//
// With the test textures its surface is obsidian: broken
// glass, whose ripples and ridges catch the glow, and which one sees the like of again within it.
shader_type spatial;

uniform vec3 color : source_color = vec3(0.45, 0.74, 1.0);
uniform float glow = 2.2;
// The dullest face's share of the glow: one that faces the eye, where one looks deep into it.
uniform float dullest : hint_range(0.0, 1.0) = 0.3;

global uniform int debug_surface;
global uniform int debug_crystal;  // 1: the pictures are there
global uniform sampler2D debug_crystal_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
global uniform sampler2D debug_crystal_packed : filter_linear_mipmap_anisotropic, repeat_enable;
// How far its normals lean against the photograph, and how deep in it one sees more of it (pictures).
const float LEAN = 2.4;
const float WITHIN = 0.1;

void fragment() {
	ROUGHNESS = 0.2;
	if (debug_surface == 2 && debug_crystal == 1) {
		vec3 along = normalize(TANGENT);
		vec3 down = normalize(BINORMAL);
		vec4 on = texture(debug_crystal_packed, UV);
		vec2 lean = (on.xy * 2.0 - 1.0) * LEAN;
		vec3 facing = normalize(NORMAL + along * lean.x + down * lean.y);
		// The same through the glass, further in: the eye's line goes on under the surface, less aslant.
		vec2 goes = -vec2(dot(VIEW, along), dot(VIEW, down)) / max(dot(VIEW, NORMAL), 0.4) * WITHIN;
		vec4 in_it = texture(debug_crystal_packed, UV * 0.8 + 0.37 + goes);
		float ripples = length(in_it.xy * 2.0 - 1.0);
		float edge = 1.0 - clamp(dot(facing, VIEW), 0.0, 1.0);
		float marks = texture(debug_crystal_texture, UV).g;
		float lit = mix(dullest * 0.2, 1.0, edge * edge) + ripples * 0.8 + smoothstep(0.12, 0.4, marks) * 0.5;
		NORMAL = facing;
		ALBEDO = color * 0.12;
		SPECULAR = 0.7;
		EMISSION = color * mix(vec3(0.55, 0.8, 1.15), vec3(1.0), clamp(lit, 0.0, 1.0)) * glow * lit;
	} else {
		float edge = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		ALBEDO = color * 0.3;
		EMISSION = color * glow * mix(dullest, 1.0, edge * edge);
	}
}
