shader_type spatial;
render_mode unshaded;

varying vec2 court;

void vertex() {
	// Camera up points toward the remote goal for both host and joiner.
	court = VERTEX.xz * -sign(INV_VIEW_MATRIX[1].z);
}

float stroke(float distance_to_line, float width, float aa) {
	return 1.0 - smoothstep(width - aa, width + aa, abs(distance_to_line));
}

void fragment() {
	vec2 p = abs(court);
	float aa = fwidth(court.x) * 0.55;
	float edge = min(4.0 - p.x, (13.1 - p.x - p.y) * 0.7071);
	if (edge < 0.0) {
		discard;
	}
	vec3 red = vec3(0.95, 0.055, 0.145);
	vec3 blue = vec3(0.025, 0.46, 1.0);
	vec3 team = mix(red, blue, smoothstep(-4.0, 4.0, court.y));
	vec3 glass = vec3(0.007, 0.006, 0.034);
	glass += team * (0.016 * smoothstep(2.0, 10.0, p.y) + 0.09 * exp(-edge * 2.2));
	glass += vec3(0.004, 0.012, 0.028) * (1.0 - smoothstep(0.0, 5.0, p.x));

	// Paired highlights reflected across the polished playing surface.
	float stripe = fract((court.y + 0.55 * court.x) / 10.0);
	float shine = smoothstep(0.03, 0.28, stripe) * (1.0 - smoothstep(0.28, 0.29, stripe));
	shine += 0.7 * stroke(stripe - 0.34, 0.018, 0.006);
	glass += vec3(0.006, 0.007, 0.016) * shine;

	// Goal creases and radial light wells behind the launchers.
	float mount = length(vec2(p.x, p.y - 10.0));
	float crease = length(vec2(p.x, p.y - 12.0));
	glass += team * (0.07 * exp(-mount * mount) + 0.12 * exp((p.y - 12.0) * 1.65));
	glass *= 0.22 + 0.78 * smoothstep(0.7, 1.08, mount);
	glass += team * (0.21 * stroke(mount - 1.12, 0.026, aa)
			+ 0.065 * stroke(crease - 3.9, 0.018, aa));
	glass += team * 0.1 * stroke(edge - 0.48, 0.014, aa);
	glass += team * 0.55 * stroke(edge - 0.08, 0.026, aa) * smoothstep(10.7, 11.0, p.y);

	// Center inlay: a compass rose inside a double face-off circle.
	float radius = length(p);
	float rose = max(p.x, p.y) + 3.6 * min(p.x, p.y);
	float marking = stroke(radius - 1.65, 0.022, aa);
	marking += 0.55 * stroke(radius - 1.48, 0.014, aa);
	marking += stroke(p.y, 0.018, aa) * step(1.66, radius);
	marking += 0.85 * (1.0 - smoothstep(0.91, 1.04, rose));
	marking += stroke(p.x + p.y - 0.67, 0.018, aa);
	glass += vec3(0.026, 0.061, 0.096) * marking;
	ALBEDO = glass;
}
