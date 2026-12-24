shader_type canvas_item;
render_mode unshaded;

uniform vec2 dimensions;
uniform vec4 tint : source_color;
uniform bool neon;
uniform bool custom_palette;
uniform vec4 paper : source_color;
uniform vec4 primary : source_color;
uniform vec4 secondary : source_color;

void fragment() {
	vec2 p = UV * dimensions;
	vec2 local = fract(p);
	float pixel = fwidth(p.x);
	// A narrow highlight on the upper lip keeps the seams clear at phone size.
	vec2 d = abs(local - 0.5) - 0.39;
	float edge = 0.11 - length(max(d, 0.0)) - min(max(d.x, d.y), 0.0);
	float lip = 1.0 - smoothstep(0.0, 1.4 * pixel, abs(edge - 1.9 * pixel));
	float slope = dot(local, vec2(0.28, 0.72));
	vec3 tile;
	if (neon) {
		// One reflection across the glass; keep the individual seams below bloom.
		float stripe = fract((p.x + 0.52 * p.y) * 0.265);
		float shine = smoothstep(0.15, 0.42, stripe) * (1.0 - smoothstep(0.42, 0.45, stripe));
		vec3 glow = mix(primary.rgb, secondary.rgb, 0.45 * smoothstep(0.0, 1.0, UV.y + 0.25 * UV.x));
		tile = vec3(0.042, 0.052, 0.147) + tint.rgb * (0.88 - 0.45 * UV.y - 0.28 * slope);
		if (custom_palette) {
			tile = paper.rgb * (1.18 - 0.36 * UV.y - 0.22 * slope);
		}
		tile += glow * (0.046 * shine + 0.03 * exp(-edge * 6.0) + lip * (0.27 - 0.18 * slope));
	} else {
		float light = 1.0 - 0.4 * UV.y + 0.22 * (1.0 - slope);
		tile = tint.rgb * light + vec3(0.15, 0.18, 0.21) * lip * (1.0 - slope);
		tile += 0.04 * (1.0 - smoothstep(0.0, 0.75, length(UV - vec2(0.36, 0.1))));
	}
	COLOR = vec4(tile, smoothstep(0.12 * pixel, 1.55 * pixel, edge));
}
