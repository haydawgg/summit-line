shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, fog_disabled;

// A single open, depth-tested shell beyond the treeline. The breeze
// follows the movement of the existing cloud shadows on the mountain.
uniform sampler2D cloud_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 sun_dir;
uniform vec2 valley_end; // distance and relative height, metres
varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// The belt slopes gently into the valley. Sample noise in world
	// coordinates so there's no seam and no drift as the camera turns.
	float altitude = world_pos.y - clamp(world_pos.z / valley_end.x, 0.0, 1.0) * valley_end.y;
	vec2 p = world_pos.xz * 0.00019 + vec2(0.0034, 0.0013) * TIME;
	p.y += altitude * 0.0013;
	float base = texture(cloud_tex, p).r;
	float detail = texture(cloud_tex, p * 3.1 + 0.37).r;
	float mist = mix(base, detail, 0.29);
	float altitude_fade = smoothstep(-180.0, 35.0, altitude)
			* (1.0 - smoothstep(90.0, 370.0, altitude));
	float facing = max(dot(normalize(world_pos - CAMERA_POSITION_WORLD), sun_dir), 0.0);
	float scatter = pow(facing, 6.0);
	float edge = smoothstep(0.4, 0.76, mist);
	vec3 light = mix(vec3(0.46, 0.61, 0.82), vec3(1.34, 0.92, 0.53), scatter);
	ALBEDO = light * (0.85 + edge * 0.28);
	ALPHA = altitude_fade * edge * 0.68;
}
