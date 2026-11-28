shader_type spatial;

// World-space sci-fi panel grid: seams + subtle per-panel tint variation.
uniform vec3 base_color : source_color = vec3(0.86, 0.87, 0.9);
uniform vec3 seam_color : source_color = vec3(0.45, 0.47, 0.52);
uniform float panel_size = 1.5;
uniform float roughness_v = 0.35;

varying vec3 wpos;
varying vec3 wnorm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 an = abs(wnorm);
	vec2 p = an.y > 0.5 ? wpos.xz : (an.x > 0.5 ? wpos.zy : wpos.xy);
	vec2 g = fract(p / panel_size);
	vec2 d = min(g, 1.0 - g) * panel_size;
	float seam = 1.0 - smoothstep(0.008, 0.022, min(d.x, d.y));
	vec2 cell = floor(p / panel_size);
	float v = fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
	vec3 c = base_color * (0.95 + 0.05 * v);
	ALBEDO = mix(c, seam_color, seam);
	ROUGHNESS = mix(roughness_v, 0.85, seam);
	METALLIC = 0.08;
}
