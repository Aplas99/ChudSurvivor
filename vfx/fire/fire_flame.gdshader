shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

// Stylized animated 3D flame tongue shader (Y-axis billboarded) using Sprite
// Fusion's `FIRE` ramp. Reused for Burn Aura perimeter flames and Burning enemies.

uniform float seed = 0.0;
uniform float speed : hint_range(1.0, 12.0) = 6.2;
uniform float intensity : hint_range(0.2, 2.0) = 1.0;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7) + seed * 17.13);
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

void vertex() {
	// Y-axis cylindrical billboard preserving scale so flames always stand upright.
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	float sz = length(MODEL_MATRIX[2].xyz);
	vec3 cam_right = normalize(vec3(INV_VIEW_MATRIX[0].x, 0.0, INV_VIEW_MATRIX[0].z));
	vec3 up = vec3(0.0, 1.0, 0.0);
	vec3 fwd = normalize(cross(cam_right, up));
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		vec4(cam_right * sx, 0.0),
		vec4(up * sy, 0.0),
		vec4(fwd * sz, 0.0),
		MODEL_MATRIX[3]
	);
}

void fragment() {
	// UV.y = 0 at top, 1 at base in Godot QuadMesh -> invert so y=0 is base, y=1 is tip.
	float y = clamp(1.0 - UV.y, 0.0, 1.0);
	float sway = sin(TIME * speed + y * 5.0 + seed * 6.28) * 0.14 * y;
	float x = abs((UV.x - 0.5) * 2.0 + sway);

	float n = vnoise(vec2(UV.x * 4.5 + seed * 3.1, y * 5.0 - TIME * speed * 0.75));
	// Taper width smoothly toward flame tip (guaranteed > 0.05 so smoothstep edges stay ordered).
	float half_w = max(0.06, (1.0 - y * 0.88) * (0.72 + 0.34 * n));
	float mask = (1.0 - smoothstep(half_w * 0.45, half_w, x)) * smoothstep(0.0, 0.14, y) * (1.0 - smoothstep(0.75, 0.99, y + (n - 0.5) * 0.22));
	if (mask < 0.12) {
		discard;
	}

	// Cel-stepped Sprite Fusion flame layers: white-yellow core -> orange mid -> deep red rim.
	float core_val = clamp(mask * (1.15 - y * 0.55), 0.0, 1.0);
	vec3 col;
	if (core_val > 0.72) {
		col = vec3(1.0, 0.95, 0.65) * 2.5;
	} else if (core_val > 0.44) {
		col = vec3(1.0, 0.62, 0.18) * 2.0;
	} else {
		col = vec3(0.86, 0.22, 0.10) * 1.4;
	}

	ALBEDO = col * intensity;
	ALPHA = clamp(mask * 0.92, 0.0, 1.0);
}
