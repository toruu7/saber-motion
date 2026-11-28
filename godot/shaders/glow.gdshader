shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled;

// Soft fresnel halo. HDR color (> 1) feeds the WorldEnvironment glow.
uniform vec4 glow_color : source_color = vec4(0.2, 0.7, 1.0, 1.0);
uniform float intensity = 2.0;
uniform float falloff = 1.0;
uniform float alpha = 0.8;

void fragment() {
	float f = pow(clamp(dot(NORMAL, VIEW), 0.0, 1.0), falloff);
	ALBEDO = glow_color.rgb * intensity;
	ALPHA = f * alpha;
}
