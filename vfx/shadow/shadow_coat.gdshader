shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, unshaded;

// League of Legends / Image 2 stylized Shadow Character Coating (`material_overlay`).
// Texture-driven (`noise_tex` NoiseTexture2D or custom smoke PNG editable in Inspector):
// Glossy dark void-obsidian core with razor-sharp glowing neon-purple Fresnel rim.

uniform sampler2D noise_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float noise_scale : hint_range(0.5, 8.0) = 1.6;
uniform float scroll_speed : hint_range(0.0, 4.0) = 0.65;

uniform vec3 core_dark : source_color = vec3(0.05, 0.02, 0.10);
uniform vec3 mid_violet : source_color = vec3(0.32, 0.10, 0.68);
uniform vec3 rim_purple : source_color = vec3(0.76, 0.44, 1.0);
uniform vec3 rim_hot : source_color = vec3(0.97, 0.88, 1.0);
uniform float intensity : hint_range(0.0, 1.5) = 1.0;
uniform float rim_hdr : hint_range(1.0, 4.0) = 2.4;

varying vec3 v_obj_pos;
varying vec3 v_obj_normal;

void vertex() {
	v_obj_pos = VERTEX;
	v_obj_normal = normalize(NORMAL);
}

void fragment() {
	float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndv, 2.2);
	float sharp_rim = smoothstep(0.42, 0.84, fresnel);

	vec2 uv_scroll = vec2(v_obj_pos.x + v_obj_pos.z, v_obj_pos.y) * noise_scale - vec2(0.0, TIME * scroll_speed);
	float wisp = texture(noise_tex, uv_scroll).r;
	float vein = pow(1.0 - abs(wisp * 2.0 - 1.0), 2.8);

	vec3 col = mix(core_dark, mid_violet, clamp(fresnel * 0.85 + vein * 0.45, 0.0, 1.0));
	col += rim_purple * (sharp_rim * rim_hdr * (0.75 + 0.35 * wisp));
	col += rim_hot * (pow(sharp_rim, 2.4) * (rim_hdr * 0.85));

	ALBEDO = col * intensity;
	ALPHA = clamp((0.76 + 0.24 * sharp_rim) * clamp(intensity, 0.0, 1.0), 0.0, 0.96);
}
