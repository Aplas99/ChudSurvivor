shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

// Subtle vertical light-ray shimmer wall along an aura's exact outer perimeter
// (matching the delicate vertical edge rays in Image 3 while keeping the center clear).

uniform vec3 core_color : source_color = vec3(1.0, 0.92, 0.68);
uniform vec3 primary_color : source_color = vec3(1.0, 0.52, 0.14);
uniform float pulse_boost : hint_range(0.0, 1.0) = 0.0;
uniform float opacity : hint_range(0.0, 1.0) = 0.55;

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void fragment() {
	// UV.y = 0 at top, 1 at floor base on Godot open-ended CylinderMesh.
	float h = clamp(1.0 - UV.y, 0.0, 1.0);
	float x = UV.x * 64.0;
	float ray_id = floor(x);
	float ray_f = fract(x);
	float rnd = hash11(ray_id);

	// Delicate vertical light needles rising slightly from the exact rim edge.
	float needle_w = 1.0 - smoothstep(0.18, 0.48, abs(ray_f - 0.5));
	float ray_height = 0.25 + 0.65 * (0.5 + 0.5 * sin(TIME * (2.0 + rnd * 2.5) + rnd * 6.28));
	float ray_mask = needle_w * smoothstep(ray_height, 0.0, h) * (0.45 + 0.55 * rnd);

	// Clean soft glow hugging the bottom rim line.
	float base_glow = pow(1.0 - h, 3.0) * 0.55;
	float combined = clamp(base_glow + ray_mask * 0.65, 0.0, 1.0);
	float a = combined * opacity * (1.0 + 0.45 * pulse_boost) * (1.0 - smoothstep(0.82, 1.0, h));
	if (a < 0.015) {
		discard;
	}

	vec3 col = mix(primary_color * 1.25, core_color * 1.75, clamp((1.0 - h) * 0.8 + ray_mask * 0.4, 0.0, 1.0));
	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 0.85);
}
