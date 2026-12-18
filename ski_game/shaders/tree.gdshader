shader_type spatial;
render_mode diffuse_burley, world_vertex_coords;

// The model's UV channels carry the bough's snow shelf and signed exposure.
// They stay independent of instancing colour in Forward+ and Compatibility.
uniform vec3 needle_a : source_color = vec3(0.072, 0.145, 0.123);
uniform vec3 needle_b : source_color = vec3(0.135, 0.216, 0.170);
uniform vec3 bark : source_color = vec3(0.25, 0.17, 0.12);
uniform vec3 snow : source_color = vec3(0.90, 0.94, 0.97);
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

varying vec3 wpos;
varying vec3 wn;
varying float rnd;

void vertex() {
	rnd = INSTANCE_CUSTOM.x;
	wpos = VERTEX; // Keep buildup attached to each swaying branch.
	wn = normalize(NORMAL);
	vec3 origin = MODEL_MATRIX[3].xyz;
	float hgt = max(VERTEX.y - origin.y, 0.0);
	float ph = TIME * 0.8 + origin.x * 0.07 + origin.z * 0.05;
	float sway = (sin(ph) + 0.4 * sin(ph * 2.3)) * 0.0025 * hgt * hgt;
	VERTEX.x += sway;
	VERTEX.z += sway * 0.6;
}

void fragment() {
	float grain = texture(noise_tex, vec2(wpos.x + wpos.y * 0.45, wpos.z) * 0.49).r;
	float drift = texture(noise_tex, wpos.xz * 0.12 + vec2(rnd * 4.0, wpos.y * 0.13)).r;
	float shelter = 0.66 + 0.32 * fract(rnd * 7.31);
	// Broad snow saddles along upper spines, with visible green margins.
	// Filter the small breakup out first; the large shelf still reads at speed.
	float near_detail = 1.0 - smoothstep(55.0, 180.0, length(CAMERA_POSITION_WORLD - wpos));
	float mantle = UV.x * smoothstep(0.21, 0.91, normalize(wn).y);
	float drift_bias = (drift - 0.5) * 0.18 + (grain - 0.5) * 0.055 * near_detail;
	float cover = smoothstep(0.24, 0.85, (mantle + drift_bias) * shelter) * 0.86;
	vec3 needles = mix(needle_a, needle_b, clamp(rnd * 0.70 + drift * 0.36, 0.0, 1.0));
	needles *= 0.86 + grain * 0.22;
	vec3 alb = mix(mix(bark, needles, step(0.0, UV.y)), snow, cover);
	ALBEDO = alb * mix(0.56, 1.0, abs(UV.y));
	ROUGHNESS = mix(0.94, 0.82, cover);
	SPECULAR = mix(0.18, 0.26, cover);
	BACKLIGHT = vec3(0.035, 0.058, 0.042) * (1.0 - cover) * step(0.0, UV.y);
	AO = mix(0.72, 1.0, abs(UV.y));
}
