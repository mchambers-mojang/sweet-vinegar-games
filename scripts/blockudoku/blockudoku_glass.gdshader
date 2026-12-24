shader_type canvas_item;
render_mode unshaded;

uniform bool neon;
uniform vec4 primary : source_color;
uniform vec4 secondary : source_color;
uniform vec4 tiles[81] : source_color;
uniform bool tray;
uniform vec2 dimensions = vec2(9.0);

const int PREVIEW_REGION = 1 << 24; // Outside the packed RGB range.

// Saves contain cell colors rather than piece IDs. Join adjacent matching colors.
int region_at(ivec2 cell) {
	if (cell.x < 0 || cell.y < 0 || cell.x >= 9 || cell.y >= 9) {
		return -1;
	}
	vec4 tile = tiles[cell.y * 9 + cell.x];
	if (tile.a < 1.0) {
		return tile.a > 0.0 ? PREVIEW_REGION : -1;
	}
	return int(packUnorm4x8(vec4(tile.rgb, 0.0)));
}

#include "res://shaders/glass_edge.gdshaderinc"

vec3 pinpoints(vec2 p, vec2 seam, float pixel) {
	vec2 box = floor(p / 3.0);
	float alternate = mod(box.x + box.y, 2.0);
	vec3 accent = neon ? primary.rgb : vec3(0.38, 0.78, 1.0);
	vec3 glass = mix(vec3(0.086, 0.12, 0.19), vec3(0.06, 0.076, 0.15), p.y / 9.0);
	glass += (1.0 - alternate) * (vec3(0.012) + 0.009 * secondary.rgb);

	// Only the nine boxes have continuous borders. Dots mark the other intersections.
	vec2 box_edge = min(abs(p - 3.0), abs(p - 6.0));
	float distance_to_box = min(box_edge.x, box_edge.y);
	float divider = 1.0 - smoothstep(0.007, 0.007 + pixel, distance_to_box);
	glass += accent * (0.047 * exp(-distance_to_box * 12.0) + 0.22 * divider);
	glass += vec3(0.10, 0.10, 0.18) * divider;
	float dot_radius = max(0.029, pixel * 0.85);
	float point = 1.0 - smoothstep(dot_radius - 0.5 * pixel, dot_radius + 0.5 * pixel, length(seam));
	if (max(abs(p.x - 4.5), abs(p.y - 4.5)) < 4.0) {
		glass = mix(glass, vec3(0.29, 0.37, 0.54), point);
	}
	float crosshair = 1.0 - smoothstep(0.11, 0.11 + pixel, max(box_edge.x, box_edge.y));
	return mix(glass, vec3(0.76, 0.94, 1.0), divider * crosshair);
}

vec3 tube(vec4 tile, vec3 glass, vec2 p, float edge, float seam, float pixel) {
	vec3 tint = tile.rgb;
	float stripe = fract((p.x + 0.5 * p.y) * 0.36);
	float shine = smoothstep(0.08, 0.49, stripe) * (1.0 - smoothstep(0.49, 0.51, stripe));
	float light = exp(-abs(edge) * 8.0);
	vec3 face = vec3(0.084, 0.074, 0.104) + tint * (0.19 + 0.24 * light);
	face += vec3(0.022) * shine;
	float line = 1.0 - smoothstep(0.0, pixel * 1.1, seam);
	face = mix(face, vec3(0.65) + 0.30 * tint, 0.18 * line);
	float rim = 1.0 - smoothstep(0.01, 0.016 + pixel, abs(edge));
	vec3 ink = tile.a < 1.0 ? vec3(0.76, 1.0, 1.0) : tint * 0.61 + vec3(0.19);
	return mix(mix(glass, face, tile.a), ink, rim);
}

void fragment() {
	vec2 p = UV * dimensions;
	ivec2 cell = min(ivec2(floor(p)), ivec2(dimensions) - 1);
	float pixel = fwidth(p.x);
	vec2 seam = min(fract(p), 1.0 - fract(p));
	vec3 glass = tray ? vec3(0.0) : pinpoints(p, seam, pixel);
	float alpha = 0.0;
	int region = region_at(cell);
	if (region >= 0) {
		// In cell units, keep the same narrow gap and rounded silhouette at every scale.
		float edge = glass_edge(cell, region, fract(p), 0.35, 0.10) - 0.04;
		vec3 face = tube(tiles[cell.y * 9 + cell.x], glass, p, edge, min(seam.x, seam.y), pixel);
		alpha = smoothstep(-0.033 - pixel * 0.5, -0.033 + pixel * 0.5, edge);
		glass = tray ? face : mix(glass, face, alpha);
	}
	if (tray) {
		COLOR *= vec4(glass, alpha);
	} else {
		vec2 corner = abs(p - 4.5) - 4.29;
		float edge = 0.21 - length(max(corner, 0.0));
		COLOR = vec4(glass, smoothstep(0.0, pixel, edge));
	}
}
