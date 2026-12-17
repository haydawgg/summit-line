shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, skip_vertex_transform;

// One MultiMesh, with one birth time and ski basis per packet. The first
// three cards carry fine mist, the rest are faster, more ballistic grains.
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform float clock;
uniform float lifetime;
uniform float packet;
varying flat vec3 tint;
varying flat float opacity;
varying flat float mist;
varying vec2 grain_uv;

vec3 scatter(float id) {
	vec3 p = fract(id * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}

void vertex() {
	// INSTANCE_CUSTOM holds birth time, signed strength and slope-local velocity.
	float age = max(clock - INSTANCE_CUSTOM.x, 0.0);
	float power = abs(INSTANCE_CUSTOM.y);
	float side = sign(INSTANCE_CUSTOM.y);
	vec2 motion = INSTANCE_CUSTOM.zw;
	// Reconstruct the original card ID in the packet ring for identical scatter.
	float slot = UV2.x;
	float index = float(INSTANCE_ID) * packet + slot;
	vec3 rnd = scatter(index + fract(INSTANCE_CUSTOM.x) * 57.0);
	mist = 1.0 - step(3.0, slot);
	float layer = slot == 1.0 ? 0.42 : 1.0;
	float life = age / (lifetime * mix(0.58, 1.0, rnd.x));
	float curl = 1.0 - exp(-2.6 * age);
	// Start at the outside tail, except for a lower veil off the other ski.
	// Let a sideways stop kick up powder along the length of the edge.
	float slip = min(abs(motion.x) * 0.10, 1.0);
	vec3 p = vec3(slot == 1.0 ? -side * 0.12 : side * 0.12, 0.03,
				  mix(-0.56, (rnd.y - 0.5) * 1.3, slip));
	p.xz += motion * (0.24 * curl);
	p.x += side * (0.40 + 1.8 * rnd.x) * power * layer * curl;
	p.y += (0.85 + 3.65 * power * layer) * (0.48 + 0.62 * rnd.z) * age
			- mix(5.3, 3.6, mist) * age * age;

	// Offset in view space, so switching to the side camera reveals the
	// same cloud rather than changing the shape of its trajectory.
	float width = mix(0.012 + 0.034 * rnd.y, 0.23 + 1.65 * curl, mist) * (0.52 + 0.7 * power);
	float fade = 1.0 - smoothstep(0.26, 1.0, life);
	float alpha = smoothstep(0.0, 0.025, age) * fade * power;
	opacity = alpha * mix(0.97, 0.53, mist);
	vec3 center = (MODELVIEW_MATRIX * vec4(p, 1.0)).xyz;
	opacity *= smoothstep(0.75, 2.2, -center.z);
	VERTEX = center + vec3(VERTEX.xy * vec2(1.0, 0.90) * width * step(life, 1.0), 0.0);
	grain_uv = UV * 0.48 + rnd.yz + vec2(0.0, age * 0.16);
	tint = mix(vec3(3.5, 3.8, 4.2), vec3(1.2, 1.45, 1.72), mist);
}

void fragment() {
	vec2 d = UV * 2.0 - 1.0;
	float r = dot(d, d);
	float n = texture(grain, grain_uv).r;
	float veil = smoothstep(0.0, 0.64, 0.89 - r + 1.3 * (n - 0.5));
	float crystal = 1.0 - smoothstep(0.12, 0.95, r);
	ALBEDO = tint * mix(1.0, 0.45 + 1.1 * n + (0.5 - UV.y) * 0.75, mist);
	ALPHA = opacity * mix(crystal, veil * (0.42 + n), mist);
}
