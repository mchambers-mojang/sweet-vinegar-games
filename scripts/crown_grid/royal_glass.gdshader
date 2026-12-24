shader_type canvas_item;
render_mode unshaded;

uniform int side;
uniform int regions[100];
uniform vec4 tints[10] : source_color;
uniform vec4 bounds[10];
uniform int inspected = -1;
uniform bool neon;

int region_at(ivec2 cell) {
	if (cell.x < 0 || cell.y < 0 || cell.x >= side || cell.y >= side) {
		return -1;
	}
	return regions[cell.y * side + cell.x];
}

#include "res://shaders/glass_edge.gdshaderinc"

void fragment() {
	vec2 p = UV * float(side);
	ivec2 cell = min(ivec2(floor(p)), ivec2(side - 1));
	vec2 local = fract(p);
	int region = region_at(cell);
	float edge = glass_edge(cell, region, local);
	float pixel = fwidth(p.x);

	// One gradient per region, with a reflection that spans the entire board.
	vec4 box = bounds[region];
	vec2 q = (p - box.xy) / (box.zw - box.xy);
	float shade = smoothstep(0.44, 1.1, q.y + 0.34 * (q.x - 0.25));
	vec3 tint = tints[region].rgb;
	vec3 glass = mix(tint, max(tint * 0.88 - 0.155, vec3(0.035)), shade);
	float stripe = fract((p.x + p.y * 0.5) * 0.32);
	float shine = smoothstep(0.0, 0.26, stripe) * (1.0 - smoothstep(0.26, 0.29, stripe));
	shine += smoothstep(0.29, 0.36, stripe) * (1.0 - smoothstep(0.36, 0.39, stripe));
	glass = mix(glass, vec3(1.0), 0.13 * shine);

	// A dark channel and a light bevel separate regions even in monochrome.
	vec2 seam = min(local, 1.0 - local);
	float grid = 1.0 - smoothstep(0.002, 0.003 + pixel, min(seam.x, seam.y));
	glass *= 1.0 - 0.23 * grid;
	glass *= 0.78 + 0.22 * smoothstep(0.04, 0.14, edge);
	float channel = max(0.045, pixel * 1.6);
	float rim = 1.0 - smoothstep(0.012, 0.012 + pixel, abs(edge - channel - 0.027));
	if (neon) {
		glass = max(vec3(0.0), glass * 0.79 - 0.12);
	}
	glass = mix(glass, vec3(neon ? 0.76 : 1.0), rim * (0.84 - q.y * 0.22));
	if (inspected >= 0 && region != inspected) {
		glass *= 0.31;
	}
	COLOR = vec4(glass, smoothstep(channel - pixel * 0.5, channel + pixel * 0.5, edge));
}
