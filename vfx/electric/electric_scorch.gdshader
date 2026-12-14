shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

// Stylized 3D lightning ground scorch crater adapted from Sprite Fusion's `scorch()`:
// Dark charred soot footprint (#0d0a12 / #17121d) with jagged radial Lichtenberg
// cracks glowing electric-cyan/white at impact, cooling through brief amber ember
// into dark scorched stone.

uniform float heat : hint_range(0.0, 1.0) = 1.0;
uniform float opacity : hint_range(0.0, 1.0) = 1.0;
uniform float seed = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7) + seed * 13.7);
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
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float r = length(p);
	float angle = atan(p.y, p.x);

	// Organic jagged crater silhouette.
	float n1 = vnoise(p * 4.5 + vec2(seed));
	float n2 = vnoise(p * 11.0 - vec2(seed * 1.7));
	float edge_r = 0.88 - n1 * 0.24 - n2 * 0.12;
	if (r > edge_r) {
		discard;
	}

	// Radial lightning-strike crack pattern (Lichtenberg veins).
	float spoke_warp = (n1 - 0.5) * 0.65 + (n2 - 0.5) * 0.25;
	float spokes = abs(sin(angle * 7.0 + spoke_warp * 5.0));
	float sub_spokes = abs(sin(angle * 15.0 - spoke_warp * 8.0 + 1.1));
	float crack_mask = (1.0 - smoothstep(0.0, 0.14, spokes)) * (1.0 - smoothstep(0.15, 0.82, r));
	crack_mask += (1.0 - smoothstep(0.0, 0.10, sub_spokes)) * (1.0 - smoothstep(0.2, 0.65, r)) * 0.65;
	crack_mask = clamp(crack_mask, 0.0, 1.0);

	// Center pit heat + glowing cracks that cool from cyan-white -> warm ember -> charred soot.
	float center_glow = (1.0 - smoothstep(0.0, 0.34, r)) * heat;
	float crack_heat = crack_mask * pow(heat, 0.75);
	float glow = clamp(max(center_glow * 0.85, crack_heat), 0.0, 1.0);

	vec3 soot_inner = vec3(0.04, 0.032, 0.062);
	vec3 soot_outer = vec3(0.09, 0.075, 0.125);
	vec3 base_soot = mix(soot_inner, soot_outer, smoothstep(0.15, 0.75, r));

	// Early flash is electric cyan-white; as heat cools below 0.65 it transitions to hot amber ember.
	vec3 ember_col = mix(vec3(0.95, 0.34, 0.10) * 1.35, vec3(1.0, 0.78, 0.32) * 1.75, clamp(glow * 1.3, 0.0, 1.0));
	vec3 electric_col = vec3(0.58, 0.86, 1.0) * 2.1;
	vec3 glow_col = mix(ember_col, electric_col, smoothstep(0.55, 0.92, heat));

	float soot_alpha = smoothstep(edge_r, edge_r - 0.22, r) * 0.76;
	vec3 final_col = mix(base_soot, glow_col, smoothstep(0.12, 0.65, glow));
	float final_alpha = clamp(max(soot_alpha, glow * 0.92) * opacity, 0.0, 1.0);

	ALBEDO = final_col;
	ALPHA = final_alpha;
}
