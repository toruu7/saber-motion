shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;

// Procedural deep space: nebula fbm, three star layers and a lit planet.

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += a * noise(p);
		p *= 2.03;
		a *= 0.5;
	}
	return v;
}

float stars(vec2 uv, float density, float size) {
	vec2 g = floor(uv);
	vec2 f = fract(uv);
	float h = hash21(g);
	if (h > density) {
		return 0.0;
	}
	vec2 pos = vec2(hash21(g + 3.1), hash21(g + 7.7)) * 0.8 + 0.1;
	float d = length(f - pos);
	float tw = 0.75 + 0.25 * sin(TIME * (1.0 + h * 30.0) + h * 400.0);
	return smoothstep(size, 0.0, d) * tw;
}

void fragment() {
	vec2 uv = UV * vec2(2.0, 1.0);
	vec3 col = vec3(0.004, 0.006, 0.015);
	float n = fbm(uv * 6.0 + vec2(TIME * 0.003, 0.0));
	float n2 = fbm(uv * 11.0 + 10.0);
	col += vec3(0.16, 0.04, 0.26) * pow(n, 3.0) * 1.8;
	col += vec3(0.02, 0.10, 0.22) * pow(n2, 4.0) * 2.5;
	col += vec3(1.0) * stars(uv * 260.0, 0.10, 0.14) * 1.4;
	col += vec3(0.8, 0.9, 1.0) * stars(uv * 130.0 + 5.0, 0.05, 0.10) * 2.5;
	col += vec3(1.0, 0.95, 0.85) * stars(uv * 55.0 + 11.0, 0.03, 0.07) * 4.0;

	vec2 pc = vec2(1.13, 0.46);
	float r = 0.055;
	vec2 dp = uv - pc;
	float dist = length(dp);
	if (dist < r) {
		vec2 q = dp / r;
		vec3 n3 = vec3(q.x, -q.y, sqrt(max(0.0, 1.0 - dot(q, q))));
		float light = clamp(dot(n3, normalize(vec3(-0.7, 0.35, 0.6))), 0.0, 1.0);
		float bands = fbm(vec2(q.y * 7.0, q.x * 1.2) + 3.0);
		vec3 pcol = mix(vec3(0.72, 0.42, 0.28), vec3(0.98, 0.84, 0.64), bands);
		col = pcol * (light * 1.4 + 0.02);
	}
	col += vec3(0.4, 0.6, 1.0) * smoothstep(r + 0.006, r, dist) * smoothstep(r - 0.01, r + 0.002, dist) * 0.8;
	ALBEDO = col;
}
