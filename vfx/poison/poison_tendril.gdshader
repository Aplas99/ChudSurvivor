shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

// League of Legends / Image 4 stylized Poison / DoT Spread Tendril ribbon.
// Texture-driven via `noise_tex` (`NoiseTexture2D` or custom organic alpha mask PNG).

uniform sampler2D noise_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 head_color : source_color = vec3(0.78, 1.0, 0.22);  // #c7ff38 lime glow
uniform vec3 mid_color : source_color = vec3(0.14, 0.82, 0.24);  // #24d13d toxic green
uniform vec3 tail_dark : source_color = vec3(0.03, 0.14, 0.05);  // #08240d dark shadow
uniform float hdr_boost : hint_range(1.0, 4.0) = 2.4;
uniform float opacity : hint_range(0.0, 1.0) = 1.0;
uniform float scroll_speed : hint_range(0.5, 8.0) = 1.35;

void fragment() {
	float along = clamp(UV.x, 0.0, 1.0); // 0 = bright head, 1 = shredded tail
	float d = abs(UV.y - 0.5) * 2.0;

	float n1 = texture(noise_tex, vec2(along * 1.4 - TIME * scroll_speed, UV.y * 0.9)).r;
	float n2 = texture(noise_tex, vec2(along * 2.8 - TIME * scroll_speed * 1.45, UV.y * 1.9 + 0.37)).r;
	float wisps = n1 * 0.65 + n2 * 0.35;

	float half_w = mix(0.88, 0.26, along) + (wisps - 0.5) * 0.44 * along;
	float ribbon = 1.0 - smoothstep(max(half_w * 0.35, 0.04), max(half_w, 0.08), d);

	float erode_thresh = smoothstep(0.26, 0.95, along) * 0.72;
	float shred = smoothstep(erode_thresh, erode_thresh + 0.22, wisps + (1.0 - along) * 0.46);
	float alpha = ribbon * shred * (1.0 - smoothstep(0.82, 1.0, along)) * opacity;
	if (alpha < 0.03) {
		discard;
	}

	float head_glow = pow(1.0 - smoothstep(0.0, 0.34, along), 1.6);
	float core_line = (1.0 - smoothstep(0.05, 0.38, d)) * (1.0 - along * 0.75);
	vec3 col = mix(tail_dark, mid_color * 1.35, smoothstep(0.2, 0.85, 1.0 - along * 0.7 + wisps * 0.35));
	col = mix(col, head_color * hdr_boost, clamp(head_glow + core_line * 0.75, 0.0, 1.0));

	ALBEDO = col;
	ALPHA = clamp(alpha * 0.94, 0.0, 1.0);
}
