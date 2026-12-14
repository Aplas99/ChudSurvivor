shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	if (flash_amount <= 0.001) {
		discard;
	}
	ALBEDO = flash_color.rgb * 2.2;
	ALPHA = flash_amount * flash_color.a;
}
