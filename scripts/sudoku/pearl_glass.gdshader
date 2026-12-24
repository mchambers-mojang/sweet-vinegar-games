shader_type canvas_item;
render_mode unshaded;

uniform int side = 9;
uniform vec2 box_size = vec2(3.0);
uniform vec4 paper : source_color;
uniform vec4 line : source_color;
uniform bool neon;

void fragment() {
	vec2 p = UV * float(side);
	float pixel = fwidth(p.x);
	vec2 box = floor(p / box_size);
	vec2 local = p - box * box_size;
	float alternate = mod(box.x + box.y, 2.0);
	float slope = dot(local / box_size, vec2(0.32, 0.68));
	vec3 face = paper.rgb * (1.06 - 0.21 * slope);
	face = mix(face, line.rgb, alternate * 0.12);

	// A pair of soft reflections crosses each pane, not each digit.
	float stripe = fract((p.x + 0.58 * p.y) * 0.24);
	float shine = smoothstep(0.12, 0.43, stripe) * (1.0 - smoothstep(0.43, 0.46, stripe));
	shine += smoothstep(0.47, 0.52, stripe) * (1.0 - smoothstep(0.52, 0.54, stripe));
	face = mix(face, vec3(1.0), 0.15 * shine);

	vec2 seam = min(fract(p), 1.0 - fract(p));
	float grid = 1.0 - smoothstep(0.003, pixel + 0.005, min(seam.x, seam.y));
	face = mix(face, line.rgb, grid * 0.73);

	// Rounded, beveled box edges stay distinct from the fine grid in monochrome.
	vec2 corner = vec2(0.21) - min(local, box_size - local);
	float edge = 0.21 - length(max(corner, 0.0)) - min(max(corner.x, corner.y), 0.0);
	float channel = max(0.046, pixel * 1.6);
	float rim = 1.0 - smoothstep(0.007, 0.008 + pixel, abs(edge - channel - 0.023));
	face *= 0.72 + 0.28 * smoothstep(channel, channel + 0.12, edge);
	face = mix(face, vec3(1.0), rim * (0.81 - 0.33 * slope));
	COLOR = vec4(face * (neon ? 0.65 : 1.0), smoothstep(channel - pixel * 0.5, channel + pixel * 0.5, edge));
}
