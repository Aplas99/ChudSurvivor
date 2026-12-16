shader_type canvas_item;

// Semi-transparent full-screen overlay for the level-up Card Draft menu.
// - Smooth translucent dark vignette framing the paused battlefield.
// - Subtle animated radial light rays behind the card deck.
// - Expanding golden-white opening light burst signaling "time to choose".

uniform float open_progress : hint_range(0.0, 1.0) = 0.0;
uniform float flash_progress : hint_range(0.0, 1.0) = 1.0;
uniform float anim_time = 0.0;
uniform vec4 tint_color : source_color = vec4(0.03, 0.025, 0.07, 0.72);
uniform vec4 light_color : source_color = vec4(1.0, 0.90, 0.62, 1.0);

void fragment() {
	vec2 centered = (UV - vec2(0.5)) * 2.0;
	float dist = length(centered * vec2(1.0, 0.72));
	float angle = atan(centered.y, centered.x);

	// Semi-transparent backdrop: slightly clearer in the center, deeper at corners
	float vignette = smoothstep(0.18, 1.32, dist);
	float base_alpha = mix(tint_color.a * 0.78, tint_color.a * 1.12, vignette) * open_progress;

	// Soft rotating light rays behind the cards
	float ray_a = 0.5 + 0.5 * sin(angle * 10.0 + anim_time * 0.45);
	float ray_b = 0.5 + 0.5 * sin(angle * 6.0 - anim_time * 0.30);
	float rays = pow(ray_a * 0.6 + ray_b * 0.4, 2.2);
	float center_glow = exp(-dist * dist * 2.4);
	float ambient_light = center_glow * (0.12 + 0.10 * rays) * open_progress;

	// Opening light burst ring + soft center bloom that fades out smoothly
	float fp = clamp(flash_progress, 0.0, 1.0);
	float burst_fade = pow(1.0 - fp, 2.0);
	float ring_r = mix(0.05, 1.35, 1.0 - pow(1.0 - fp, 2.6));
	float ring_band = (1.0 - smoothstep(0.02, 0.14, abs(dist - ring_r))) * burst_fade;
	float center_flash = exp(-dist * dist * 3.8) * burst_fade * 0.65;

	float light_intensity = ambient_light + ring_band * 0.42 + center_flash;
	vec3 col = tint_color.rgb + light_color.rgb * light_intensity;
	float alpha = clamp(base_alpha + (ring_band * 0.30 + center_flash * 0.35), 0.0, 0.92);

	COLOR = vec4(col, alpha);
}
