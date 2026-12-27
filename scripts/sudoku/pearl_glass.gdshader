shader_type canvas_item;
render_mode unshaded;

uniform int side = 9;
uniform vec2 box_size = vec2(3.0);
uniform vec4 paper : source_color;
uniform vec4 line : source_color;
uniform vec4 neon_rim : source_color;
uniform bool neon;
uniform bool dark_mode;

void fragment() {
	vec2 p = UV * float(side);
	float pixel = fwidth(p.x);
	vec2 box = floor(p / box_size);
	vec2 local = p - box * box_size;
	float alternate = mod(box.x + box.y, 2.0);
	float slope = dot(local / box_size, vec2(0.32, 0.68));
	// A pair of soft reflections crosses each pane, not each digit.
	float stripe = fract((p.x + 0.58 * p.y) * 0.24);
	float shine = smoothstep(0.12, 0.43, stripe) * (1.0 - smoothstep(0.43, 0.46, stripe));
	shine += smoothstep(0.47, 0.52, stripe) * (1.0 - smoothstep(0.52, 0.54, stripe));
	vec2 seam = min(fract(p), 1.0 - fract(p));
	float grid = 1.0 - smoothstep(0.003, pixel + 0.005, min(seam.x, seam.y));

	// Rounded, beveled box edges stay distinct from the fine grid in monochrome.
	vec2 corner = vec2(0.21) - min(local, box_size - local);
	float edge = 0.21 - length(max(corner, 0.0)) - min(max(corner.x, corner.y), 0.0);
	float channel = max(0.046, pixel * 1.6);
	vec3 face;
	if (neon && dark_mode) {
		// Thin light pipes in smoked glass. Keep the reflections below bloom threshold.
		channel = max(0.024, pixel * 0.75);
		float tube = 1.0 - smoothstep(0.011, 0.011 + pixel, abs(edge - channel - 0.018));
		face = paper.rgb + (paper.rgb * 0.24 + line.rgb * 0.08) * (1.0 - slope);
		face = mix(face, line.rgb, alternate * 0.16);
		face += (line.rgb * 0.06 + 0.004) * shine;
		face = mix(face, line.rgb, grid * 0.86);
		face += neon_rim.rgb * (0.027 * exp(-edge * 8.0) + tube * (0.70 - 0.24 * slope));
	} else {
		face = paper.rgb * (1.03 - 0.09 * slope);
		vec3 box_tint = dark_mode ? line.rgb : min(line.rgb, vec3(0.52, 0.60, 0.72));
		face = mix(face, box_tint, alternate * (dark_mode ? 0.27 : 0.34));
		face = mix(face, vec3(1.0), 0.085 * shine);
		face = mix(face, line.rgb, grid * 0.73);
		float rim = 1.0 - smoothstep(0.007, 0.008 + pixel, abs(edge - channel - 0.023));
		face *= 0.72 + 0.28 * smoothstep(channel, channel + 0.12, edge);
		face = mix(face, vec3(1.0), rim * (0.81 - 0.33 * slope));
	}
	COLOR = vec4(face, smoothstep(channel - pixel * 0.5, channel + pixel * 0.5, edge));
}
