shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

// Sprite Fusion "Fire" (`FIRE` ramp) swirling ground aura ring + expanding heat
// pulse wave synced to BurnAura3D's damage tick (`pulse_progress` 0..1).

uniform float pulse_progress : hint_range(0.0, 1.0) = 0.0;
uniform float intensity : hint_range(0.0, 2.0) = 1.0;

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

vec3 fire_ramp(float t) {
	vec3 c0 = vec3(0.45, 0.08, 0.05);        // #73140d deep ember
	vec3 c1 = vec3(0.88, 0.24, 0.07) * 1.15; // #e03d12 orange-red
	vec3 c2 = vec3(1.0, 0.48, 0.12) * 1.35;  // #ff7a1f vivid flame orange
	vec3 c3 = vec3(1.0, 0.80, 0.28) * 1.65;  // #ffcc47 golden yellow
	vec3 c4 = vec3(1.0, 0.94, 0.65) * 1.95;  // #fff0a6 hot core
	float u = clamp(t, 0.0, 1.0);
	if (u > 0.80) return mix(c3, c4, (u - 0.80) / 0.20);
	if (u > 0.54) return mix(c2, c3, (u - 0.54) / 0.26);
	if (u > 0.25) return mix(c1, c2, (u - 0.25) / 0.29);
	return mix(c0, c1, u / 0.25);
}

void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}
	float angle = atan(p.y, p.x);

	// Swirling stylized fire licks around the aura perimeter.
	float n1 = vnoise(vec2(angle * 4.0 + TIME * 2.2, r * 6.0 - TIME * 2.6));
	float n2 = vnoise(vec2(angle * 9.0 - TIME * 3.4, r * 10.0 - TIME * 4.0));
	float flame_wobble = (n1 - 0.5) * 0.10 + (n2 - 0.5) * 0.05;

	// Outer burning ring (around r ~ 0.86..0.96) + subtle warm inner heat floor.
	float ring_dist = abs(r - (0.87 + flame_wobble));
	float outer_band = 1.0 - smoothstep(0.025, 0.12, ring_dist);
	float inner_glow = (1.0 - smoothstep(0.2, 0.90, r)) * 0.16 * (0.65 + 0.35 * n1);

	// Expanding tick shockwave wave sweeping from r=0.18 out to r=0.95 each pulse.
	float k = clamp(pulse_progress, 0.0, 1.0);
	float wave_r = mix(0.18, 0.95, 1.0 - pow(1.0 - k, 2.2));
	float wave_dist = abs(r - (wave_r + flame_wobble * 0.45));
	float wave_band = (1.0 - smoothstep(0.015, 0.085, wave_dist)) * (1.0 - k) * 0.95;

	float heat = clamp(outer_band * (0.68 + 0.38 * n2) + wave_band + inner_glow, 0.0, 1.0);
	if (heat < 0.08) {
		discard;
	}

	ALBEDO = fire_ramp(heat) * intensity;
	ALPHA = clamp(heat * 0.88, 0.0, 0.95);
}
