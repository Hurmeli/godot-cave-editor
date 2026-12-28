// The look of a cave's rock, after cave_rock_base.gdshaderinc and whatever a project adds to that.

void fragment() {
	float up = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y;
	float grass = open_ground * COLOR.r * smoothstep(0.6, 0.8, up);
	vec3 grown = grass_color;
#ifdef ROCK_GROWS
	if (grass > 0.0) {
		grown = grown_here(grass_color, world_position, -VERTEX.z);
	}
#endif
	vec3 albedo = mix(rock_color, grown, grass);
	vec3 n = normalize(world_normal);
	vec3 facing = n;
	float off = lavas > 0 ? lava_off(world_position) : 1000.0;
	float rough = off < COOLED.y ? jagged(world_position) : 0.5;
	float crust = 1.0 - COLOR.a;
	float earth = COLOR.r < 1.0 ? cave_earth_at(world_position, n) * (1.0 - COLOR.r) : 0.0;
	if (earth > 0.0) {
		vec2 p = world_position.xz;
		earth = clamp(earth * 1.25 + (lava_noise(p * 0.45 + 7.0) * 0.5 + lava_noise(p * 1.7) * 0.3 + lava_noise(p * 6.0) * 0.2 - 0.5) * 1.1 * smoothstep(0.0, 0.2, earth), 0.0, 1.0);
	}
	float far = length(VERTEX);
	float wet = 0.0;
	float rough_here = 1.0;
	float metal = 0.0;
	bool own = debug_surface == 0 && (all_rock_on || all_floor_on || all_ground_on);
	if (own) {
		// The cave's own materials; loose ground only tints what lies under it, or lies over its floor's.
		vec3 w = triplanar_weights(n);
		float open = COLOR.r * open_ground;
		float level = smoothstep(0.6, 0.8, up);
		Coat here = Coat(albedo, n, 1.0, 0.0);
		if (all_rock_on && (level < 1.0 || !(open > 0.99 ? all_ground_on : all_floor_on))) {
			here = COAT_AT(all_rock, world_position, n, w);
			here.color = mix(here.color, grown, all_ground_on ? 0.0 : grass);
		}
		if (all_floor_on && level > 0.0 && open < 1.0) {
			here = coat_mix(here, COAT_AT(all_floor, world_position, n, w), level * (1.0 - open));
			earth = 0.0;
		}
		if (all_ground_on && grass > 0.0) {
			here = coat_mix(here, COAT_AT(all_ground, world_position, n, w), grass);
		}
		albedo = here.color * mix(vec3(1.0), earth_color / rock_color, all_rock_on ? smoothstep(0.3, 0.7, earth) : 0.0);
		earth = all_rock_on ? 0.0 : earth;
		rough_here = here.rough;
		metal = here.metal;
		facing = here.normal;
		NORMAL = normalize((VIEW_MATRIX * vec4(facing, 0.0)).xyz);
	}
	albedo = mix(albedo, earth_color, smoothstep(0.3, 0.7, earth));
	if (debug_surface == 1) {
		vec3 p = world_position;
		vec3 w = triplanar_weights(n);
		float c = checker(p.zy) * w.x + checker(p.xz) * w.y + checker(p.xy) * w.z;
		albedo *= mix(0.55, 1.0, c);
	}
#ifdef ROCK_VIEWS
	if (debug_surface == 2) {
		bool for_bounce = PROJECTION_MATRIX[3][3] > 0.5;  // the engine looks at the rock for its bounced light
		Coat here = viewed_here(n, COLOR.r, grass, earth, grown, off, rough, crust, normalize(world_position - CAMERA_POSITION_WORLD), far, for_bounce, wet);
		albedo = here.color;
		facing = here.normal;
		NORMAL = normalize((VIEW_MATRIX * vec4(facing, 0.0)).xyz);
	}
#endif
#ifdef DRESSED
	if (debug_surface != 1 && COLOR.g > 0.0) {
		// Its edge breaks off unevenly.
		float share = 1.0;
		if (COLOR.g < 1.0) {
			vec3 at = world_position;
			float breaks = (lava_noise(at.xy * 3.0 + at.z) + lava_noise(at.zy * 3.0 + at.x) + lava_noise(at.xz * 9.0 + at.y * 7.0)) / 3.0;
			share = clamp((COLOR.g - 0.5 + (breaks - 0.5) * 1.1) * 14.0 + 0.5, 0.0, 1.0);
		}
		if (share > 0.0) {
			vec3 w = triplanar_weights(n);
			bool laid = COLOR.b > 0.5;
			float level = laid ? step(0.7, n.y) : smoothstep(0.55, 0.8, n.y);
			float over = laid ? step(0.7, -n.y) : smoothstep(0.55, 0.8, -n.y);
			Coat bare = Coat(albedo, facing, mix(rough_here, 0.35, wet), metal);
			Coat here = bare;
			if (own_wall_on && level < 1.0 && over < 1.0) {
				here = laid ? COAT_LAID(own_wall, UV, world_position, n) : COAT_AT(own_wall, world_position, n, w);
			}
			if (level > 0.0) {
				Coat under = bare;
				if (own_floor_on) {
					under = laid ? COAT_LAID(own_floor, UV, world_position, n) : COAT_AT(own_floor, world_position, n, w);
				}
				here = coat_mix(here, under, level);
			}
			if (over > 0.0 && own_roof_on) {
				here = coat_mix(here, laid ? COAT_LAID(own_roof, UV, world_position, n) : COAT_AT(own_roof, world_position, n, w), over);
			}
			here = coat_mix(bare, here, share);
			albedo = here.color;
			facing = here.normal;
			rough_here = here.rough;
			metal = here.metal;
			wet = 0.0;
			NORMAL = normalize((VIEW_MATRIX * vec4(facing, 0.0)).xyz);
		}
	}
#endif
	// By lava whose shore is of a material of its own.
	for (int k = 0; k < lavas && debug_surface != 1; k++) {
		if (lava_shores[k].x < 1.5) {
			continue;
		}
		float beside = lava_k_off(k, world_position);
		float wide = lava_shores[k].y;
		float share = lava_shores[k].z > 0.5 ? 1.0 - smoothstep(-0.01, 0.01, beside - wide)
				: beside > wide * 1.5 ? 0.0 : clamp(0.5 - (beside / wide - 1.0 + (jagged(world_position) - 0.5) * 1.2) * 8.0, 0.0, 1.0);
		if (share <= 0.0) {
			continue;
		}
#ifdef DRESSED
		bool laid = COLOR.b > 0.5;
#else
		bool laid = false;
#endif
		Coat here = laid ? coat_laid(shore_picture[k], shore_normal[k], shore_tint[k], shore_bumps[k], shore_rough[k], shore_metal[k], UV * shore_repeat[k], world_position, n)
				: coat_at(shore_picture[k], shore_normal[k], shore_tint[k], shore_bumps[k], shore_rough[k], shore_metal[k], world_position * shore_repeat[k], n, triplanar_weights(n));
		here = coat_mix(Coat(albedo, facing, mix(rough_here, 0.35, wet), metal), here, share);
		albedo = here.color;
		facing = here.normal;
		rough_here = here.rough;
		metal = here.metal;
		wet = 0.0;
		NORMAL = normalize((VIEW_MATRIX * vec4(facing, 0.0)).xyz);
	}
	float shine = 0.5;
#ifdef ROCK_GROWS
	if (grass > 0.0 && debug_surface != 1) {
		vec3 normal = NORMAL;
		overgrow(albedo, normal, shine, world_position, n, grass, far, VIEW_MATRIX);
		NORMAL = normal;
	}
#endif
	SPECULAR = shine;
	if (off < SCORCHED) {
		float black = 1.0 - smoothstep(0.0, SCORCHED * mix(0.3, 1.0, rough), off);
		albedo *= mix(1.0, lava_pictured() ? 0.3 : 0.07, black);  // its own rock is dark already
	}
	if (crust > 0.0 && !lava_pictured()) {
		vec2 p = world_position.xz + world_position.y * vec2(0.6, -0.4);
		vec2 bent = p + (vec2(lava_noise(p * 0.7), lava_noise(p * 0.7 + 31.7)) - 0.5) * 1.6;
		float fine = lava_noise(p * 5.0) * 0.6 + lava_noise(p * 13.0) * 0.4;
		albedo = mix(albedo, vec3(0.06, 0.054, 0.054) * (0.4 + fine) * mix(0.25, 1.0, smoothstep(0.0, 0.16, lava_plates(bent * 0.8, 0.0))), crust);
	}
	float ao = cave_daylight_share(world_position, n, far);
	float sun_off = 0.0;  // how much of that is kept off of the sun's light too
#ifdef ROCK_GROWS
	if (grass > 0.0) {
		shaded_here(albedo, ao, sun_off, world_position);
	}
#endif
	ALBEDO = albedo;
	EMISSION = albedo * cave_bounce_light(world_position, n, facing, PROJECTION_MATRIX[3][3]);
	ROUGHNESS = mix(rough_here, 0.35, wet);
	METALLIC = metal;
	AO = ao;
	AO_LIGHT_AFFECT = sun_off;
}
