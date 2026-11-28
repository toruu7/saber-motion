shader_type spatial;
render_mode unshaded, shadows_disabled;

// Opaque over-bright core for blades, bolts and eyes.
uniform vec4 glow_color : source_color = vec4(1.0);
uniform float intensity = 3.0;

void fragment() {
	ALBEDO = glow_color.rgb * intensity;
}
