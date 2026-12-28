// A glowing speck over lava, or thrown up from it (CaveLava): it faces the camera and cools as it goes.
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;

void vertex() {
	float size = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * size, INV_VIEW_MATRIX[1] * size, INV_VIEW_MATRIX[2] * size, MODEL_MATRIX[3]);
}

void fragment() {
	if (length(UV - 0.5) > 0.45) {
		discard;
	}
	ALBEDO = COLOR.rgb * 2.5;
}
