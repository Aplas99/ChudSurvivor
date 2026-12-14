shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_opaque;

// Stylized 3D electric shockwave ring adapted from Sprite Fusion's `impact()` ring:
// Crisp jagged electric ring expanding across the floor / impact plane with
// ice-white -> bright sky-cyan core, deep cobalt-indigo rim, and crackling gaps.

uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform vec3 early_color : source_color = vec3(0.91, 0.97, 1.0); // VOLT[1] #e9f8ff
uniform vec3 late_color : source_color = vec3(0.37, 0.69, 1.0);  // VOLT[3] #5eb0ff
uniform vec3 rim_color : source_color = vec3(0.28, 0.20, 0.77);   // VOLT[5] #4733c4
uniform float hdr_boost : hint_range(1.0, 4.0) = 2.4;

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void fragment() {
	vec2 centered = (UV - vec2(0.5)) * 2.0;
	float dist = length(centered);
	float angle = atan(centered.y, centered.x);

	float k = clamp(progress, 0.0, 1.0);
	float eased = 1.0 - pow(1.0 - k, 3.0);
	float radius = mix(0.16, 0.90, eased);

	// High-frequency electric jaggedness along the ring perimeter.
	float jag = sin(angle * 15.0 + k * 22.0) * 0.024
		+ sin(angle * 31.0 - k * 38.0) * 0.014
		+ cos(angle * 53.0 + k * 14.0) * 0.007;
	float r_dist = abs(dist - (radius + jag));

	float core_half = mix(0.055, 0.016, k);
	float rim_half = core_half + mix(0.042, 0.018, k);
	if (r_dist > rim_half) {
		discard;
	}

	// Electric dash breakup as the ring expands and dissipates.
	float seg_idx = floor((angle + 3.14159265) / 6.2831853 * 48.0);
	float seg_rnd = hash11(seg_idx + floor(k * 12.0) * 7.0);
	float alpha = clamp(1.18 - k * 1.12, 0.0, 1.0);
	if (k > 0.35 && seg_rnd > alpha * 1.15) {
		discard;
	}

	vec3 core = mix(early_color, late_color, smoothstep(0.15, 0.55, k));
	bool is_rim = r_dist > core_half;
	vec3 col = is_rim ? rim_color * 1.45 : core * hdr_boost;

	ALBEDO = col;
	ALPHA = clamp(alpha * (is_rim ? 0.92 : 1.0), 0.0, 1.0);
}
