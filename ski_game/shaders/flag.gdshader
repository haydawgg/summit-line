shader_type spatial;
render_mode cull_disabled, diffuse_burley;

// Gate panel cloth stretched between two poles. UV.x 0..1 pole to pole.
// In a MultiMesh, INSTANCE_CUSTOM.rgb carries each flag's linear colour.
uniform vec3 flag_color : source_color = vec3(0.9, 0.1, 0.08);
uniform float flutter = 1.0;
uniform float aspect = 0.75;
uniform bool instance_color = false;

varying vec3 tint;

void vertex() {
	tint = instance_color ? INSTANCE_CUSTOM.rgb : flag_color;
	// The instance origin, so every flag in a batch flutters out of phase.
	vec3 origin = MODEL_MATRIX[3].xyz;
	float k = sin(UV.x * 3.14159);
	float ph = origin.z * 0.37 + origin.x * 0.21;
	float w = sin(TIME * 6.0 + UV.x * 5.0 + UV.y * 2.0 + ph) * 0.035
			+ sin(TIME * 9.3 + UV.x * 9.0 + ph) * 0.015;
	VERTEX.z += k * (w * flutter + 0.05);
}

void fragment() {
	float stripe = smoothstep(0.80, 0.81, UV.y) * (1.0 - smoothstep(0.90, 0.91, UV.y));
	// A twin-peak crest on the cloth. Keep its aspect on the tall banners;
	// below about 12 pixels across, leave the gate colour unbroken.
	vec2 p = UV - vec2(0.5, 0.42);
	p.y *= aspect / 0.75;
	float ridge = min(abs(p.x + 0.085) * 1.38 - 0.18, abs(p.x - 0.115) * 1.38 - 0.075);
	float aa = max(fwidth(p.y - ridge) * 0.5, 0.002);
	float crest = 1.0 - smoothstep(0.044 - aa, 0.044 + aa, abs(p.y - ridge));
	crest *= 1.0 - smoothstep(0.14 - aa, 0.14 + aa, p.y);
	crest *= 1.0 - smoothstep(0.035, 0.085, fwidth(UV.x));
	ALBEDO = mix(tint, vec3(0.97), max(stripe, crest));
	ROUGHNESS = 0.65;
	BACKLIGHT = tint * 0.5;
}
