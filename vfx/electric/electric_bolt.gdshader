shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_opaque;

// Sprite Fusion "Lightning" 3-pass layered bolt silhouette in 3D:
//   Pass 0 (outer rim): deep cobalt-indigo glare outline (VOLT[5] #4733c4)
//   Pass 1 (mid glow):  bright electric cyan/sky blue (VOLT[2]/[3] #a3dcff/#5eb0ff)
//   Pass 2 (hot core):  blinding pure white HDR core (VOLT[0] #ffffff)
// Also supports Sprite Fusion's Phase 4 dotted Bayer-dithered afterglow decay.
//
// Vertex layout from ElectricBoltMesh:
//   UV.x = normalized distance along branch (0..1)
//   UV.y = across ribbon width (0..1, center at 0.5)
//   COLOR.r = path width weight (1.0 = main trunk, <1.0 = forked branch)
//   COLOR.g = branch height/order progress (0 = top/start, 1 = bottom/end)

uniform vec3 core_color : source_color = vec3(1.0, 1.0, 1.0);
uniform vec3 mid_color : source_color = vec3(0.64, 0.86, 1.0);
uniform vec3 branch_mid_color : source_color = vec3(0.37, 0.69, 1.0);
uniform vec3 outer_color : source_color = vec3(0.28, 0.20, 0.77);

uniform float core_hdr : hint_range(1.0, 8.0) = 3.1;
uniform float mid_hdr : hint_range(1.0, 6.0) = 2.0;
uniform float outer_hdr : hint_range(0.5, 3.0) = 1.25;

// Overall strobe/energy intensity (0..1), matching Sprite Fusion's `k`.
uniform float intensity : hint_range(0.0, 1.5) = 1.0;
// Reveal cutoff along COLOR.g (1.0 = full bolt, <1.0 = stepped leader descending).
uniform float reveal : hint_range(0.0, 1.0) = 1.0;
// 0.0 = live discharge stroke, >0.0 = Phase 4 dotted afterglow breakup (0..1).
uniform float afterglow : hint_range(0.0, 1.0) = 0.0;
// 1.0 = leader bolt mode (thin blue-cyan stepped leader before main flash).
uniform float leader_mode : hint_range(0.0, 1.0) = 0.0;
// Quantize UV for subtle pixel-VFX crispness in 3D.
uniform float pixel_steps : hint_range(8.0, 128.0) = 48.0;

float bayer4(vec2 p) {
	ivec2 ip = ivec2(mod(floor(p), 4.0));
	int idx = ip.y * 4 + ip.x;
	const float m[16] = float[16](
		0.0, 8.0, 2.0, 10.0,
		12.0, 4.0, 14.0, 6.0,
		3.0, 11.0, 1.0, 9.0,
		15.0, 7.0, 13.0, 5.0
	);
	return (m[idx] + 0.5) / 16.0;
}

void fragment() {
	float weight = COLOR.r;
	float along_global = COLOR.g;
	if (along_global > reveal) {
		discard;
	}

	bool is_trunk = weight >= 0.85;
	// Distance from ribbon centerline (0 at center, 1 at ribbon edge).
	float d = abs(UV.y - 0.5) * 2.0;

	// Leader bolt mode: thin stepped electric-blue line before discharge.
	if (leader_mode > 0.5) {
		float leader_w = is_trunk ? 0.42 : 0.28;
		if (d > leader_w) {
			discard;
		}
		float core = 1.0 - step(leader_w * 0.45, d);
		vec3 col = mix(outer_color * outer_hdr, branch_mid_color * (mid_hdr * 0.85), core);
		ALBEDO = col * max(intensity, 0.35);
		ALPHA = 0.92;
	} else if (afterglow > 0.001) {
		// Sprite Fusion Phase 4 afterglow: main trunk breaks into dotted V[5] fragments.
		if (!is_trunk) {
			discard;
		}
		float k = clamp(1.0 - afterglow, 0.0, 1.0) * 0.85;
		float cell_x = floor(UV.x * pixel_steps);
		float cell_y = floor(UV.y * 8.0);
		float thresh = bayer4(vec2(cell_x, cell_y));
		if (d > 0.42 || k <= thresh) {
			discard;
		}
		ALBEDO = mix(outer_color * 1.1, branch_mid_color * 1.5, k * 0.45);
		ALPHA = clamp(k * 1.15, 0.0, 1.0);
	} else {
		float k = clamp(intensity, 0.0, 1.5);
		// Secondary branches drop out early when strobe dips, just like stroke().
		if (!is_trunk && k < 0.45) {
			discard;
		}

		// Match Sprite Fusion's 3-pass layered radii:
		// outer (V[5]) -> mid (V[2]/V[3]) -> core (V[0]).
		float outer_w = is_trunk ? (k > 0.6 ? 0.98 : 0.78) : 0.72;
		float mid_w = is_trunk ? (k > 0.6 ? 0.56 : 0.38) : 0.36;
		float core_w = (is_trunk && k > 0.3) ? 0.24 : 0.0;

		if (d > outer_w) {
			discard;
		}

		// Slight end-tip taper at very end of branches.
		float tip_fade = 1.0 - smoothstep(0.92, 1.0, UV.x) * (is_trunk ? 0.15 : 0.7);
		if (d > outer_w * tip_fade) {
			discard;
		}

		vec3 chosen_mid = is_trunk ? mid_color : branch_mid_color;
		vec3 col = outer_color * outer_hdr;
		if (d <= mid_w * tip_fade) {
			col = chosen_mid * mid_hdr;
		}
		if (core_w > 0.0 && d <= core_w * tip_fade) {
			col = core_color * core_hdr;
		}

		ALBEDO = col * max(k, 0.25);
		ALPHA = clamp(0.85 + 0.15 * k, 0.0, 1.0);
	}
}
