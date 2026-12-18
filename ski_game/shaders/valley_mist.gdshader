shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, fog_disabled;

// Depth-tested perimeter only; nearby jumps, gates and the skier are in front.
// This is a stationary inversion along the valley, not camera-following fog.
uniform sampler2D cloud_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 sun_dir;
uniform vec2 valley_end; // distance and relative height, metres
varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float altitude = world_pos.y
			- clamp(world_pos.z / max(valley_end.x, 1.0), 0.0, 1.0) * valley_end.y;
	// Long wind lanes, not vertical noise smeared over the whole mountain.
	// Move wisps slowly through a stable height profile; no moving shell.
	vec2 uv = world_pos.xz * vec2(0.00024, 0.00013);
	// This project uses Godot's 3,600 s shader clock. Whole repeats on each
	// axis leave a continuous bank when a long session wraps back to zero.
	float phase = TIME / 3600.0;
	float mass = texture(cloud_tex, uv + vec2(phase, phase)).r;
	float wisp = texture(cloud_tex, uv * vec2(2.1, 4.2) + vec2(2.0 * phase, phase) + 0.37).r;
	float deck = 65.0 + (mass - 0.5) * 150.0 + (wisp - 0.5) * 30.0;
	float above = altitude - deck;
	float inversion = smoothstep(-200.0, -50.0, above) * (1.0 - smoothstep(-12.0, 75.0, above));
	float crest = 1.0 - smoothstep(0.0, 36.0, abs(above));
	float gaps = smoothstep(0.30, 0.72, mass * 0.76 + wisp * 0.24);
	float facing = clamp(dot(normalize(world_pos - CAMERA_POSITION_WORLD), sun_dir), 0.0, 1.0);
	vec3 shade = mix(vec3(0.47, 0.62, 0.78), vec3(0.85, 0.85, 0.81), crest * 0.63);
	ALBEDO = mix(shade, vec3(1.08, 0.93, 0.75), pow(facing, 5.0) * (0.35 + crest * 0.65));
	ALPHA = inversion * gaps * 0.53;
}
