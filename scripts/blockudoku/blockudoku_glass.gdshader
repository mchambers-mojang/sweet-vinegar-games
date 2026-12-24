shader_type canvas_item;
render_mode unshaded;

uniform bool neon;

float inset(vec2 p, float half_side, float radius) {
	vec2 d = abs(p) - (half_side - radius);
	return radius - length(max(d, 0.0)) - min(max(d.x, d.y), 0.0);
}

void fragment() {
	vec2 p = UV * 9.0;
	float pixel = fwidth(p.x);
	vec2 box = mod(p, 3.0) - 1.5;
	float plate = inset(box, 1.467, 0.19);
	vec2 index = floor(p / 3.0);
	float alternate = mod(index.x + index.y, 2.0);
	vec3 tint = mix(vec3(0.20, 0.33, 0.55), vec3(0.26, 0.24, 0.48), alternate);
	vec3 rim = mix(vec3(0.45, 0.83, 1.0), vec3(0.72, 0.64, 1.0), alternate);

	// Nine raised plates with recessed sockets. The lip catches light from above.
	vec2 cell = fract(p) - 0.5;
	float socket = inset(cell, 0.431, 0.11);
	float recess = smoothstep(-pixel, pixel, socket);
	float shade = 0.96 - 0.15 * box.y - 0.07 * box.x;
	vec3 glass = tint * shade * mix(1.0, 0.6 + 0.24 * cell.y, recess);
	float lip = 1.0 - smoothstep(0.0, pixel + 0.013, abs(socket));
	glass += rim * lip * (0.11 + cell.y * 0.24);
	float glint = 1.0 - smoothstep(0.0, 0.03 + pixel, plate);
	glass = mix(glass, rim, glint * (0.85 - 0.15 * box.y));
	if (neon) {
		glass *= 0.76;
	}
	COLOR = vec4(glass, smoothstep(-pixel * 0.5, pixel * 0.5, plate));
}
