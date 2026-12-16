shader_type spatial;
render_mode diffuse_burley;

// Snow-laden conifer. COLOR.r = needles(1)/bark(0), COLOR.g = can hold snow,
// COLOR.b = ambient occlusion. INSTANCE_CUSTOM.x = per-tree random.

uniform vec3 needle_a : source_color = vec3(0.045, 0.11, 0.075);
uniform vec3 needle_b : source_color = vec3(0.09, 0.17, 0.09);
uniform vec3 bark : source_color = vec3(0.20, 0.13, 0.09);
uniform vec3 snow : source_color = vec3(0.93, 0.95, 1.0);
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

varying vec3 wpos;
varying vec3 wn;
varying float rnd;

void vertex() {
	rnd = INSTANCE_CUSTOM.x;
	vec3 origin = MODEL_MATRIX[3].xyz;
	float hgt = max(VERTEX.y, 0.0);
	float ph = TIME * 0.8 + origin.x * 0.07 + origin.z * 0.05;
	float sway = (sin(ph) + 0.4 * sin(ph * 2.3)) * 0.0025 * hgt * hgt;
	VERTEX.x += sway;
	VERTEX.z += sway * 0.6;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float n1 = texture(noise_tex, vec2(wpos.x + wpos.y * 0.7, wpos.z) * 0.9).r;
	float n2 = texture(noise_tex, wpos.xz * 0.11 + vec2(rnd * 7.0)).r;
	vec3 needles = mix(needle_a, needle_b, clamp(rnd * 0.8 + n2 * 0.4, 0.0, 1.0));
	needles *= 0.7 + 0.6 * n1;
	vec3 base = mix(bark, needles, COLOR.r);
	float up = normalize(wn).y;
	float s = smoothstep(0.55, 0.72, up + (n1 - 0.5) * 0.6 + (rnd - 0.5) * 0.15) * COLOR.g;
	vec3 alb = mix(base, snow, s);
	alb *= mix(0.4, 1.0, COLOR.b);
	ALBEDO = alb;
	ROUGHNESS = mix(0.92, 0.7, s);
	SPECULAR = mix(0.2, 0.45, s);
	BACKLIGHT = vec3(0.04, 0.07, 0.04) * (1.0 - s);
}
