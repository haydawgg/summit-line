shader_type spatial;

// Project the same printed panel onto the front and back of the actual
// garment. UV and UV2 are bind-space attributes, so wrinkles/bone bending
// carry the number with them on both rig modes, including during tumbles.
uniform sampler2D shell_print : source_color, repeat_disable, filter_linear_mipmap_anisotropic;

void fragment() {
	float side = UV2.x < 0.0 ? -1.0 : 1.0;
	vec2 xy = vec2(0.5 + (UV.x - 0.5) * side, UV.y);
	// Do not let the projection switch on a flank select the coarsest mip.
	vec2 axis = vec2(side, 1.0);
	ALBEDO = textureGrad(shell_print, xy, dFdx(UV) * axis, dFdy(UV) * axis).rgb;
	ROUGHNESS = 0.78;
	SPECULAR = 0.28;
}
