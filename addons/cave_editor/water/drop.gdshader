// A drop thrown off water (CaveWaterBody.splash): a round speck that faces the camera, and is gone where it
// falls back in, or it would be seen sinking. It lies in shadow like all else, or the sun would light
// it in a cave, through the rock.
shader_type spatial;
render_mode cull_disabled;

uniform float level = 0.0;
varying float over;

void vertex() {
	float size = length(MODEL_MATRIX[0].xyz);
	over = MODEL_MATRIX[3].y - level;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * size, INV_VIEW_MATRIX[1] * size, INV_VIEW_MATRIX[2] * size, MODEL_MATRIX[3]);
}

void fragment() {
	if (over < 0.0 || length(UV - 0.5) > 0.42) {
		discard;
	}
	NORMAL = normalize(vec3((UV - 0.5) * vec2(2.0, -2.0), 0.6));
	ALBEDO = vec3(0.6, 0.7, 0.74);
	ROUGHNESS = 0.2;
}
