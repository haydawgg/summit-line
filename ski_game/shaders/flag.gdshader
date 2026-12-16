shader_type spatial;
render_mode cull_disabled, diffuse_burley;

// Gate panel cloth stretched between two poles. UV.x 0..1 pole to pole.
uniform vec3 flag_color : source_color = vec3(0.9, 0.1, 0.08);
uniform float flutter = 1.0;

void vertex() {
	float k = sin(UV.x * 3.14159);
	float ph = NODE_POSITION_WORLD.z * 0.37 + NODE_POSITION_WORLD.x * 0.21;
	float w = sin(TIME * 6.0 + UV.x * 5.0 + UV.y * 2.0 + ph) * 0.035
			+ sin(TIME * 9.3 + UV.x * 9.0 + ph) * 0.015;
	VERTEX.z += k * (w * flutter + 0.05);
}

void fragment() {
	float stripe = smoothstep(0.80, 0.81, UV.y) * (1.0 - smoothstep(0.90, 0.91, UV.y));
	vec3 c = mix(flag_color, vec3(0.97), stripe);
	ALBEDO = c;
	ROUGHNESS = 0.65;
	BACKLIGHT = flag_color * 0.5;
}
