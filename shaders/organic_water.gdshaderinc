// Use board UVs for the ripples, not cell coordinates: adding rows shouldn't
// shrink the reflections or repeat the same pattern in each square.

vec2 _water_hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}

float organic_water_fold_distance(vec2 uv, float t, vec2 frequency) {
	vec2 q = uv * frequency + sin(uv.yx * (frequency.x * 0.8) + t * 0.73);
	float folds = sin(q.x + t * 0.52) + sin(q.y - t * 0.61) + 0.55 * sin(q.x + q.y);
	return abs(folds);
}

float organic_water_caustics(vec2 uv, float t, vec2 frequency) {
	return 1.0 - smoothstep(0.0, 0.44, organic_water_fold_distance(uv, t, frequency));
}

float organic_water_rays(vec2 uv, float t) {
	float x = uv.x - uv.y * 0.28 + 0.014 * sin(uv.y * 10.5 + t * 0.85);
	float rays = sin(x * 24.0 + sin(x * 17.5 + t * 0.9)) + 0.6 * sin(x * 62.5 + t * 0.65);
	return 0.5 + 0.31 * rays;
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
