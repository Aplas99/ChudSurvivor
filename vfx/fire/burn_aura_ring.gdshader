shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

// League of Legends / Image 3 style Aura Floor Shader:
// - Crystal-clear low-opacity interior so player, enemies, and attacks stay 100% readable
// - World-space-consistent double outer boundary ring + crisp tick marks + geometric markers
//   so scaling `aura_radius` keeps edges razor-sharp instead of stretching thick/blurry
// - Reusable across any element (Burn/Fire, Gold/Holy, Shadow, Poison) via color uniforms

uniform float aura_radius : hint_range(1.0, 20.0) = 3.35;
uniform float pulse_progress : hint_range(0.0, 1.0) = 0.0;
uniform vec3 core_color : source_color = vec3(1.0, 0.94, 0.72);
uniform vec3 primary_color : source_color = vec3(1.0, 0.52, 0.14);
uniform vec3 deep_color : source_color = vec3(0.72, 0.16, 0.05);
uniform float hdr_boost : hint_range(1.0, 3.0) = 1.65;

void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}
	float angle = atan(p.y, p.x);

	// Convert world-space rim thickness (meters) into normalized UV units so scaling stays razor-sharp!
	float px = clamp(0.032 / max(aura_radius, 1.0), 0.004, 0.022);
	float outer_r = 0.965;
	float inner_rim_r = outer_r - px * 4.2;

	// 1. Crisp double outer boundary lines (tells the player the EXACT hitbox edge).
	float ring_outer = 1.0 - smoothstep(px * 0.45, px * 1.15, abs(r - outer_r));
	float ring_inner = (1.0 - smoothstep(px * 0.35, px * 0.95, abs(r - inner_rim_r))) * 0.78;

	// 2. Fine rotating compass tick marks nestled neatly between the two boundary rings.
	float in_band = step(inner_rim_r, r) * step(r, outer_r);
	float tick_ang = angle + TIME * 0.12;
	float ticks = pow(max(0.0, cos(tick_ang * 48.0)), 10.0) * in_band * 0.55;

	// 3. 8 subtle geometric compass-diamond markers around the inside of the boundary.
	float marker_r = inner_rim_r - px * 4.6;
	float marker_ang = mod(angle - TIME * 0.08 + 3.14159265, 6.2831853 / 8.0) - (3.14159265 / 8.0);
	vec2 mp = vec2(marker_ang * marker_r, r - marker_r);
	float diamond = 1.0 - smoothstep(px * 1.1, px * 2.2, abs(mp.x) + abs(mp.y) * 1.15);
	float marker_glow = diamond * 0.75;

	// 4. Ultra-clean geometric interior: subtle mid-ring + faint 8 radial spokes + gentle floor tint.
	float mid_ring = (1.0 - smoothstep(px * 0.3, px * 0.85, abs(r - 0.54))) * 0.22;
	float spoke_ang = abs(sin((angle - TIME * 0.08) * 4.0));
	float spokes = (1.0 - smoothstep(0.0, px * 1.5 / max(r, 0.15), spoke_ang)) * smoothstep(0.18, 0.32, r) * step(r, inner_rim_r - px * 1.2) * 0.18;
	// Subtle soft floor wash — kept very low so the dungeon & characters remain completely clear.
	float floor_wash = smoothstep(0.98, 0.78, r) * (0.06 + 0.12 * smoothstep(0.55, 0.95, r));

	// 5. Crisp thin expanding pulse ring synced to Burn Aura's damage tick.
	float k = clamp(pulse_progress, 0.0, 1.0);
	float wave_r = mix(0.16, outer_r, 1.0 - pow(1.0 - k, 2.2));
	float pulse_ring = (1.0 - smoothstep(px * 0.5, px * 2.6, abs(r - wave_r))) * (1.0 - k) * 0.72;

	// Combine crisp geometry + subtle rim glow.
	float sharp_lines = clamp(ring_outer + ring_inner + ticks + marker_glow + pulse_ring + mid_ring + spokes, 0.0, 1.35);
	float alpha = clamp(floor_wash + sharp_lines * 0.88, 0.0, 0.92);
	if (alpha < 0.015) {
		discard;
	}

	vec3 base_col = mix(deep_color, primary_color, clamp(smoothstep(0.15, 0.85, r) + sharp_lines * 0.5, 0.0, 1.0));
	vec3 final_col = mix(base_col, core_color * hdr_boost, clamp(ring_outer * 0.78 + marker_glow * 0.65 + pulse_ring * 0.6, 0.0, 1.0));

	ALBEDO = final_col;
	ALPHA = alpha;
}
