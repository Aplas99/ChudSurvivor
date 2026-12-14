shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

// Crisp 4-point cross-star sparkle matching Sprite Fusion's `star()` helper.
// Always billboards toward the camera in vertex shader for crisp readability
// from every isometric/orbited angle.

uniform vec3 star_color : source_color = vec3(1.0, 0.925, 0.573);
uniform vec3 core_color : source_color = vec3(1.0, 1.0, 1.0);
uniform float hdr_boost : hint_range(1.0, 4.0) = 2.4;
uniform float opacity : hint_range(0.0, 1.0) = 1.0;

void vertex() {
	// Camera-facing spherical billboard preserving node scale.
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	float sz = length(MODEL_MATRIX[2].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		vec4(INV_VIEW_MATRIX[0].xyz * sx, 0.0),
		vec4(INV_VIEW_MATRIX[1].xyz * sy, 0.0),
		vec4(INV_VIEW_MATRIX[2].xyz * sz, 0.0),
		MODEL_MATRIX[3]
	);
}

void fragment() {
	vec2 p = abs((UV - vec2(0.5)) * 2.0);
	// Bulletproof 4-point tapered sparkle star (edge0 strictly < edge1 everywhere).
	float hw = max(0.025, 0.24 * (1.0 - p.x));
	float h_arm = (1.0 - smoothstep(hw * 0.3, hw, p.y)) * (1.0 - smoothstep(0.70, 0.96, p.x));

	float vw = max(0.025, 0.24 * (1.0 - p.y));
	float v_arm = (1.0 - smoothstep(vw * 0.3, vw, p.x)) * (1.0 - smoothstep(0.70, 0.96, p.y));

	float core = 1.0 - smoothstep(0.08, 0.28, length(p));
	float shape = clamp(max(max(h_arm, v_arm), core), 0.0, 1.0);

	if (shape < 0.06) {
		discard;
	}

	vec3 col = mix(star_color, core_color, clamp(core * 1.25, 0.0, 1.0)) * hdr_boost;
	ALBEDO = col;
	ALPHA = clamp(shape * opacity, 0.0, 1.0);
}
