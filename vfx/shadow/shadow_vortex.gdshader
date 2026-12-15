shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

// League of Legends / Image 2 stylized Polar-UV Swirling Shadow Vortex on floor.
// Twists multi-octave smoke noise into spiraling dark-purple energy arms feeding
// into a luminous lavender core beneath the character.

uniform vec3 outer_dark : source_color = vec3(0.10, 0.03, 0.24);
uniform vec3 swirl_purple : source_color = vec3(0.45, 0.18, 0.96);
uniform vec3 core_bright : source_color = vec3(0.88, 0.72, 1.0);
uniform float spin_speed : hint_range(0.2, 6.0) = 1.75;
uniform float hdr_boost : hint_range(1.0, 3.5) = 2.0;
uniform float opacity : hint_range(0.0, 1.0) = 0.92;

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

float fbm(vec2 p) {
	float v = 0.0;
	v += vnoise(p) * 0.55;
	v += vnoise(p * 2.1 + vec2(3.7, 1.9)) * 0.30;
	v += vnoise(p * 4.3 - vec2(1.2, 5.4)) * 0.15;
	return v;
}

void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}
	float angle = atan(p.y, p.x);

	// Polar spiral twist: angle winds tightly as r approaches center.
	float twist = angle + (1.0 - r) * 4.8 - TIME * spin_speed;
	vec2 swirl_uv1 = vec2(cos(twist) * r * 2.6, sin(twist) * r * 2.6) + vec2(TIME * 0.25, -TIME * 0.2);
	vec2 swirl_uv2 = vec2(cos(twist * 1.4) * r * 4.2, sin(twist * 1.4) * r * 4.2) - vec2(TIME * 0.4, TIME * 0.3);

	float n1 = fbm(swirl_uv1);
	float n2 = fbm(swirl_uv2);

	// 3 spiraling wispy shadow arms wrapping into the core.
	float arms = sin(twist * 3.0 + n1 * 3.2) * 0.5 + 0.5;
	float wisp = clamp(pow(arms, 1.45) * (0.55 + 0.65 * n2), 0.0, 1.0);

	// Radial falloff: bright glowing eye at center, fading cleanly at r=1.0.
	float radial = smoothstep(1.0, 0.22, r);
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
