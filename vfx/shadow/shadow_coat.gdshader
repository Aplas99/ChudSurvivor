shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, unshaded;

// League of Legends / Image 2 stylized Shadow Character Coating (`material_overlay`).
// Darkens the character body into glossy void-obsidian with razor-sharp glowing
// neon-purple Fresnel rim highlights and subtle scrolling shadow energy veins.

uniform vec3 core_dark : source_color = vec3(0.05, 0.02, 0.10);
uniform vec3 mid_violet : source_color = vec3(0.32, 0.10, 0.68);
uniform vec3 rim_purple : source_color = vec3(0.76, 0.44, 1.0);
uniform vec3 rim_hot : source_color = vec3(0.97, 0.88, 1.0);
uniform float intensity : hint_range(0.0, 1.5) = 1.0;
uniform float rim_hdr : hint_range(1.0, 4.0) = 2.4;

varying vec3 v_obj_pos;

float hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise3d(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash31(i), hash31(i + vec3(1, 0, 0)), u.x),
			mix(hash31(i + vec3(0, 1, 0)), hash31(i + vec3(1, 1, 0)), u.x), u.y),
		mix(mix(hash31(i + vec3(0, 0, 1)), hash31(i + vec3(1, 0, 1)), u.x),
			mix(hash31(i + vec3(0, 1, 1)), hash31(i + vec3(1, 1, 1)), u.x), u.y),
		u.z
	);
}

void vertex() {
	v_obj_pos = VERTEX;
}

void fragment() {
	float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndv, 2.2);
	float sharp_rim = smoothstep(0.42, 0.84, fresnel);

	// Rising wispy shadow veins along the character silhouette.
	float wisp = noise3d(v_obj_pos * 5.5 - vec3(0.0, TIME * 2.2, 0.0));
	float vein = pow(1.0 - abs(wisp * 2.0 - 1.0), 3.0);

	vec3 col = mix(core_dark, mid_violet, clamp(fresnel * 0.85 + vein * 0.45, 0.0, 1.0));
	col += rim_purple * (sharp_rim * rim_hdr * (0.75 + 0.35 * wisp));
	col += rim_hot * (pow(sharp_rim, 2.4) * (rim_hdr * 0.85));

	ALBEDO = col * intensity;
	ALPHA = clamp((0.76 + 0.24 * sharp_rim) * clamp(intensity, 0.0, 1.0), 0.0, 0.96);
}
