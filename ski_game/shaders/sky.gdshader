shader_type sky;

uniform vec3 zenith_color : source_color = vec3(0.14, 0.30, 0.52);
uniform vec3 horizon_color : source_color = vec3(0.76, 0.85, 0.92);
uniform vec3 ground_color : source_color = vec3(0.59, 0.67, 0.77);
uniform sampler2D cloud_tex : filter_linear_mipmap, repeat_enable;
uniform float cloud_cover = 0.45;

// The lee side of an alpine ridge often has a standing wave. Its cloud has
// a smooth lip on the upwind side, strata in the centre and a frayed tail.
// This lives on the sky dome, not on a billboard or in camera space.
float wave_lens(vec2 p, float feather, float width, float thickness) {
	float u = p.x / width;
	float crest = 1.0 - u * u;
	// Gentle arch; don't let the bottom and top lobes become concentric ovals.
	float shear = smoothstep(-0.35, 0.80, u);
	float spine = 0.016 * crest - p.x * 0.068 + feather * (0.018 + 0.044 * shear);
	float edge = thickness * max(crest, 0.0) * (1.0 - 0.49 * shear) - abs(p.y - spine);
	return smoothstep(-0.010, 0.008, edge) * smoothstep(0.0, 0.30, crest);
}

void sky() {
	vec3 d = EYEDIR;
	vec3 sun = LIGHT0_DIRECTION;
	float sd = clamp(dot(d, sun), 0.0, 1.0);
	float forward = pow(sd, 5.0);
	vec3 sunlight = LIGHT0_COLOR * LIGHT0_ENERGY;

	// Clear cobalt overhead, a bright but not orange horizon near the sun.
	// Keep the lower hemisphere cool for the indirect fill on the skier.
	float h = max(d.y, 0.0);
	vec3 horizon = mix(horizon_color, vec3(1.00, 0.83, 0.65), forward);
	vec3 col = mix(zenith_color, horizon, exp(-5.4 * h));
	col = mix(col, ground_color, smoothstep(0.0, 0.38, -d.y));
	col += sunlight * (0.045 * forward + 0.19 * pow(sd, 54.0));

	float opacity = 0.0;
	if (d.y > 0.0) {
		vec2 plane = d.xz / (h + 0.12);
		vec2 uv = plane * vec2(0.095, 0.145) + vec2(0.17, 0.29);
		float body = texture(cloud_tex, uv).r;
		float comb = texture(cloud_tex, plane * vec2(0.083, 0.43) + body * 0.10).r;
		float edge_light = texture(cloud_tex, uv + sun.xz * 0.045).r;
		float feather = comb - 0.5;
		float fade = smoothstep(0.015, 0.16, h);

		// One quiet ceiling of fibrous streaks, with open blue between them.
		// Static world directions keep reflections cacheable, including on Low.
		float veil = smoothstep(0.48, 0.76, comb) * (0.25 + 0.75 * body);
		col = mix(col, vec3(0.74, 0.83, 0.96), veil * 0.22 * fade);

		// A fixed, broken wave crest above the downhill saddle (+Z). Project
		// into its tangent frame so it vanishes on the far side of the dome.
		const vec3 center = vec3(-0.1374, 0.2174, 0.9664);
		const vec3 across = vec3(0.9900, 0.0, 0.1408);
		vec2 p = vec2(dot(d, across), dot(d, cross(center, across)));
		float lens = 0.0;
		float shelf = 0.0;
		if (dot(d, center) > 0.78) {
			float weather = body * 0.6 + comb * 0.4 - 0.5;
			lens = wave_lens(p, weather, 0.41, 0.046);
			shelf = wave_lens(p - vec2(-0.11, 0.037), feather, 0.21, 0.017);
			float lee = smoothstep(-0.20, 0.28, p.x);
			float fibres = smoothstep(0.32, 0.68, comb * 0.76 + body * 0.24);
			lens *= mix(0.88 + 0.12 * fibres, 0.12 + 0.67 * fibres, lee);
			shelf *= 0.30 + 0.70 * smoothstep(0.36, 0.76, body);
		}

		// Broken clouds need a readable windward shoulder, not bright noise
		// in every pixel. Reuse the same three filtered texture samples.
		float density = mix(body, comb, 0.22);
		float bank = smoothstep(1.02 - cloud_cover, 1.22 - cloud_cover, density) * fade;
		float lit = smoothstep(-0.15, 0.22, body - edge_light);
		vec3 shadow = vec3(0.37, 0.48, 0.64);
		vec3 bright = vec3(1.14, 1.09, 1.00);
		vec3 bank_light = mix(shadow, bright, lit) + sunlight * 0.13 * forward;
		col = mix(col, bank_light, bank);
		float wave = max(lens * 0.86, shelf * 0.75) * fade;
		float top = smoothstep(-0.030, 0.036, p.y + feather * 0.013 - p.x * 0.05);
		vec3 wave_light = mix(shadow + 0.03, bright, 0.10 + 0.66 * top + 0.22 * lit);
		col = mix(col, wave_light, wave);
		opacity = max(bank, wave);
	}
	if (!AT_CUBEMAP_PASS) {
		// Reflection and ambient lighting should not inherit the white disc.
		col += sunlight * (smoothstep(0.99990, 0.99996, sd) * 34.0
				+ pow(sd, 900.0) * 1.25) * (1.0 - opacity * 0.96);
	}
	COLOR = col;
}
