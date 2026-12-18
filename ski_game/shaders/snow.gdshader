shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Snow + rock terrain. UV.x = lateral offset from course centre line (m),
// UV.y = piste half width (m). Piste gets groomed corduroy, the rest is
// wind-sculpted powder; steep faces expose layered rock with snow caught
// on ledges and in the gullies that run down the fall line.

uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_fine : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_mid : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 snow_color : source_color = vec3(0.95, 0.965, 0.99);
uniform vec3 rock_color : source_color = vec3(0.30, 0.27, 0.245);
uniform vec3 rock_dark : source_color = vec3(0.12, 0.115, 0.115);
uniform vec3 dye_color : source_color = vec3(0.08, 0.32, 0.95);
uniform float course_len = 2500.0;
uniform float sparkle = 1.0;
uniform float rock_amount = 1.0;
// Drifting cloud shadows on the far landscape (direction toward the sun).
uniform sampler2D cloud_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform float cloud_shadow = 0.0;

varying vec3 wpos;
varying vec3 wnorm;
varying vec2 lat;
varying float glint;
varying vec3 glint_n;
varying float snowy;
varying float burnish;
varying float shade;

vec3 hash33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}

// Coverage of a cloud deck 2.6 km up, along the ray toward the sun. Only
// beyond ~300 m, where the trees and the skier are too small to need it.
float cloud_shade(vec3 p, float dist, vec3 dpx, vec3 dpy) {
	if (cloud_shadow <= 0.0) {
		return 1.0;
	}
	float k = 1.0 / max(sun_dir.y, 0.1);
	vec3 c = p + sun_dir * ((2600.0 - p.y) * k);
	vec2 uv = c.xz * 0.00024 + vec2(TIME * 0.0034, TIME * 0.0013);
	vec2 gx = (dpx.xz - sun_dir.xz * dpx.y * k) * 0.00024;
	vec2 gy = (dpy.xz - sun_dir.xz * dpy.y * k) * 0.00024;
	float n = textureGrad(cloud_tex, uv, gx, gy).r * 0.7
			+ textureGrad(cloud_tex, uv * 3.1 + 0.37, gx * 3.1, gy * 3.1).r * 0.3;
	return 1.0 - smoothstep(0.55, 0.68, n) * cloud_shadow * smoothstep(250.0, 550.0, dist);
}

// Coverage of a spray mark along either side of the piste. Filter in
// metres before wrapping the pattern: at grazing angles the 3 m dashes
// merge to their mean instead of breaking into a dotted trail of sparks.
float edge_dye(float offset, float z) {
	float pixel = max(fwidth(offset), 0.09);
	float along_pixel = fwidth(z);
	float half_band = 0.105;
	float overlap = half_band + 0.5 * pixel - abs(offset);
	if (overlap <= 0.0) {
		return 0.0;
	}
	float band = min(1.0, min(overlap, 2.0 * half_band) / pixel);
	float dash = 1.0 - smoothstep(0.21, 0.36, abs(fract(z / 3.0) - 0.5));
	return band * mix(0.5 + 0.5 * dash, 0.785, smoothstep(0.3, 1.5, along_pixel));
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
	// Evaluate derivatives before the distance/material branches. The ring
	// never needs sub-metre grain or piste wear.
	vec3 dpx = dFdx(wpos);
	vec3 dpy = dFdy(wpos);
	float sml = 0.5;
	if (dist < 260.0) {
		sml = textureGrad(noise_tex, wpos.xz * 0.21, dpx.xz * 0.21, dpy.xz * 0.21).r;
	}

	float ad = abs(lat.x);
	float on_course = step(-60.0, wpos.z) * step(wpos.z, course_len + 400.0);
	float piste = (1.0 - smoothstep(lat.y - 1.5, lat.y + 3.0, ad)) * on_course;

	// ---- normal detail (world space perturbation)
	vec3 nm = texture(normal_mid, wpos.xz * 0.045).xyz * 2.0 - 1.0;
	float fine_fade = 1.0 - smoothstep(12.0, 70.0, dist);
	vec2 pert = nm.xy * mix(0.45, 0.12, piste);
	if (fine_fade > 0.0) {
		vec2 nf = textureGrad(normal_fine, wpos.xz * 0.35, dpx.xz * 0.35, dpy.xz * 0.35).xy * 2.0 - 1.0;
		pert += nf * mix(0.24, 0.14, piste) * fine_fade;
	}

	// The fall line runs along Z. Only steep cross-slope cuts should read
	// as banks, not the pitch of the takeoff or the landing itself. Use
	// the mesh normal before adding grain, so the boundary stays still.
	float bank = piste * smoothstep(0.11, 0.30, abs(gn.x))
			* (1.0 - smoothstep(80.0, 160.0, dist));
	float groomed = piste - bank;

	// The tiller leaves a compacted overlap on one side of each pass and
	// pushes a low ridge of loose snow up the other. Keep this relief in
	// course space so it bends with the run, even across mesh LODs.
	// Tiller passes follow the course, but do not form rigid runway stripes.
	// This broad bend is common to the swath, its lip, and its corduroy.
	float bend = 0.78 * sin(wpos.z * 0.031) + 0.31 * sin(wpos.z * 0.081 + lat.x * 0.11);
	float across = lat.x + bend + (med - 0.5) * 0.21;
	float footprint = fwidth(across); // metres per pixel, before wrapping
	float seam = 0.0;
	float overlap = 0.0;
	float ridge = 0.0;
	float trough = 0.0;
	// A groomer brushes alternate passes in opposite directions. The
	// change reads across an entire 4.4 m swath after fine grooves vanish.
	burnish = 0.0;
	if (groomed > 0.0 && dist < 140.0) {
		float pass_angle = (across / 4.4 + 0.27) * PI;
		// Looking back uphill reverses the brushed highlight. From
		// directly above it nearly vanishes instead of painting stripes.
		float lay = smoothstep(-0.35, 0.35, cos(pass_angle)) * 2.0 - 1.0;
		float downrun_view = (wpos.z - CAMERA_POSITION_WORLD.z) / max(dist, 0.01);
		float nap = 0.5 + 0.5 * lay * downrun_view;
		float fade = 1.0 - smoothstep(48.0, 140.0, dist);
		burnish = groomed * fade * (1.0 - smoothstep(0.6, 2.0, footprint))
				* (0.22 + 0.78 * nap) * (0.50 + 0.50 * big);
	}
	if (groomed > 0.0 && dist < 115.0 && footprint < 0.58) {
		float pass_x = (fract(across / 4.4 + 0.27) - 0.5) * 4.4;
		seam = (1.0 - smoothstep(0.0, 0.13, abs(pass_x)))
				* (1.0 - smoothstep(0.04, 0.16, footprint)) * groomed * fine_fade;
		float pass_fade = groomed * (1.0 - smoothstep(35.0, 115.0, dist))
				* (1.0 - smoothstep(0.16, 0.58, footprint));
		overlap = (1.0 - smoothstep(0.0, 0.78, abs(pass_x - 0.22)))
				* pass_fade * (0.35 + med);
		ridge = (1.0 - smoothstep(0.0, 0.36, abs(pass_x + 0.27)))
				* pass_fade * (0.5 + sml);
		pert.x += (pass_x + 0.27) * ridge * 0.58 - seam * pass_x * 2.8;

		// Forty comb teeth per 4.4 m pass. Average out the grooves before
		// their spacing falls below two pixels. The wider seam lasts longer.
		float pressure = groomed * fine_fade * (0.65 + 0.65 * sml)
				* (1.0 - 0.52 * overlap) * (1.0 - 0.30 * burnish);
		float comb = pressure * (1.0 - smoothstep(0.014, 0.045, footprint));
		trough = 0.5 * pressure;
		if (comb > 0.0) {
			float phase = across * (6.2831853 / 0.11);
			pert.x += sin(phase) * (0.16 * comb);
			trough -= 0.5 * cos(phase) * comb;
		}
	}

	// Outside the tiller's reach the wind lays elongated slabs obliquely
	// across the fall line. Read a seeded normal in wind space and rotate
	// its crosswind slope back into world space. Mips suppress distant
	// detail; the broad material remains quiet beyond the piste shoulders.
	float wind = (1.0 - groomed) * (1.0 - smoothstep(45.0, 130.0, dist));
	float wind_cut = 0.0;
	if (wind > 0.0) {
		vec2 crosswind = vec2(0.64, 0.77);
		vec2 downwind = vec2(-crosswind.y, crosswind.x);
		mat2 wind_basis = mat2(crosswind * 0.13, downwind * 0.016);
		vec2 uv = wpos.xz * wind_basis;
		vec2 wind_n = textureGrad(normal_mid, uv, dpx.xz * wind_basis, dpy.xz * wind_basis).xy * 2.0 - 1.0;
		wind_cut = wind_n.x * wind * (0.50 + 0.50 * med);
		pert += crosswind * wind_cut * 0.57 + downwind * (wind_n.y * wind * 0.055);
	}

	// A soft windrow of kicked-up snow runs just outside the last pass.
	// Shape only its normals, never player height or the painted boundary.
	float border = ad - lat.y - 0.55 + (med - 0.5) * 0.85;
	float windrow = on_course * (1.0 - smoothstep(0.05, 1.10, abs(border)))
			* (1.0 - smoothstep(35.0, 105.0, dist));
	pert.x += sign(lat.x) * clamp(border * 2.2, -1.0, 1.0) * windrow * 0.17;

	// ---- mountain faces
	// Gentle ground (normal.y above 0.92) can never expose rock or scour,
	// so the piste and most snowfields skip this block entirely. Inside the
	// branch, explicit gradients keep the texture filtering well defined.
	float rock = 0.0;
	float scour = 0.0;
	float gully = 0.5;
	float ledge = 1.0;
	vec3 rock_c = rock_color;
	if (gn.y < 0.92 && piste < 0.999 && rock_amount > 0.0) {
		// Triplanar weights. The side projections are stretched vertically,
		// so their noise runs down the fall line like couloirs and rock ribs.
		vec3 bw = pow(abs(gn), vec3(4.0));
		bw /= (bw.x + bw.y + bw.z);
		vec2 sb = vec2(0.0035, 0.0018);
		vec2 sg = vec2(0.009, 0.0016);
		float tri_big = textureGrad(noise_tex, wpos.zy * sb, dpx.zy * sb, dpy.zy * sb).r * bw.x
				+ big * bw.y
				+ textureGrad(noise_tex, wpos.xy * sb, dpx.xy * sb, dpy.xy * sb).r * bw.z;
		gully = textureGrad(noise_tex, wpos.zy * sg, dpx.zy * sg, dpy.zy * sg).r * bw.x
				+ textureGrad(noise_tex, wpos.xz * 0.006, dpx.xz * 0.006, dpy.xz * 0.006).r * bw.y
				+ textureGrad(noise_tex, wpos.xy * sg, dpx.xy * sg, dpy.xy * sg).r * bw.z;
		float tri_med = textureGrad(noise_tex, wpos.zy * 0.02, dpx.zy * 0.02, dpy.zy * 0.02).r * bw.x
				+ med * bw.y
				+ textureGrad(noise_tex, wpos.xy * 0.02, dpx.xy * 0.02, dpy.xy * 0.02).r * bw.z;
		// Horizontal strata: ledges that hold snow, darker bands between them.
		vec2 su = vec2((wpos.x + wpos.z) * 0.0025, wpos.y * 0.03);
		vec2 sux = vec2((dpx.x + dpx.z) * 0.0025, dpx.y * 0.03);
		vec2 suy = vec2((dpy.x + dpy.z) * 0.0025, dpy.y * 0.03);
		float strata = textureGrad(noise_tex, su, sux, suy).r;
		ledge = smoothstep(0.55, 0.7, strata);

		// Snow sticks below ~48 degrees, more in gullies and on ledges, and
		// is stripped from the ribs between them. Breakup only matters on
		// steep ground, so moderate slopes stay white instead of freckling.
		float breakup = 1.0 - smoothstep(0.62, 0.92, gn.y);
		float hold = gn.y + ((gully - 0.5) * 0.4 + (tri_big - 0.5) * 0.3 + (tri_med - 0.5) * 0.05) * breakup
				+ ledge * 0.07;
		rock = (1.0 - smoothstep(0.64, 0.69, hold)) * (1.0 - piste) * rock_amount;
		// Thin, wind-scoured snow at the rock margins.
		scour = smoothstep(0.69, 0.76, hold) * (1.0 - smoothstep(0.76, 0.9, hold)) * (1.0 - piste) * rock_amount;

		rock_c = mix(rock_dark, rock_color, smoothstep(0.25, 0.75, tri_med * 0.6 + strata * 0.4));
		rock_c *= mix(0.7, 1.08, smoothstep(0.3, 0.7, gully));
		rock_c = mix(rock_c, rock_c * vec3(1.12, 1.0, 0.88), smoothstep(0.45, 0.75, tri_big));
		rock_c *= mix(0.78, 1.0, ledge);
	}

	vec3 snow_c = snow_color * (0.95 + 0.06 * big);
	// Cool the compressed surface and recover shape under warm light.
	// The broad change follows the actual sun-facing slope of each jump,
	// independent of the corduroy and without drawing artificial lip lines.
	float lee = 1.0 - smoothstep(0.34, 0.68, dot(gn, sun_dir));
	float ice = (0.22 + 0.52 * lee + 0.32 * (med - 0.5)) * groomed;
	snow_c *= vec3(1.0) - vec3(0.38, 0.19, 0.032) * ice;
	snow_c *= vec3(1.0) - vec3(0.21, 0.145, 0.068) * (trough + seam + 0.78 * overlap);
	snow_c += vec3(0.074, 0.062, 0.042) * ridge;
	// The polished tiller face is dense and cool, its soft side picks up
	// diffuse light. Keep the blue course-edge dye the strongest cue.
	snow_c *= vec3(1.0) - vec3(0.145, 0.096, 0.040) * burnish;
	snow_c *= vec3(1.0) - vec3(0.14, 0.080, 0.036) * max(-wind_cut, 0.0);
	// Dense blue snow on cut faces separates the groomed line from its shoulders.
	snow_c *= mix(vec3(1.0), vec3(0.48, 0.71, 0.94), bank);
	// Wind-polished drifts in the shade stay cooler than the open powder.
	float drift = (1.0 - piste) * (0.28 + 0.72 * lee) * (1.0 - med);
	snow_c *= vec3(1.0) - vec3(0.32, 0.18, 0.07) * drift;
	snow_c = mix(snow_c, snow_c * vec3(0.9, 0.92, 0.95), scour * 0.6);

	// rock faces read their own coarse relief, not the snow ripples
	pert = mix(pert, nm.xy * 0.7, rock);
	vec3 n = normalize(gn + vec3(pert.x, 0.0, pert.y));

	// ---- blue dye lines along the piste edges
	float dye = edge_dye(ad - (lat.y - 1.0), wpos.z);
	dye *= step(0.0, wpos.z) * step(wpos.z, course_len)
			* (0.6 + 0.4 * sml) * (1.0 - smoothstep(60.0, 260.0, dist));

	vec3 alb = mix(snow_c, rock_c, rock);
	alb = mix(alb, dye_color, dye * 0.75);

	ALBEDO = alb;
	ROUGHNESS = mix(mix(0.80, 0.71, piste) - 0.17 * burnish, 0.92, rock);
	SPECULAR = mix(0.4, 0.25, rock);
	// Gullies and the undersides of ledges see less sky.
	AO = mix(1.0, mix(0.55, 1.0, smoothstep(0.25, 0.65, gully)) * mix(0.8, 1.0, ledge), rock);
	AO_LIGHT_AFFECT = 0.15;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	snowy = 1.0 - rock;
	shade = dist > 250.0 ? cloud_shade(wpos, dist, dpx, dpy) : 1.0;

	// Sparse crystals are pinned in the surface plane, not sliced through
	// 3-D cells as the slope pitches. A soft footprint fades each
	// spot before it aliases; the broader snow sheen remains underneath.
	float facet_px = max(length(dpx.xz), length(dpy.xz)) * 18.0;
	float sp_fade = (1.0 - smoothstep(5.0, 30.0, dist)) * sparkle
			* (1.0 - rock) * (1.0 - dye) * (1.0 - 0.50 * burnish);
	glint = 0.0;
	glint_n = NORMAL;
	if (facet_px < 0.85 && sp_fade > 0.0) {
		vec2 cp = wpos.xz * 18.0;
		vec3 cell = vec3(floor(cp), 9.0);
		vec3 seed = hash33(cell);
		float radius = 0.10 + 0.12 * seed.x;
		float aa = clamp(0.45 * facet_px, 0.035, 0.23);
		vec2 local = fract(cp) - (0.34 + seed.yz * 0.32);
		float spot = 1.0 - smoothstep(max(0.0, radius - aa), radius + aa, length(local));
		glint = step(0.88, seed.x) * spot * sp_fade * (1.0 - smoothstep(0.22, 0.85, facet_px));
		vec2 tilt = (seed.yz - 0.5) * 1.6;
		vec3 facet = normalize(n + vec3(tilt.x, 0.0, tilt.y));
		glint_n = (VIEW_MATRIX * vec4(facet, 0.0)).xyz;
	}
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	// Snow scatters light under its surface, so its terminator is soft.
	// Rock is a plain rough diffuser and keeps a hard light/shadow split.
	float wrap = clamp((ndl + 0.2) / 1.2, 0.0, 1.0);
	float lam = mix(clamp(ndl, 0.0, 1.0), wrap, 0.35 * snowy);
	DIFFUSE_LIGHT += lam * ATTENUATION * shade * LIGHT_COLOR / PI;

	vec3 H = normalize(LIGHT + VIEW);
	float nh = max(dot(NORMAL, H), 0.0);
	float lit = clamp(ndl * 4.0, 0.0, 1.0) * ATTENUATION * shade;
	float spec = pow(nh, 28.0) * (0.05 + 0.10 * burnish) * lit * snowy;
	float fres = pow(1.0 - max(dot(NORMAL, VIEW), 0.0), 5.0);
	spec += fres * 0.12 * lit * snowy;
	// Looking toward the sun, sunlit snow glows (forward scattering).
	float fwd = pow(max(dot(-VIEW, LIGHT), 0.0), 8.0);
	spec += fwd * 0.18 * lit * snowy;
	if (glint > 0.0) {
		float gh = max(dot(normalize(glint_n), H), 0.0);
		// A crystal catches the sun, but should not turn solid white and
		// flash on alternate frames when the skier moves.
		spec += pow(gh, 44.0) * glint * 2.8 * lit;
	}
	SPECULAR_LIGHT += spec * LIGHT_COLOR / PI;
}
