shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque, diffuse_lambert;

// Race safety net (B-net). UV in metres: x along the fence, y up.
uniform vec3 net_color : source_color = vec3(0.95, 0.20, 0.04);
uniform float height = 1.3;

void fragment() {
	vec2 g = UV / 0.11;
	vec2 fw = fwidth(g);
	vec2 e = 0.5 - abs(fract(g) - 0.5);
	vec2 line = 1.0 - smoothstep(vec2(0.09), vec2(0.09) + fw * 1.2, e);
	float strand = max(line.x, line.y);
	float far = clamp(max(fw.x, fw.y) * 1.6, 0.0, 1.0);
	float a = mix(strand, 0.42, far);
	float top_band = step(height - 0.12, UV.y);
	float bottom_band = 1.0 - step(0.06, UV.y);
	a = max(a, max(top_band, bottom_band));
	ALBEDO = net_color * mix(1.0, 0.8, top_band);
	ROUGHNESS = 0.8;
	ALPHA = a * 0.95;
}
