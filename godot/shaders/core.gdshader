shader_type spatial;
render_mode unshaded, shadows_disabled;

// Opaque over-bright core with optional quadratic whip/flex bend during fast swings.
uniform vec4 glow_color : source_color = vec4(1.0);
uniform float intensity = 3.0;
uniform vec2 bend_xy = vec2(0.0);

void vertex() {
	// Capsule is rotated -90 deg on X so local +Y runs from hilt (bottom) to tip (top).
	float u = clamp((VERTEX.y + 0.55) / 1.1, 0.0, 1.0);
	float flex = u * u;
	VERTEX.x += bend_xy.x * flex;
	VERTEX.z += bend_xy.y * flex;
}

void fragment() {
	ALBEDO = glow_color.rgb * intensity;
}
