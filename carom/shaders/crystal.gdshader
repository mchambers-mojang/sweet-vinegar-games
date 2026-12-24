shader_type spatial;
render_mode unshaded;

uniform float pulse;
varying float reflection;

void vertex() {
	reflection = VERTEX.x + 0.5 * VERTEX.z;
}

void fragment() {
	vec3 crystal = vec3(0.005, 0.21, 0.75);
	float bevel = 1.0 - smoothstep(0.09, 0.34, min(UV.x, 1.0 - UV.x));
	float glint = 1.0 - smoothstep(0.0, 0.18, abs(reflection + 0.18));
	vec3 face = vec3(0.005, 1.06, 1.43) + vec3(0.17, 0.8, 0.92) * (bevel + glint);
	ALBEDO = mix(crystal, face, smoothstep(0.4, 1.0, UV.y)) + pulse * vec3(1.9, 2.1, 2.4);
}
