shader_type sky;

uniform vec3 zenith_color : source_color = vec3(0.046, 0.21, 0.54);
uniform vec3 horizon_color : source_color = vec3(0.69, 0.80, 0.93);
uniform vec3 ground_color : source_color = vec3(0.55, 0.64, 0.79);
uniform sampler2D cloud_tex : filter_linear_mipmap, repeat_enable;
uniform float cloud_cover = 0.45;

void sky() {
	vec3 d = EYEDIR;
	vec3 sun = LIGHT0_DIRECTION;
	float sd = clamp(dot(d, sun), 0.0, 1.0);
	float toward_light = pow(sd, 5.0);
	vec3 sunlight = LIGHT0_COLOR * LIGHT0_ENERGY;

	// Keep the blue of the open sky in the shadows. The low, sun-facing
	// horizon picks up the same amber light as the piste.
	float h = max(d.y, 0.0);
	vec3 horizon = mix(horizon_color, vec3(1.12, 0.71, 0.40), toward_light);
	vec3 col = mix(zenith_color, horizon, exp(-4.2 * h));
	col = mix(col, ground_color, clamp(-d.y * 4.0, 0.0, 1.0));
	col += sunlight * (0.08 * toward_light + 0.28 * pow(sd, 48.0));

	float cloud = 0.0;
	if (h > 0.0) {
		// A thin, wind-combed veil high above a more broken cloud layer.
		// Static directions keep the environment map cacheable. The cloud
		// texture is the same seeded noise used by the mountain shadows.
		vec2 p = d.xz / (h + 0.10);
		vec2 uv = p * vec2(0.085, 0.15) + vec2(0.17, 0.29);
		float body = texture(cloud_tex, uv).r;
		float detail = texture(cloud_tex, uv * 3.6 + 0.13).r;
		float high = texture(cloud_tex, p * vec2(0.075, 0.48) + 0.28).r;
		float veil = smoothstep(0.47, 0.85, high * 0.8 + detail * 0.2);
		float fade = smoothstep(0.025, 0.17, h);
		col = mix(col, vec3(0.72, 0.83, 1.0), veil * 0.23 * fade);

		float density = mix(body, detail, 0.27);
		cloud = smoothstep(0.94 - cloud_cover, 1.16 - cloud_cover, density) * fade;
		// Sample up-light to find bright shoulders and the cool cores
		// behind them, rather than tinting every cloud the same grey.
		float neighbor = texture(cloud_tex, uv + sun.xz * 0.043).r;
		float light = smoothstep(-0.16, 0.23, body - neighbor);
		float edge = 1.0 - smoothstep(0.58, 0.84, density);
		vec3 cloud_col = mix(vec3(0.36, 0.45, 0.61), vec3(1.15, 1.10, 1.03), light);
		cloud_col += sunlight * (0.19 + toward_light * 0.48) * edge;
		col = mix(col, cloud_col, cloud);
	}
	if (!AT_CUBEMAP_PASS) {
		// Preserve the soft halo behind cloud but attenuate the solar disc.
		col += sunlight * (smoothstep(0.99990, 0.99996, sd) * 40.0
				+ pow(sd, 900.0) * 1.5) * (1.0 - cloud * 0.96);
	}
	COLOR = col;
}
