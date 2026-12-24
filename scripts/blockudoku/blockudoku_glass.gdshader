shader_type canvas_item;
render_mode unshaded;

uniform bool neon;
uniform vec4 primary : source_color;
uniform vec4 secondary : source_color;
uniform vec4 tiles[81] : source_color;
uniform bool tray;
uniform vec2 dimensions = vec2(9.0);

// Saves contain cell colors rather than piece IDs. Join adjacent matching colors.
int region_at(ivec2 cell) {
	if (cell.x < 0 || cell.y < 0 || cell.x >= 9 || cell.y >= 9) {
		return -1;
	}
	vec4 tile = tiles[cell.y * 9 + cell.x];
	return tile.a > 0.0 ? int(packUnorm4x8(vec4(tile.rgb, 0.0))) : -1;
}

#include "res://shaders/glass_edge.gdshaderinc"

vec3 backdrop(vec2 p, vec2 uv, float line) {
	vec2 index = floor(p / 3.0);
	float alternate = mod(index.x + index.y, 2.0);
	vec3 blue = neon ? primary.rgb : vec3(0.23, 0.72, 1.0);
	vec3 violet = neon ? secondary.rgb : vec3(0.68, 0.45, 1.0);
	vec3 tint = mix(blue, violet, 0.14 + 0.48 * alternate + 0.18 * uv.y);
	vec3 glass = vec3(0.043, 0.051, 0.147) + tint * (0.126 - 0.062 * uv.y - 0.035 * alternate);
	float stripe = fract((uv.x + 0.56 * uv.y) * 1.55);
	float shine = smoothstep(0.12, 0.50, stripe) * (1.0 - smoothstep(0.50, 0.52, stripe));
	glass += tint * shine * 0.032;
	return glass + (vec3(0.13, 0.15, 0.19) + 0.06 * tint) * line;
}

void fragment() {
	vec2 p = UV * dimensions;
	ivec2 cell = min(ivec2(floor(p)), ivec2(dimensions) - 1);
	float pixel = fwidth(p.x);
	vec2 seam = min(fract(p), 1.0 - fract(p));
	float line = 1.0 - smoothstep(0.0, pixel * 1.1, min(seam.x, seam.y));
	vec3 glass = tray ? vec3(0.0) : backdrop(p, UV, line);
	float alpha = 0.0;
	int region = region_at(cell);
	if (region >= 0) {
		float edge = glass_edge(cell, region, fract(p));
		float stripe = fract((p.x + p.y * 0.52) * 0.36);
		float shine = smoothstep(0.12, 0.53, stripe) * (1.0 - smoothstep(0.53, 0.56, stripe));
		vec3 tint = tiles[cell.y * 9 + cell.x].rgb;
		vec3 face = tint * (0.76 + 0.20 * smoothstep(0.0, 0.28, edge));
		face = mix(face, vec3(1.0), 0.22 * shine);
		face *= 1.0 - 0.32 * line;
		float rim = 1.0 - smoothstep(0.012, 0.012 + pixel, abs(edge - 0.041));
		face = mix(face, tint + vec3(0.54), rim);
		alpha = smoothstep(0.016 - pixel * 0.5, 0.016 + pixel * 0.5, edge);
		glass = tray ? face : mix(glass, face * (neon ? 0.70 : 1.0), alpha);
	}
	if (tray) {
		COLOR *= vec4(glass, alpha);
	} else {
		// Keep box boundaries legible even where a piece spans two boxes.
		vec2 box = min(abs(p - 3.0), abs(p - 6.0));
		float distance_to_box = min(box.x, box.y);
		float divider = 1.0 - smoothstep(0.012, 0.012 + pixel, distance_to_box);
		glass *= 0.48 + 0.52 * smoothstep(0.026, 0.026 + pixel, distance_to_box);
		glass = mix(glass, neon ? primary.rgb : vec3(0.6, 0.76, 0.94), divider * 0.78);
		vec2 corner = abs(p - 4.5) - 4.29;
		float edge = 0.21 - length(max(corner, 0.0));
		COLOR = vec4(glass, smoothstep(0.0, pixel, edge));
	}
}
