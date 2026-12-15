shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;

// League of Legends / Image 1 stylized Frozen Character Coating (`material_overlay`).
// Wraps directly over any animated Character/Enemy MeshInstance3D:
// - Bumpy crystalline ice surface via 3D triplanar cellular/ridged frost noise
// - Slight outward ice-crust shell displacement along NORMAL
// - Frost creeps upward from feet (`freeze_amount` 0..1) as Chill builds
// - Luminous frosty white-cyan Fresnel rim glow + icy specular glints

uniform float freeze_amount : hint_range(0.0, 1.0) = 1.0;
uniform float actor_base_y = 0.0;
uniform float actor_height = 1.85;
uniform float crust_thickness : hint_range(0.0, 0.035) = 0.014;

uniform vec3 ice_deep : source_color = vec3(0.24, 0.50, 0.78);
uniform vec3 ice_mid : source_color = vec3(0.56, 0.82, 0.98);
uniform vec3 ice_frost : source_color = vec3(0.90, 0.97, 1.0);
uniform vec3 rim_glow : source_color = vec3(0.76, 0.94, 1.0);
uniform float rim_hdr : hint_range(1.0, 4.0) = 2.15;

varying vec3 v_obj_pos;
varying float v_world_y;

float hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise3d(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	float n000 = hash31(i + vec3(0.0, 0.0, 0.0));
	float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash31(i + vec3(1.0, 1.0, 1.0));
	return mix(
		mix(mix(n000, n100, u.x), mix(n010, n110, u.x), u.y),
		mix(mix(n001, n101, u.x), mix(n011, n111, u.x), u.y),
		u.z
	);
}

// Ridged crystalline frost facets (crisp bright cracks & glassy pockets).
float ice_facets(vec3 p) {
	float n1 = 1.0 - abs(noise3d(p * 7.5) * 2.0 - 1.0);
	float n2 = 1.0 - abs(noise3d(p * 17.0 + vec3(4.3, 1.7, 9.1)) * 2.0 - 1.0);
	float n3 = noise3d(p * 32.0);
	return clamp(pow(n1, 1.8) * 0.55 + pow(n2, 2.2) * 0.35 + n3 * 0.15, 0.0, 1.0);
}

void vertex() {
	v_obj_pos = VERTEX;
	vec3 world_p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_y = world_p.y;
	// Subtle bumpy crystalline ice-crust thickness over the character mesh.
	float bump = noise3d(VERTEX * 12.0) * 0.65 + 0.35;
	float h_norm = clamp((v_world_y - actor_base_y) / max(actor_height, 0.1), 0.0, 1.0);
	float mask = smoothstep(freeze_amount + 0.08, freeze_amount - 0.12, h_norm);
	VERTEX += NORMAL * (crust_thickness * bump * mask * clamp(freeze_amount * 1.4, 0.0, 1.0));
}

void fragment() {
	float h_norm = clamp((v_world_y - actor_base_y) / max(actor_height, 0.1), 0.0, 1.0);
	float crystal = ice_facets(v_obj_pos);
	float fine_crack = pow(1.0 - abs(noise3d(v_obj_pos * 24.0 + vec3(2.1)) * 2.0 - 1.0), 3.2);

	// Jagged frost creep edge rising from feet -> head as Chill approaches 100.
	float edge_noise = (crystal - 0.5) * 0.24;
	float cover = 1.0 - smoothstep(freeze_amount * 1.15 - 0.14, freeze_amount * 1.15 + 0.04, h_norm + edge_noise);
	if (freeze_amount >= 0.99) {
		cover = 1.0;
	}
	if (cover < 0.04) {
		discard;
	}

	// Frosty Fresnel rim glow around the entire silhouette (signature Image 1 look).
	float fresnel = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.1);

	// Approximate crystalline specular glint using view-space normal + bumpy facet noise.
	vec3 fake_light = normalize(vec3(-0.35, 0.82, 0.45));
	float ndl = clamp(dot(normalize(NORMAL), fake_light) * 0.5 + 0.5, 0.0, 1.0);
	float sparkle = smoothstep(0.76, 0.96, crystal * ndl + fine_crack * 0.45);

	vec3 base_ice = mix(ice_deep, ice_mid, clamp(crystal * 0.85 + ndl * 0.35, 0.0, 1.0));
	base_ice = mix(base_ice, ice_frost, clamp(fine_crack * 0.72 + sparkle * 0.85, 0.0, 1.0));

	// Add bright frost-front line when partially chilled.
	float frost_line = (1.0 - abs(cover - 0.5) * 2.0) * step(freeze_amount, 0.98);

	ALBEDO = base_ice;
	ROUGHNESS = mix(0.32, 0.08, crystal);
	METALLIC = 0.05;
	SPECULAR = 0.85;
	EMISSION = base_ice * 0.42
		+ rim_glow * (fresnel * rim_hdr * (0.65 + 0.35 * crystal))
		+ ice_frost * (sparkle * 1.1 + frost_line * 0.9);
	ALPHA = clamp(cover * (0.76 + 0.22 * fresnel + 0.12 * crystal), 0.0, 0.96);
}
