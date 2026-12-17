shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley;

// Decode before interpolation so the skid amount stays constant across a ski.
varying float skid;

void vertex() {
	skid = abs(UV.x) - 1.0;
	UV.x = sign(UV.x);
	NORMAL = vec3(UV2.x, sqrt(max(0.0, 1.0 - dot(UV2, UV2))), UV2.y);
}

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

void fragment() {
	float u = UV.x;
	float edge = 1.0 - smoothstep(mix(0.55, 0.2, skid), 1.0, abs(u));
	float n = texture(noise_tex, vec2(u * 0.25, UV.y * 0.6)).r;
	float scrape = texture(noise_tex, vec2(u * 3.0, UV.y * 0.05)).r;
	// A cool packed core and a lip of loose snow keep fresh ski marks
	// distinct from the shallower groomer ridges. Skids stay diffuse.
	vec3 groove = mix(vec3(0.43, 0.54, 0.70), vec3(0.97, 0.99, 1.0),
			smoothstep(0.27, 0.83, abs(u)));
	vec3 skidc = vec3(0.86, 0.89, 0.95) * (0.9 + 0.15 * scrape);
	ALBEDO = mix(groove, skidc, skid);
	ROUGHNESS = mix(0.35, 0.6, skid);
	SPECULAR = 0.5;
	ALPHA = edge * mix(0.88, 0.45 * (0.6 + 0.6 * n), skid);
}
