shader_type canvas_item;

// Screen-space Bullet Time overlay (Bayonetta / Witch-Time feel):
// - Expanding cyan-white time-warp ripple ring on activation (`warp_progress` 0..1).
// - Cool electric-cyan & deep-indigo radial edge vignette with subtle animated
//   speed-line shimmer around the screen border while Bullet Time is active.

uniform float strength : hint_range(0.0, 1.0) = 0.0;
uniform float warp_progress : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec2 centered = (UV - vec2(0.5)) * 2.0;
	// Aspect-compensated radial distance (roughly 0 at center, ~1.25 at corners).
	float dist = length(centered * vec2(1.0, 0.65));
	float angle = atan(centered.y, centered.x);

	// Radial edge vignette framing the screen in cool electric indigo + cyan rim.
	float vig = smoothstep(0.45, 1.18, dist);
	float streaks = 0.72 + 0.28 * sin(angle * 28.0 + TIME * 6.5) * sin(angle * 11.0 - TIME * 3.2);
	vec3 edge_col = mix(vec3(0.07, 0.14, 0.36), vec3(0.28, 0.78, 1.0), smoothstep(0.72, 1.18, dist) * streaks);

	// Expanding time-warp pulse ring sweeping across the whole viewport at activation.
	float wp = clamp(warp_progress, 0.0, 1.0);
	float ring_r = mix(0.06, 1.38, 1.0 - pow(1.0 - wp, 2.4));
	float ring_band = (1.0 - smoothstep(0.015, 0.075, abs(dist - ring_r))) * (1.0 - wp);

	vec3 col = mix(edge_col, vec3(0.75, 0.96, 1.0), clamp(ring_band * 1.4, 0.0, 1.0));
	float alpha = clamp(vig * 0.48 * strength + ring_band * 0.52, 0.0, 0.78);

	COLOR = vec4(col, alpha);
}
