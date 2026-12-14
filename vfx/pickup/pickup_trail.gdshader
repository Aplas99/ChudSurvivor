shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

// Glowing tapered 3D ribbon trail for magnetized pickup flight (`trail` in pickup.ts).
// UV.x = 0 at head (newest), 1 at tail (oldest); UV.y = across ribbon width (0..1).

uniform vec3 head_color : source_color = vec3(1.0, 0.925, 0.573); // HI
uniform vec3 mid_color : source_color = vec3(1.0, 0.824, 0.263);  // LI
uniform vec3 tail_color : source_color = vec3(0.957, 0.663, 0.137); // MI
uniform float hdr_boost : hint_range(1.0, 4.0) = 2.1;
uniform float opacity : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	float along = clamp(UV.x, 0.0, 1.0);
	float d = abs(UV.y - 0.5) * 2.0;
	float width_taper = mix(1.0, 0.15, along);
	if (d > width_taper) {
		discard;
	}

	vec3 col = along < 0.28 ? mix(head_color, mid_color, along / 0.28) : mix(mid_color, tail_color, (along - 0.28) / 0.72);
	float core_boost = mix(1.25, 0.85, d / max(width_taper, 0.01));
	float fade = (1.0 - along) * (1.0 - along * 0.35);

	ALBEDO = col * hdr_boost * core_boost;
	ALPHA = clamp(fade * opacity * 0.9, 0.0, 1.0);
}
