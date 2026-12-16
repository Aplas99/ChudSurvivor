shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;

// League of Legends / Image 1 stylized Frozen Character Coating (`material_overlay`).
// Texture + Normal Map driven (editable directly in Godot Inspector via mat_frozen_coat.tres):
// - Triplanar `frost_texture` (cellular/crystalline NoiseTexture2D or custom ice PNG)
// - Real `frost_normal_map` (`as_normal_map = true` NoiseTexture2D or ice normal PNG)
//   feeding Godot's NORMAL_MAP for crisp bumpy crystalline ice reflections!
// - Frost creeps upward from feet (`freeze_amount` 0..1) + luminous Fresnel rim glow.

uniform float freeze_amount : hint_range(0.0, 1.0) = 1.0;
uniform float actor_base_y = 0.0;
uniform float actor_height = 1.85;
uniform float crust_thickness : hint_range(0.0, 0.035) = 0.012;

uniform sampler2D frost_texture : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D frost_normal_map : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float texture_scale : hint_range(0.5, 10.0) = 2.4;
uniform float normal_strength : hint_range(0.0, 2.5) = 1.35;

uniform vec3 ice_deep : source_color = vec3(0.22, 0.48, 0.78);
uniform vec3 ice_mid : source_color = vec3(0.54, 0.82, 0.98);
uniform vec3 ice_frost : source_color = vec3(0.92, 0.98, 1.0);
uniform vec3 rim_glow : source_color = vec3(0.76, 0.94, 1.0);
uniform float rim_hdr : hint_range(1.0, 4.0) = 2.15;

varying vec3 v_obj_pos;
varying vec3 v_obj_normal;
varying float v_world_y;

float sample_triplanar_r(sampler2D tex, vec3 p, vec3 n) {
	vec3 w = pow(abs(n), vec3(4.0));
	w /= max(w.x + w.y + w.z, 0.0001);
	float sx = texture(tex, p.yz).r;
	float sy = texture(tex, p.xz).r;
	float sz = texture(tex, p.xy).r;
	return sx * w.x + sy * w.y + sz * w.z;
}

vec3 sample_triplanar_rgb(sampler2D tex, vec3 p, vec3 n) {
	vec3 w = pow(abs(n), vec3(4.0));
	w /= max(w.x + w.y + w.z, 0.0001);
	vec3 sx = texture(tex, p.yz).rgb;
	vec3 sy = texture(tex, p.xz).rgb;
	vec3 sz = texture(tex, p.xy).rgb;
	return sx * w.x + sy * w.y + sz * w.z;
}

void vertex() {
	v_obj_pos = VERTEX;
	v_obj_normal = normalize(NORMAL);
	vec3 world_p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_y = world_p.y;
	float h_norm = clamp((v_world_y - actor_base_y) / max(actor_height, 0.1), 0.0, 1.0);
	float mask = smoothstep(freeze_amount + 0.08, freeze_amount - 0.12, h_norm);
	float disp = texture(frost_texture, VERTEX.xz * texture_scale + VERTEX.y * 0.5).r;
	VERTEX += NORMAL * (crust_thickness * (0.45 + 0.55 * disp) * mask * clamp(freeze_amount * 1.4, 0.0, 1.0));
}

void fragment() {
	vec3 tp = v_obj_pos * texture_scale;
	vec3 tn = normalize(v_obj_normal);
	float frost_tex = sample_triplanar_r(frost_texture, tp, tn);
	float frost_detail = sample_triplanar_r(frost_texture, tp * 2.3 + vec3(1.7), tn);
	float crystal = clamp(frost_tex * 0.65 + frost_detail * 0.35, 0.0, 1.0);
	float fine_crack = pow(1.0 - abs(frost_detail * 2.0 - 1.0), 3.0);

	float h_norm = clamp((v_world_y - actor_base_y) / max(actor_height, 0.1), 0.0, 1.0);
	float edge_noise = (crystal - 0.5) * 0.24;
	float cover = 1.0 - smoothstep(freeze_amount * 1.15 - 0.14, freeze_amount * 1.15 + 0.04, h_norm + edge_noise);
	if (freeze_amount >= 0.99) {
		cover = 1.0;
	}
	if (cover < 0.04) {
		discard;
	}

	// Apply real normal map from frost_normal_map for crisp bumpy crystalline shading.
	NORMAL_MAP = sample_triplanar_rgb(frost_normal_map, tp * 1.15, tn);
	NORMAL_MAP_DEPTH = normal_strength;

	float fresnel = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.0);
	vec3 fake_light = normalize(vec3(-0.35, 0.82, 0.45));
	float ndl = clamp(dot(normalize(NORMAL), fake_light) * 0.5 + 0.5, 0.0, 1.0);
	float sparkle = smoothstep(0.72, 0.95, crystal * ndl + fine_crack * 0.45);

	vec3 base_ice = mix(ice_deep, ice_mid, clamp(crystal * 0.85 + ndl * 0.35, 0.0, 1.0));
	base_ice = mix(base_ice, ice_frost, clamp(fine_crack * 0.72 + sparkle * 0.85, 0.0, 1.0));
	float frost_line = (1.0 - abs(cover - 0.5) * 2.0) * step(freeze_amount, 0.98);

	ALBEDO = base_ice;
	ROUGHNESS = mix(0.28, 0.06, crystal);
	METALLIC = 0.06;
	SPECULAR = 0.88;
	EMISSION = base_ice * 0.40
		+ rim_glow * (fresnel * rim_hdr * (0.65 + 0.35 * crystal))
		+ ice_frost * (sparkle * 1.05 + frost_line * 0.9);
	ALPHA = clamp(cover * (0.76 + 0.22 * fresnel + 0.12 * crystal), 0.0, 0.96);
}
