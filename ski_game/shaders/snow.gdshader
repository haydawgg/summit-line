shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Snow + rock terrain. UV.x = lateral offset from course centre line (m),
// UV.y = piste half width (m). Piste gets groomed corduroy, the rest is
// wind-sculpted powder; steep faces expose rock.

uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_fine : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_mid : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 snow_color : source_color = vec3(0.94, 0.96, 1.0);
uniform vec3 rock_color : source_color = vec3(0.24, 0.22, 0.21);
uniform vec3 dye_color : source_color = vec3(0.08, 0.32, 0.95);
uniform float course_len = 2500.0;
uniform float sparkle = 1.0;
uniform float rock_amount = 1.0;

varying vec3 wpos;
varying vec3 wnorm;
varying vec2 lat;
varying float glint;
varying vec3 glint_n;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

vec3 hash33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	lat = UV;
}

void fragment() {
	float dist = length(CAMERA_POSITION_WORLD - wpos);
	vec3 gn = normalize(wnorm);

	float big = texture(noise_tex, wpos.xz * 0.0035).r;
	float med = texture(noise_tex, wpos.xz * 0.025).r;
	float sml = texture(noise_tex, wpos.xz * 0.21).r;

	float ad = abs(lat.x);
	float on_course = step(-60.0, wpos.z) * step(wpos.z, course_len + 400.0);
	float piste = (1.0 - smoothstep(lat.y - 1.5, lat.y + 3.0, ad)) * on_course;

	// ---- normal detail (world space perturbation)
	vec3 nf = texture(normal_fine, wpos.xz * 0.35).xyz * 2.0 - 1.0;
	vec3 nm = texture(normal_mid, wpos.xz * 0.045).xyz * 2.0 - 1.0;
	float fine_fade = 1.0 - smoothstep(12.0, 70.0, dist);
	vec2 pert = nm.xy * mix(0.45, 0.12, piste) + nf.xy * 0.22 * fine_fade;

	// groomed corduroy, in 4.4 m groomer passes
	float cph = lat.x / 0.24;
	float cfw = fwidth(cph);
	float cord_fade = piste * (1.0 - smoothstep(0.12, 0.4, cfw)) * (1.0 - smoothstep(10.0, 45.0, dist));
	pert.x += sin(cph * 6.2831853) * 0.075 * cord_fade;
	float pass_pos = fract(lat.x / 4.4 + 0.27);
	float seam = 1.0 - smoothstep(0.0, 0.025, abs(pass_pos - 0.5));
	pert.x += seam * 0.10 * piste * fine_fade * sign(pass_pos - 0.5);

	vec3 n = normalize(gn + vec3(pert.x, 0.0, pert.y));

	// ---- rock on steep faces (never on the piste)
	// triplanar rock breakup: big connected snowfields, strata and ledges
	vec3 bw = pow(abs(gn), vec3(4.0));
	bw /= (bw.x + bw.y + bw.z);
	float tri_big = texture(noise_tex, wpos.zy * 0.0035).r * bw.x
			+ texture(noise_tex, wpos.xz * 0.0035).r * bw.y
			+ texture(noise_tex, wpos.xy * 0.0035).r * bw.z;
	float tri_med = texture(noise_tex, wpos.zy * 0.02).r * bw.x
			+ texture(noise_tex, wpos.xz * 0.02).r * bw.y
			+ texture(noise_tex, wpos.xy * 0.02).r * bw.z;
	float strata = texture(noise_tex, vec2((wpos.x + wpos.z) * 0.002, wpos.y * 0.022)).r;
	float steep = gn.y + (tri_big - 0.5) * 0.32 + (tri_med - 0.5) * 0.08 + (strata - 0.5) * 0.08;
	float rock = smoothstep(0.74, 0.62, steep) * (1.0 - piste) * rock_amount;
	vec3 rock_c = rock_color * (0.55 + 0.75 * strata) * (0.7 + 0.6 * tri_med);
	rock_c = mix(rock_c, rock_c * vec3(1.1, 1.0, 0.92), smoothstep(0.4, 0.7, tri_big));
	vec3 snow_c = snow_color * (0.95 + 0.06 * big);
	// subtle wind-polished tone variation off piste
	snow_c *= mix(1.0, 0.94 + 0.08 * med, 1.0 - piste);

	// ---- blue dye lines along the piste edges
	float edge_d = abs(ad - (lat.y - 1.0));
	float dye = (1.0 - smoothstep(0.05, 0.14, edge_d)) * on_course * step(wpos.z, course_len) * step(0.0, wpos.z);
	float dash = smoothstep(0.35, 0.5, fract(wpos.z / 3.0)) ;
	dye *= mix(0.5, 1.0, dash) * (0.6 + 0.4 * sml) * (1.0 - smoothstep(60.0, 260.0, dist));

	vec3 alb = mix(snow_c, rock_c, rock);
	alb = mix(alb, dye_color, dye * 0.75);

	ALBEDO = alb;
	ROUGHNESS = mix(mix(0.62, 0.72, piste), 0.9, rock);
	SPECULAR = 0.4;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	// ---- glitter: sparse randomly oriented ice facets
	vec3 cp = wpos * 24.0;
	vec3 cell = floor(cp);
	float h = hash13(cell);
	vec3 f = fract(cp) - 0.5;
	float rpx = max(0.2, fwidth(cp.x) * 0.7);
	float dotm = 1.0 - smoothstep(rpx * 0.5, rpx, length(f.xz));
	float sp_fade = (1.0 - smoothstep(5.0, 40.0, dist)) * sparkle * (1.0 - rock) * (1.0 - dye);
	glint = step(0.90, h) * dotm * sp_fade;
	vec3 facet = normalize(hash33(cell + 17.0) * 2.0 - 1.0 + vec3(0.0, 0.6, 0.0));
	glint_n = (VIEW_MATRIX * vec4(facet, 0.0)).xyz;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float wrap = clamp((ndl + 0.25) / 1.25, 0.0, 1.0);
	float lam = mix(clamp(ndl, 0.0, 1.0), wrap, 0.45);
	DIFFUSE_LIGHT += lam * ATTENUATION * LIGHT_COLOR / PI;

	vec3 H = normalize(LIGHT + VIEW);
	float nh = max(dot(NORMAL, H), 0.0);
	float lit = clamp(ndl * 4.0, 0.0, 1.0);
	float spec = pow(nh, 28.0) * 0.05 * lit;
	float fres = pow(1.0 - max(dot(NORMAL, VIEW), 0.0), 5.0);
	spec += fres * 0.12 * lit;
	if (glint > 0.0) {
		float gh = max(dot(normalize(glint_n), H), 0.0);
		spec += pow(gh, 80.0) * glint * 60.0 * lit;
	}
	SPECULAR_LIGHT += spec * ATTENUATION * LIGHT_COLOR / PI;
}
