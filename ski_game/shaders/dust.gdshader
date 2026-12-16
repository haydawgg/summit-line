shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// Diamond dust: ice crystals drifting in the sunlit air. Each one twinkles
// as it tumbles, flashing only now and then.

varying float twinkle;

void vertex() {
	// Face the camera, keeping the particle's scale.
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
			vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
			vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
			vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
			vec4(0.0, 0.0, 0.0, 1.0));
	float ph = fract(float(INSTANCE_ID) * 0.6180339) * 6.2831853;
	twinkle = pow(0.5 + 0.5 * sin(TIME * (1.5 + fract(ph * 7.0) * 4.0) + ph * 3.0), 6.0);
}

void fragment() {
	float d = length(UV - 0.5) * 2.0;
	float a = 1.0 - smoothstep(0.0, 1.0, d);
	a *= a;
	// Never right in the lens, and gone before the crystals become sub-pixel.
	float z = -VERTEX.z;
	float fade = smoothstep(0.8, 3.0, z) * (1.0 - smoothstep(12.0, 20.0, z));
	ALBEDO = vec3(1.0, 0.97, 0.9) * a * (0.3 + 3.5 * twinkle) * fade;
}
