// League of Legends / Image 5 stylized Weapon Slash:
// - Stretched anisotropic wispy noise carves sharp flame-like teeth along the
//   trailing edge instead of soft blobby fadeout
// - Razor-sharp glowing outer cutting rim + subtle secondary echo streak
// - Tiny crisp sparkle flecks trailing off the slash edge
// - 100% color-reusable through `gradient` (Poison, Electric, Shadow, Fire, Frost, Steel)

instance uniform float progress = 1.0;
instance uniform float erode = 0.0;
instance uniform float seed = 0.0;

uniform sampler2D gradient : source_color, filter_linear, repeat_disable;
uniform sampler2D shape_mask : filter_linear_mipmap, hint_default_white;
uniform bool use_shape_mask = false;
uniform float tail_length : hint_range(0.05, 1.0) = 0.7;
uniform float taper : hint_range(0.0, 1.0) = 0.6;
uniform float edge_falloff : hint_range(0.2, 6.0) = 1.5;
uniform float erode_softness : hint_range(0.01, 0.5) = 0.14;
uniform vec2 noise_scale = vec2(10.0, 3.0);
uniform float opacity : hint_range(0.0, 1.0) = 1.0;
uniform float hdr_boost : hint_range(1.0, 4.0) = 2.1;

float slash_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float slash_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(slash_hash(i), slash_hash(i + vec2(1.0, 0.0)), u.x),
		mix(slash_hash(i + vec2(0.0, 1.0)), slash_hash(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

// Multi-octave stretched wispy streak noise (creates LoL sharp sweeping slash teeth).
float slash_streaks(vec2 uv, float s) {
	vec2 p1 = vec2(uv.x * 11.0 + s * 17.0, uv.y * 3.8 + s * 5.0);
	vec2 p2 = vec2(uv.x * 24.0 - s * 11.0, uv.y * 7.5 + s * 13.0);
	float n1 = slash_noise(p1);
	float n2 = slash_noise(p2);
	return clamp(n1 * 0.65 + n2 * 0.35, 0.0, 1.0);
}

void fragment() {
	float behind = clamp((progress - UV.x) / tail_length, 0.0, 1.0);
	float head = smoothstep(0.0, 0.025, progress - UV.x);
	float along = head * (1.0 - behind) * (1.0 - behind * 0.45);

	float streaks = slash_streaks(UV, seed);
	float fine_noise = slash_noise(UV * vec2(22.0, 6.0) + vec2(seed * 31.0, seed * 7.0));

	float body_mask;
	float rim_line = 0.0;
	float echo_line = 0.0;
	float flecks = 0.0;

	if (use_shape_mask) {
		body_mask = texture(shape_mask, UV).r * along;
	} else {
		// Map main body into UV.y 0.0..0.90 and reserve 0.90..1.0 for crisp outer echo & flecks.
		float body_y = clamp(UV.y / 0.88, 0.0, 1.0);
		// Wispy flame-like teeth bite inward along the trailing edge (Image 5 silhouette).
		float tooth_bite = (1.0 - streaks) * (0.15 + 0.28 * behind);
		float inner = behind * taper * 0.65 + tooth_bite;
		float across = clamp((body_y - inner) / max(1.0 - inner, 0.05), 0.0, 1.0);

		// Sharp stylized body contour with bold streaky wisps (Image 5).
		float ribbon_tex = smoothstep(0.10, 0.80, streaks * 0.72 + fine_noise * 0.28);
		float body_shape = pow(across, max(edge_falloff * 0.55, 0.32)) * (1.0 - smoothstep(0.86, 0.92, UV.y));
		body_mask = clamp(body_shape * (0.72 + 0.45 * ribbon_tex) * along * 1.15, 0.0, 1.0);

		// Razor-sharp glowing cutting edge right along the blade tip (UV.y ~ 0.82..0.88).
		float rim_band = (1.0 - smoothstep(0.012, 0.048, abs(UV.y - 0.85))) * smoothstep(0.0, 0.12, along);
		rim_line = rim_band * (0.65 + 0.45 * fine_noise) * (1.0 - behind * 0.65);

		// Delicate thin secondary outer echo arc (like the thin outer green line in Image 5).
		float echo_band = (1.0 - smoothstep(0.008, 0.026, abs(UV.y - 0.96))) * head * (1.0 - behind * 0.85);
		echo_line = echo_band * smoothstep(0.32, 0.72, streaks) * 0.75;

		// Tiny bright floating droplets/sparks scattered near the trailing edge.
		vec2 cell = floor(UV * vec2(34.0, 14.0));
		vec2 cf = fract(UV * vec2(34.0, 14.0)) - vec2(0.5);
		float h = slash_hash(cell + vec2(seed * 53.0, seed * 19.0));
		float dot_d = length(cf * vec2(1.0, 1.6));
		float has_dot = step(0.88, h) * step(0.28, UV.y) * head * (1.0 - behind * 0.7);
		flecks = has_dot * (1.0 - smoothstep(0.10, 0.24, dot_d)) * 0.95;
	}

	// Crisp streaky erosion so the slash breaks into wispy trails as it fades.
	float erode_field = mix(streaks, max(body_mask, rim_line), 0.48);
	float erosion = smoothstep(erode - erode_softness, erode + 0.02, erode_field);

	float total_mask = clamp(max(max(body_mask, rim_line), max(echo_line * 0.85, flecks)), 0.0, 1.0);
	float color_t = clamp(max(body_mask * 0.85, max(rim_line * 1.1, flecks)), 0.0, 1.0);
	vec4 color = texture(gradient, vec2(color_t, 0.5));

	// Boost HDR brightness along the cutting rim and bright flecks so they pop with bloom.
	float glow_mult = mix(1.15, hdr_boost, clamp(rim_line + flecks * 0.85 + pow(body_mask, 2.0) * 0.5, 0.0, 1.0));
	float final_alpha = color.a * total_mask * erosion * opacity;
	if (final_alpha < 0.01) {
		discard;
	}

	ALBEDO = color.rgb * glow_mult;
	ALPHA = clamp(final_alpha, 0.0, 1.0);
}
