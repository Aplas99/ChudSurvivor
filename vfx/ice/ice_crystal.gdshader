shader_type spatial;
render_mode unshaded, cull_back, blend_mix, depth_draw_opaque;

// Sprite Fusion "Ice" (`ICE0`) 3D faceted crystal shader:
// Pure white facet glints -> icy cyan -> glacier blue -> deep navy outline rim,
// with a crisp animated crystalline sheen pulse.

uniform vec3 col_white : source_color = vec3(1.0, 1.0, 1.0);      // #ffffff
uniform vec3 col_hi : source_color = vec3(0.863, 0.984, 1.0);     // #dcfbff
uniform vec3 col_li : source_color = vec3(0.651, 0.925, 1.0);     // #a6ecff
uniform vec3 col_mi : source_color = vec3(0.384, 0.784, 0.957);   // #62c8f4
uniform vec3 col_dk : source_color = vec3(0.227, 0.545, 0.847);   // #3a8bd8
uniform vec3 col_outline : source_color = vec3(0.129, 0.184, 0.420); // #212f6b

uniform float hdr_boost : hint_range(1.0, 4.0) = 1.85;
uniform float opacity : hint_range(0.1, 1.0) = 0.94;

void fragment() {
	vec3 n = normalize(NORMAL);
	vec3 v = normalize(VIEW);
	vec3 l = normalize(vec3(-0.42, 0.74, 0.52));
	float ndl = dot(n, l) * 0.5 + 0.5;
	float fresnel = 1.0 - clamp(dot(n, v), 0.0, 1.0);

	// Traveling frosty glint wave across facets.
	float sheen = smoothstep(0.82, 0.98, sin(TIME * 3.8 + n.y * 4.0 + n.x * 3.0) * 0.5 + 0.5);

	vec3 col;
	if (fresnel > 0.76) {
		col = col_outline * 1.15;
	} else if (ndl > 0.85 || sheen > 0.55) {
		col = col_white * (hdr_boost * 1.25);
	} else if (ndl > 0.65) {
		col = col_hi * (hdr_boost * 1.08);
	} else if (ndl > 0.44) {
		col = col_li * hdr_boost;
	} else if (ndl > 0.24) {
		col = col_mi * (hdr_boost * 0.88);
	} else {
		col = col_dk * 0.95;
	}

	ALBEDO = col;
	ALPHA = clamp(opacity + fresnel * 0.15, 0.0, 1.0);
}
