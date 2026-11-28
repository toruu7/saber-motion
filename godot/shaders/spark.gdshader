shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform float intensity = 4.0;

void fragment() {
	ALBEDO = COLOR.rgb * COLOR.a * intensity;
}
