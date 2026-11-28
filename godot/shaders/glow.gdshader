shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled;

// Soft fresnel halo with matching quadratic whip/flex bend during fast swings.
uniform vec4 glow_color : source_color = vec4(0.2, 0.7, 1.0, 1.0);
uniform float intensity = 2.0;
uniform float falloff = 1.0;
uniform float alpha = 0.8;
uniform vec2 bend_xy = vec2(0.0);

void vertex() {
	float u = clamp((VERTEX.y + 0.55) / 1.1, 0.0, 1.0);
	float flex = u * u;
	VERTEX.x += bend_xy.x * flex;
	VERTEX.z += bend_xy.y * flex;
}

void fragment() {
	float f = pow(clamp(dot(NORMAL, VIEW), 0.0, 1.0), falloff);
	ALBEDO = glow_color.rgb * intensity;
	ALPHA = f * alpha;
}
