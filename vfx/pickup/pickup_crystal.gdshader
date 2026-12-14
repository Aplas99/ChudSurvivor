shader_type spatial;
render_mode unshaded, cull_back, blend_mix, depth_draw_opaque;

// Stylized 3D faceted gem/orb shader inspired by Sprite Fusion's `pickup.ts`:
// Quantized cel-ramp through the 5-stop palette (WH -> HI -> LI -> MI -> DK)
// with a dark silhouette rim outline (O) so pickups pop cleanly against any floor,
// plus a full-white HDR flash override for the arrival squash-stretch pop.

uniform vec3 col_white : source_color = vec3(1.0, 0.984, 0.91);  // WH
uniform vec3 col_hi : source_color = vec3(1.0, 0.925, 0.573);    // HI
uniform vec3 col_li : source_color = vec3(1.0, 0.824, 0.263);    // LI
uniform vec3 col_mi : source_color = vec3(0.957, 0.663, 0.137);  // MI
uniform vec3 col_dk : source_color = vec3(0.659, 0.376, 0.102);  // DK
uniform vec3 col_outline : source_color = vec3(0.227, 0.114, 0.047); // O

uniform float hdr_boost : hint_range(1.0, 4.0) = 1.85;
uniform float flash_white : hint_range(0.0, 1.0) = 0.0;
uniform float alpha_scale : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec3 n = normalize(NORMAL);
	vec3 v = normalize(VIEW);
	// Fixed upper-left key light in view space to match Sprite Fusion's facet shading.
	vec3 l = normalize(vec3(-0.45, 0.72, 0.52));
	float ndl = dot(n, l) * 0.5 + 0.5;
	float fresnel = 1.0 - clamp(dot(n, v), 0.0, 1.0);

	vec3 col;
	if (fresnel > 0.72) {
		col = col_outline;
	} else if (ndl > 0.86) {
		col = col_white * (hdr_boost * 1.25);
	} else if (ndl > 0.68) {
		col = col_hi * (hdr_boost * 1.08);
	} else if (ndl > 0.46) {
		col = col_li * hdr_boost;
	} else if (ndl > 0.24) {
		col = col_mi * (hdr_boost * 0.82);
	} else {
		col = col_dk * 0.95;
	}

	col = mix(col, col_white * (hdr_boost * 1.9), clamp(flash_white, 0.0, 1.0));
	ALBEDO = col;
	ALPHA = alpha_scale;
}
