shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

// Expanding crisp pickup ring adapted from Sprite Fusion's `pickup.ts` rings:
// Transitions from bright WH core to LI accent with crisp stylized breakup.

uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform vec3 early_color : source_color = vec3(1.0, 0.984, 0.91);
uniform vec3 late_color : source_color = vec3(1.0, 0.824, 0.263);
uniform vec3 rim_color : source_color = vec3(0.957, 0.663, 0.137);
uniform float hdr_boost : hint_range(1.0, 4.0) = 2.2;

float bayer4(vec2 p) {
	ivec2 ip = ivec2(mod(floor(p), 4.0));
	int idx = ip.y * 4 + ip.x;
	const float m[16] = float[16](
		0.0, 8.0, 2.0, 10.0,
		12.0, 4.0, 14.0, 6.0,
		3.0, 11.0, 1.0, 9.0,
		15.0, 7.0, 13.0, 5.0
	);
	return (m[idx] + 0.5) / 16.0;
}

void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float dist = length(p);

	float k = clamp(progress, 0.0, 1.0);
	float eased = 1.0 - pow(1.0 - k, 3.0);
	float radius = mix(0.14, 0.92, eased);

	float half_thick = mix(0.075, 0.022, k);
	float rim_thick = half_thick + 0.024;
	float r_dist = abs(dist - radius);
	if (r_dist > rim_thick) {
		discard;
	}

	float alpha = clamp(1.18 - k * 1.15, 0.0, 1.0);
	if (alpha < 0.85 && alpha <= bayer4(floor(UV * 36.0)) * 0.85) {
		discard;
	}

	vec3 core = k < 0.3 ? early_color : late_color;
	bool is_rim = r_dist > half_thick;
	ALBEDO = (is_rim ? rim_color * 1.3 : core * hdr_boost);
	ALPHA = clamp(alpha * (is_rim ? 0.78 : 1.0), 0.0, 1.0);
}
