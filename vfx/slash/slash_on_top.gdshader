shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled, fog_disabled;

// Weapon slash, always drawn over the character. See slash.gdshaderinc.

#include "res://vfx/slash/slash.gdshaderinc"
