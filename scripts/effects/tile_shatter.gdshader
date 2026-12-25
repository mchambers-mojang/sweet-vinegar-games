shader_type canvas_item;
render_mode unshaded;

uniform float elapsed;
uniform float lifetime;
uniform float variation;
uniform bool glow;

varying vec3 barycentric;
varying float glint;
varying float reflection;

mat2 spin(float a) {
	return mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a)));
}

void vertex() {
	int corner = VERTEX_ID % 3;
	barycentric = vec3(float(corner == 0), float(corner == 1), float(corner == 2));
	float face = float(VERTEX_ID / 3);
	float seed = float(INSTANCE_ID) * 17.0 + face + variation + 1.0;
	vec3 random = fract(sin(seed * vec3(14.47, 32.39, 51.13)) * 1375.8);
	bool chip = UV == vec2(0.0);
	float age = elapsed - INSTANCE_CUSTOM.a;
	float duration = lifetime * mix(0.72, 1.0, random.x) * (chip ? 0.72 : 1.0);
	// Give the cracks a frame to catch the light before the faces separate.
	float t = clamp((age - 0.024) / (duration - 0.024), 0.0, 1.0);

	// Rotate the whole cut by quarter turns so adjacent tiles break differently.
	mat2 cut = spin(mod(float(INSTANCE_ID) + variation, 4.0) * PI * 0.5);
	vec2 pivot = cut * UV;
	vec2 dir = chip ? spin(random.x * TAU)[0] : normalize(pivot);
	dir = spin((random.y - 0.5) * 0.8) * dir;
	float travel = (chip ? 3.25 : 1.85) * (0.52 + 0.6 * random.z);
	vec2 flight = dir * travel * t * (2.0 - t);
	flight.y += t * (1.85 * t - 1.25);

	// Foreshorten each rotating face as it turns edge-on to the light.
	float roll = (3.0 + 5.0 * random.z) * t;
	float turn = (random.x < 0.5 ? -1.0 : 1.0) * (2.0 + 5.0 * random.y) * t;
	vec2 local;
	float shrink = 1.0 - 0.84 * smoothstep(0.04, 1.0, t);
	if (chip) {
		// Short, tapered streaks follow the smaller chips' direction of travel.
		local = mat2(dir, vec2(-dir.y, dir.x)) * (VERTEX * vec2(2.0 - t, 1.0));
	} else {
		local = cut * (VERTEX - UV);
		local.x *= cos(roll);
		local = spin(turn) * local;
	}
	VERTEX = pivot + flight + local * shrink;

	float light = cos(roll + random.y * TAU);
	glint = chip ? 1.0 : pow(max(0.0, light), 10.0);
	reflection = dot(barycentric, vec3(-0.5, 0.5, 0.18)) + light * 0.56;
	float fade = 1.0 - smoothstep(0.18, 1.0, t);
	COLOR = vec4(INSTANCE_CUSTOM.rgb, step(0.0, age) * fade);
}

void fragment() {
	// Screen-space bevels stay fine on both phone and desktop boards.
	vec3 distance_px = barycentric / max(fwidth(barycentric), vec3(0.0001));
	float edge = min(distance_px.x, min(distance_px.y, distance_px.z));
	float bevel = 1.0 - smoothstep(0.0, 2.1, edge);
	vec3 tint = COLOR.rgb;
	float facet = 0.19 + 0.30 * barycentric.x + 0.22 * smoothstep(-0.02, 0.02, reflection);
	float sheen = 1.0 - smoothstep(0.0, 0.12, abs(reflection));
	vec3 face = tint * facet + vec3(0.025 + glint * 0.25 + sheen * 0.18);
	vec3 rim = mix(tint, vec3(1.0), 0.26 + 0.56 * glint);
	COLOR.rgb = mix(face, rim * (glow ? 1.35 + glint * 0.65 : 1.0), bevel);
	COLOR.a *= smoothstep(0.0, 0.72, edge) * (0.84 + 0.16 * bevel);
}
