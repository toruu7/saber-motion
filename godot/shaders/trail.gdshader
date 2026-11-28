shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

uniform float intensity = 2.5;

void fragment() {
	ALBEDO = COLOR.rgb * intensity;
	ALPHA = COLOR.a;
}
