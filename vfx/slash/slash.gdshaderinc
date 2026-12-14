// Weapon slash: a ribbon mesh revealed along the swing, then eroded away.
// Shared by slash.gdshader (hidden behind whatever is in front of it) and
// slash_on_top.gdshader (always drawn over the character).
//
// UV.x runs along the swing (0 = where it starts, 1 = where it ends) and UV.y
// across it (0 = inner edge, 1 = outer edge, where the blade tip passed).
// The mask value is mapped through `gradient` for colour, so one shape serves
// any element or weapon tier. SlashEffect drives the instance uniforms.

// How far the leading edge has swept along UV.x, 0..1.
instance uniform float progress = 1.0;
// 0 = solid, 1 = fully eroded.
instance uniform float erode = 0.0;
// Shifts the erode noise so no two slashes break up the same way.
instance uniform float seed = 0.0;

// Maps mask strength (left = faint edge, right = hot core) to colour and alpha.
uniform sampler2D gradient : source_color, filter_linear, repeat_disable;
// Optional authored shape in the red channel, laid over the mesh's UVs.
// Without it the shape is procedural: bright along the outer edge.
uniform sampler2D shape_mask : filter_linear_mipmap, hint_default_white;
uniform bool use_shape_mask = false;
// Fraction of the arc behind the leading edge that stays visible.
uniform float tail_length : hint_range(0.05, 1.0) = 0.7;
// How much the ribbon thins toward its tail (procedural shape only).
uniform float taper : hint_range(0.0, 1.0) = 0.6;
// Higher = brightness hugs the outer edge more tightly (procedural shape only).
uniform float edge_falloff : hint_range(0.2, 6.0) = 1.5;
uniform float erode_softness : hint_range(0.01, 0.5) = 0.15;
// Erode noise cells along and across the ribbon.
uniform vec2 noise_scale = vec2(10.0, 3.0);
uniform float opacity : hint_range(0.0, 1.0) = 1.0;

float slash_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float slash_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(slash_hash(i), slash_hash(i + vec2(1.0, 0.0)), u.x),
		mix(slash_hash(i + vec2(0.0, 1.0)), slash_hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

void fragment() {
	// 0 at the leading edge, 1 at the end of the tail.
	float behind = clamp((progress - UV.x) / tail_length, 0.0, 1.0);
	// Nothing ahead of the leading edge; brightest just behind it.
	float head = smoothstep(0.0, 0.02, progress - UV.x);
	float along = head * (1.0 - behind) * (1.0 - behind * 0.5);

	float shape;
	if (use_shape_mask) {
		shape = texture(shape_mask, UV).r;
	} else {
		// The inner edge creeps outward toward the tail, thinning it.
		float inner = behind * taper;
		float across = clamp((UV.y - inner) / max(1.0 - inner, 0.001), 0.0, 1.0);
		shape = pow(across, edge_falloff) * (1.0 - smoothstep(0.92, 1.0, UV.y));
	}
	float mask = clamp(shape * along, 0.0, 1.0);

	// Faint parts go first: the threshold eats noise blended with the mask.
	float noise = slash_noise(UV * noise_scale + vec2(seed * 37.0, seed * 11.0));
	float erosion = smoothstep(erode - erode_softness, erode, mix(noise, mask, 0.5));

	vec4 color = texture(gradient, vec2(mask, 0.5));
	ALBEDO = color.rgb;
	ALPHA = color.a * mask * erosion * opacity;
}
