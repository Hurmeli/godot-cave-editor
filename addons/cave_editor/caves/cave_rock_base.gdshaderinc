// The rock of a baked CaveRock (CaveBaker), what it is made from: its colours and materials, lava by it, where it
// is. The look itself is in cave_rock_look.gdshaderinc, which comes after this. Between the two a project may add
// to it (as cave_rock.gdshaderinc does for this game) by functions and defines:
//
//   ROCK_GROWS  something grows on open ground: grown_here() its colour, overgrow() more of it over the ground,
//               shaded_here() what plants keep off of the light
//   ROCK_VIEWS  another look altogether while debug_surface is 2: viewed_here()
//
// The vertex colour's red channel is 1 on the open surface and 0 underground, so cave floors stay rock. Its alpha
// is less than 1 on cooled lava (CaveRoom.crust): black plates. debug_surface 1 is a 1 m checker.
//
// A cave may be of materials of its own (CaveDressing), all of it (all_rock, all_floor, all_ground), and with
// DRESSED defined its rooms and passages (own_wall, own_floor, own_roof), as much of them as the vertex colour's green
// says, by the UVs where its blue is 1, or else projected from the three axes.

#include "res://addons/cave_editor/caves/daylight.gdshaderinc"
#include "res://addons/cave_editor/caves/bounce.gdshaderinc"
#include "res://addons/cave_editor/caves/earth.gdshaderinc"
#include "res://addons/cave_editor/water/lava.gdshaderinc"

uniform vec3 rock_color : source_color = vec3(0.65, 0.62, 0.585);
uniform vec3 grass_color : source_color = vec3(0.26, 0.42, 0.16);
// Loose ground on the floors of caves (CaveEarth).
uniform vec3 earth_color : source_color = vec3(0.52, 0.475, 0.42);
// 0 for rock without vertex colours on which nothing grows.
uniform float open_ground = 1.0;

#include "res://addons/cave_editor/caves/coat.gdshaderinc"

COAT(all_rock)
COAT(all_floor)
COAT(all_ground)
#ifdef DRESSED
COAT(own_wall)
COAT(own_floor)
COAT(own_roof)
#endif

// Lava in this cave (CaveLava._scorch): how far off it is and how high its surface is there, and where that
// picture lies in the world (x, z, and how wide). The rock by it is scorched black, up to so far (metres).
uniform int lavas = 0;
uniform sampler2D lava_banks[4] : filter_linear, repeat_disable;
uniform vec4 lava_boxes[4];
const float SCORCHED = 0.65;

// What the rock is by each (CaveLava.shore): x 0 scorched, 1 as it is elsewhere, 2 of a material; y how far off that
// goes (metres), z 1 if it ends there in a straight line.
uniform vec4 lava_shores[4];
uniform sampler2D shore_picture[4] : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D shore_normal[4] : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 shore_tint[4];  // as light, not as a screen's colour
uniform float shore_bumps[4];
uniform float shore_rough[4];
uniform float shore_metal[4];
uniform float shore_repeat[4];

// So far from it (metres) the rock may be another one, lava that cooled (ROCK_VIEWS).
const vec2 COOLED = vec2(0.8, 4.5);
varying vec3 world_position;
varying vec3 world_normal;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float checker(vec2 p) {
	vec2 cell = floor(p);
	return mod(cell.x + cell.y, 2.0);
}

// How far lava k is (metres); a lot past the picture there is of it.
float lava_k_off(int k, vec3 at) {
	vec2 uv = (at.xz - lava_boxes[k].xy) / lava_boxes[k].zw;
	vec2 in_it = clamp(uv, vec2(0.0), vec2(1.0));
	float beside = length((uv - in_it) * lava_boxes[k].zw);
	if (beside >= COOLED.y) {
		return 1000.0;
	}
	vec2 bank = texture(lava_banks[k], in_it).rg;
	return length(vec2(bank.r + beside, at.y - bank.g));
}

// How far the nearest lava is that the rock is scorched by.
float lava_off(vec3 at) {
	float near = 1000.0;
	for (int k = 0; k < lavas; k++) {
		if (lava_shores[k].x < 0.5) {
			near = min(near, lava_k_off(k, at));
		}
	}
	return near;
}

float jagged(vec3 at) {
	vec2 p = at.xz + at.y * vec2(0.6, -0.4);
	return lava_noise(p * 1.3) * 0.5 + lava_noise(p * 4.0) * 0.3 + lava_noise(p * 11.0) * 0.2;
}
