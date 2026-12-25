// Shared macro-scale organic water caustics, broad sunlit swells, and sparse
// surface glints. Driven in board-normalized UV space (0..1) so water never
// shrinks or repeats tightly per grid cell on larger 9x9 / 11x11 boards.

vec2 _water_hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}

float _water_vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = fract(sin(dot(i, vec2(127.1, 311.7))) * 43758.5453);
	float b = fract(sin(dot(i + vec2(1.0, 0.0), vec2(127.1, 311.7))) * 43758.5453);
	float c = fract(sin(dot(i + vec2(0.0, 1.0), vec2(127.1, 311.7))) * 43758.5453);
	float d = fract(sin(dot(i + vec2(1.0, 1.0), vec2(127.1, 311.7))) * 43758.5453);
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// Smooth animated F1 Voronoi caustic ridges (guaranteed 100% seam-free in 3x3).
float _voronoi_caustic_layer(vec2 p, float t) {
	vec2 n = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 rnd = _water_hash2(n + g);
			vec2 pt = g + 0.5 + 0.34 * sin(t * 0.55 + 6.28318 * rnd);
			d1 = min(d1, length(pt - f));
		}
	}
	return pow(clamp(d1 * 1.18, 0.0, 1.0), 3.0);
}

// Large, non-repeating domain-warped caustic web spanning the whole board.
float organic_water_caustics(vec2 uv, float t, float scale) {
	vec2 drift = vec2(t * 0.045, -t * 0.032);
	vec2 warp = vec2(
		_water_vnoise(uv * 2.1 + drift + vec2(3.7, 1.2)) - 0.5,
		_water_vnoise(uv * 2.1 - drift * 0.8 + vec2(8.3, 5.9)) - 0.5
	) * 0.55;
	vec2 p1 = uv * scale + warp + drift * 1.4;
	float c1 = _voronoi_caustic_layer(p1, t * 0.85);
	// Golden-angle rotation breaks any visual periodicity between layers.
	mat2 rot = mat2(vec2(0.737, -0.675), vec2(0.675, 0.737));
	vec2 p2 = rot * (uv * (scale * 1.42) - warp * 0.7) + vec2(4.1, 7.3) - drift * 1.1;
	float c2 = _voronoi_caustic_layer(p2, t * 0.72 + 2.1);
	return clamp(c1 * 0.68 + c2 * 0.48, 0.0, 1.0);
}

// Broad, calm sunlit water rays across the full canvas (no rapid stripes).
float organic_water_rays(vec2 uv, float t) {
	float x = uv.x * 1.0 - uv.y * 0.34 + 0.08 * sin(uv.y * 3.8 + t * 0.42);
	float slow_a = sin(x * 8.5 + sin(x * 4.2 + t * 0.34) * 1.1);
	float slow_b = sin(x * 15.0 - t * 0.26 + _water_vnoise(uv * 3.0) * 1.4);
	return 0.5 + 0.32 * slow_a + 0.18 * slow_b;
}

// Sparse, varied-size drifting air bubbles / glints in UV space.
float organic_water_bubbles(vec2 uv, float t, float density, float rise_speed) {
	vec2 q = uv * vec2(density * 1.12, density * 0.86)
			+ vec2(0.06 * sin(t * 0.7 + uv.y * 5.0), t * rise_speed);
	vec2 id = floor(q);
	vec2 rnd = _water_hash2(id);
	vec2 center = vec2(0.22, 0.22) + 0.56 * rnd;
	vec2 delta = (fract(q) - center) / vec2(1.12, 0.86);
	float radius = 0.022 + 0.042 * fract(rnd.x * 7.13);
	float rim = 1.0 - smoothstep(0.0, 0.015, abs(length(delta) - radius));
	float glint = 1.0 - smoothstep(0.0, radius * 0.72, length(delta + radius * 0.42));
	float twinkle = 0.60 + 0.40 * sin(t * 1.9 + rnd.y * 19.0);
	return (rim * 0.34 + glint * 0.78) * smoothstep(0.32, 0.82, rnd.x) * twinkle;
}
