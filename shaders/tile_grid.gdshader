shader_type canvas_item;
render_mode unshaded;

uniform vec2 dimensions;
uniform vec4 tint : source_color;
uniform bool neon;

void fragment() {
	vec2 p = UV * dimensions;
	vec2 local = fract(p);
	float pixel = fwidth(p.x);
	// A narrow highlight on the upper lip keeps the seams clear at phone size.
	vec2 d = abs(local - 0.5) - 0.39;
	float edge = 0.11 - length(max(d, 0.0)) - min(max(d.x, d.y), 0.0);
	float lip = 1.0 - smoothstep(0.0, 1.4 * pixel, abs(edge - 1.9 * pixel));
	float slope = dot(local, vec2(0.28, 0.72));
	float light = 1.0 - 0.4 * UV.y + 0.22 * (1.0 - slope);
	vec3 tile = tint.rgb * light + vec3(0.15, 0.18, 0.21) * lip * (1.0 - slope);
	tile += 0.04 * (1.0 - smoothstep(0.0, 0.75, length(UV - vec2(0.36, 0.1))));
	if (neon) {
		tile *= 0.8;
	}
	COLOR = vec4(tile, smoothstep(0.12 * pixel, 1.55 * pixel, edge));
}
