shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

// League of Legends / Image 2 stylized Polar-UV Swirling Shadow Vortex on floor.
// Texture-driven via `noise_tex` (`NoiseTexture2D` or custom wispy smoke PNG in Inspector).

uniform sampler2D noise_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 outer_dark : source_color = vec3(0.10, 0.03, 0.24);
uniform vec3 swirl_purple : source_color = vec3(0.45, 0.18, 0.96);
uniform vec3 core_bright : source_color = vec3(0.88, 0.72, 1.0);
uniform float spin_speed : hint_range(0.2, 6.0) = 1.75;
uniform float twist_amount : hint_range(1.0, 10.0) = 4.8;
uniform float hdr_boost : hint_range(1.0, 3.5) = 2.0;
uniform float opacity : hint_range(0.0, 1.0) = 0.92;

void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}
	float angle = atan(p.y, p.x);

	// Polar spiral twist wrapping the noise texture inward toward the vortex eye.
	float twist = angle + (1.0 - r) * twist_amount - TIME * spin_speed;
	vec2 swirl_uv1 = vec2(cos(twist) * r * 0.65, sin(twist) * r * 0.65) + vec2(TIME * 0.12, -TIME * 0.10);
	vec2 swirl_uv2 = vec2(cos(twist * 1.4) * r * 1.15, sin(twist * 1.4) * r * 1.15) - vec2(TIME * 0.20, TIME * 0.15);

	float n1 = texture(noise_tex, swirl_uv1).r;
	float n2 = texture(noise_tex, swirl_uv2).r;

	float arms = sin(twist * 3.0 + n1 * 3.4) * 0.5 + 0.5;
	float wisp = clamp(pow(arms, 1.45) * (0.50 + 0.72 * n2), 0.0, 1.0);

	float radial = smoothstep(1.0, 0.20, r);
	float center_eye = pow(1.0 - smoothstep(0.0, 0.42, r), 2.2);
	float mask = clamp(wisp * radial + center_eye * 0.95, 0.0, 1.0);

	if (mask < 0.03) {
		discard;
	}

	vec3 col = mix(outer_dark, swirl_purple * 1.35, smoothstep(0.15, 0.68, mask));
	col = mix(col, core_bright * hdr_boost, smoothstep(0.62, 1.0, mask + center_eye * 0.45));

	ALBEDO = col;
	ALPHA = clamp(mask * opacity, 0.0, 0.94);
}
