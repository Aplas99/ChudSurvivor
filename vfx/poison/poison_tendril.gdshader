shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

// League of Legends / Image 4 stylized Poison / DoT Spread Tendril ribbon:
// - Bright glowing toxic head (`UV.x = 0`) tapering into a smoky, shredded tail (`UV.x = 1`)
// - Scrolling organic noise erosion tears the trailing wake into wisps & flecks
// - Color-reusable via uniforms (Poison Lime, Burn Amber, Shadow Violet)

uniform vec3 head_color : source_color = vec3(0.78, 1.0, 0.22);  // #c7ff38 lime glow
uniform vec3 mid_color : source_color = vec3(0.14, 0.82, 0.24);  // #24d13d toxic green
uniform vec3 tail_dark : source_color = vec3(0.03, 0.14, 0.05);  // #08240d dark shadow
uniform float hdr_boost : hint_range(1.0, 4.0) = 2.4;
uniform float opacity : hint_range(0.0, 1.0) = 1.0;
uniform float scroll_speed : hint_range(0.5, 8.0) = 3.2;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

void fragment() {
	float along = clamp(UV.x, 0.0, 1.0); // 0 = bright head, 1 = shredded tail
	float d = abs(UV.y - 0.5) * 2.0;

	// Scrolling organic noise carves the ribbon into wispy tendrils toward the tail.
	float n1 = vnoise(vec2(along * 6.5 - TIME * scroll_speed, UV.y * 4.0));
	float n2 = vnoise(vec2(along * 14.0 - TIME * scroll_speed * 1.4, UV.y * 8.5 + 2.3));
	float wisps = n1 * 0.65 + n2 * 0.35;

	float half_w = mix(0.88, 0.26, along) + (wisps - 0.5) * 0.42 * along;
	float ribbon = 1.0 - smoothstep(max(half_w * 0.35, 0.04), max(half_w, 0.08), d);

	// Tear holes in the tail using scrolling erosion threshold.
	float erode_thresh = smoothstep(0.28, 0.96, along) * 0.72;
	float shred = smoothstep(erode_thresh, erode_thresh + 0.22, wisps + (1.0 - along) * 0.45);
	float alpha = ribbon * shred * (1.0 - smoothstep(0.82, 1.0, along)) * opacity;
	if (alpha < 0.03) {
		discard;
	}

	// Bright glowing head fading through vibrant mid-color to dark shadow-tinted wisps.
	float head_glow = pow(1.0 - smoothstep(0.0, 0.34, along), 1.6);
	float core_line = (1.0 - smoothstep(0.05, 0.38, d)) * (1.0 - along * 0.75);
	vec3 col = mix(tail_dark, mid_color * 1.35, smoothstep(0.2, 0.85, 1.0 - along * 0.7 + wisps * 0.35));
	col = mix(col, head_color * hdr_boost, clamp(head_glow + core_line * 0.75, 0.0, 1.0));

	ALBEDO = col;
	ALPHA = clamp(alpha * 0.94, 0.0, 1.0);
}
