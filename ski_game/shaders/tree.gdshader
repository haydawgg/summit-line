shader_type spatial;
render_mode diffuse_burley, world_vertex_coords;

// Snow-laden conifer. COLOR.r = needles(1)/bark(0), COLOR.g = can hold snow,
// COLOR.b = ambient occlusion. INSTANCE_CUSTOM.x = per-tree random.

uniform vec3 needle_a : source_color = vec3(0.035, 0.09, 0.062);
uniform vec3 needle_b : source_color = vec3(0.085, 0.155, 0.085);
uniform vec3 bark : source_color = vec3(0.20, 0.13, 0.09);
uniform vec3 snow : source_color = vec3(0.92, 0.94, 0.98);
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

varying vec3 wpos;
varying vec3 wn;
varying float rnd;

void vertex() {
	rnd = INSTANCE_CUSTOM.x;
	vec3 origin = MODEL_MATRIX[3].xyz;
	float hgt = max(VERTEX.y - origin.y, 0.0);
	float ph = TIME * 0.8 + origin.x * 0.07 + origin.z * 0.05;
	float sway = (sin(ph) + 0.4 * sin(ph * 2.3)) * 0.0025 * hgt * hgt;
	VERTEX.x += sway;
	VERTEX.z += sway * 0.6;
	wpos = VERTEX;
	wn = normalize(NORMAL);
}

void fragment() {
	float n1 = texture(noise_tex, vec2(wpos.x + wpos.y * 0.7, wpos.z) * 0.9).r;
	float n2 = texture(noise_tex, wpos.xz * 0.11 + vec2(rnd * 7.0)).r;
	// Projected straight down onto the near-level bough tops (no streaking),
	// shifted with height so stacked tiers do not repeat one pattern.
	float clump = texture(noise_tex, wpos.xz * 0.3 + vec2(wpos.y * 0.37 + rnd * 3.1, rnd * 1.7)).r;
	vec3 needles = mix(needle_a, needle_b, clamp(rnd * 0.8 + n2 * 0.4, 0.0, 1.0));
	needles *= 0.7 + 0.6 * n1;
	vec3 base = mix(bark, needles, COLOR.r);
	float up = normalize(wn).y;
	// Snow rests on the upper faces of the boughs in clumps; how heavily
	// depends on the tree (sheltered or shaken), so the forest reads green.
	float load = 0.4 + 0.5 * fract(rnd * 7.31);
	float s = smoothstep(0.58, 0.76, up + (n1 - 0.5) * 0.5);
	float top = smoothstep(0.58, 0.76, up) * COLOR.g;
	s *= smoothstep(1.0 - load - 0.2, 1.0 - load + 0.2, clump) * COLOR.g;
	// Far away the clumps are sub-pixel: use their average so the forest
	// reads as dark conifers instead of shimmering white speckle.
	float far = smoothstep(120.0, 450.0, length(CAMERA_POSITION_WORLD - wpos));
	s = mix(s, top * load * 0.55, far);
	vec3 alb = mix(base, snow, s);
	alb *= mix(0.4, 1.0, COLOR.b);
	ALBEDO = alb;
	ROUGHNESS = mix(0.92, 0.7, s);
	SPECULAR = mix(0.2, 0.45, s);
	BACKLIGHT = vec3(0.04, 0.07, 0.04) * (1.0 - s);
	AO = mix(0.75, 1.0, COLOR.b);
}
