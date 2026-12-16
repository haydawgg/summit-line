shader_type sky;

uniform vec3 zenith_color : source_color = vec3(0.05, 0.20, 0.60);
uniform vec3 horizon_color : source_color = vec3(0.56, 0.70, 0.88);
uniform vec3 ground_color : source_color = vec3(0.58, 0.65, 0.75);
uniform sampler2D cloud_tex : filter_linear_mipmap, repeat_enable;
uniform float cloud_cover = 0.42;

void sky() {
	vec3 d = EYEDIR;
	float h = d.y;
	float hz = clamp(h, 0.0, 1.0);
	vec3 col = mix(horizon_color, zenith_color, pow(hz, 0.5));
	col = mix(col, horizon_color * 1.04, exp(-hz * 22.0) * 0.6);
	if (h < 0.0) {
		col = mix(horizon_color, ground_color, clamp(-h * 5.0, 0.0, 1.0));
	}
	vec3 sdir = normalize(LIGHT0_DIRECTION);
	float sd = max(dot(d, sdir), 0.0);
	vec3 sun_col = LIGHT0_COLOR * LIGHT0_ENERGY;
	col += sun_col * (pow(sd, 5.0) * 0.10 + pow(sd, 48.0) * 0.30);

	if (h > 0.0) {
		vec2 uv = d.xz / (h + 0.10);
		float c1 = texture(cloud_tex, uv * 0.045 + vec2(0.31, 0.12)).r;
		float c2 = texture(cloud_tex, uv * 0.14 + vec2(0.71, 0.43)).r;
		float c3 = texture(cloud_tex, uv * 0.5 + vec2(0.2, 0.9)).r;
		float c = c1 * 0.65 + c2 * 0.25 + c3 * 0.10;
		float cov = smoothstep(1.0 - cloud_cover, 1.0 - cloud_cover + 0.28, c);
		cov *= smoothstep(0.02, 0.22, h);
		float thick = smoothstep(0.5, 0.95, c);
		vec3 cloud_col = mix(vec3(1.0, 1.0, 1.02), vec3(0.72, 0.77, 0.86), thick * 0.7);
		cloud_col += sun_col * pow(sd, 6.0) * 0.25 * (1.0 - thick);
		col = mix(col, cloud_col, cov * 0.9);
	}
	if (!AT_CUBEMAP_PASS) {
		// A small hard disc in a soft glow (the glow pass blooms it further).
		col += sun_col * smoothstep(0.99990, 0.99996, sd) * 40.0;
		col += sun_col * pow(sd, 900.0) * 1.5;
	}
	COLOR = col;
}
