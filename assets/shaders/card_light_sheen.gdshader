shader_type canvas_item;

// Animated light sheen & ready-to-choose luminous rim for draft cards.
// Runs on a full-rect overlay inside each clipped card button.

uniform vec4 glow_color : source_color = vec4(0.85, 0.92, 1.0, 1.0);
uniform float sweep_pos : hint_range(-1.0, 2.2) = -0.7;
uniform float sweep_strength : hint_range(0.0, 1.5) = 0.0;
uniform float reveal_flash : hint_range(0.0, 1.0) = 0.0;
uniform float rim_pulse : hint_range(0.0, 1.0) = 0.0;
uniform float anim_time = 0.0;

void fragment() {
	// Diagonal coordinate across the card (0..1 from top-left to bottom-right)
	float diag = UV.x * 0.68 + UV.y * 0.32;
	float band = 1.0 - smoothstep(0.02, 0.19, abs(diag - sweep_pos));
	float core_band = 1.0 - smoothstep(0.0, 0.06, abs(diag - sweep_pos));

	// Subtle breathing light rim around the card border indicating it is ready to pick
	float edge_x = min(UV.x, 1.0 - UV.x);
	float edge_y = min(UV.y, 1.0 - UV.y);
	float edge_dist = min(edge_x, edge_y);
	float rim = 1.0 - smoothstep(0.0, 0.055, edge_dist);
	float breathe = 0.62 + 0.38 * sin(anim_time * 3.1 + UV.y * 4.5);
	float rim_light = rim * rim_pulse * breathe * 0.42;

	// Soft top-center glow during reveal flash
	float flash_grad = mix(0.65, 1.0, 1.0 - UV.y) * reveal_flash * 0.55;

	vec3 sweep_col = mix(glow_color.rgb, vec3(1.0), core_band * 0.72);
	float sweep_alpha = (band * 0.48 + core_band * 0.36) * sweep_strength;

	vec3 final_col = mix(glow_color.rgb, sweep_col, clamp(sweep_alpha * 1.4, 0.0, 1.0));
	float final_alpha = clamp(sweep_alpha + rim_light + flash_grad, 0.0, 0.85);

	COLOR = vec4(final_col, final_alpha);
}
