shader_type canvas_item;
render_mode unshaded;

uniform int side;
uniform int tank_ids[121];
uniform vec4 tints[20] : source_color;
uniform float levels[20];
uniform float laps[20];
uniform bool still;
uniform bool neon;
uniform bool bubbles;

int region_at(ivec2 cell) {
	if (cell.x < 0 || cell.y < 0 || cell.x >= side || cell.y >= side) {
		return -1;
	}
	return tank_ids[cell.y * side + cell.x];
}

#include "res://shaders/glass_edge.gdshaderinc"
#include "res://shaders/organic_water.gdshaderinc"

vec3 water(vec2 uv, float depth, float time) {
	float rays = organic_water_rays(uv, time);
	vec3 body = mix(vec3(0.015, 0.16, 0.39), vec3(0.01, 0.65, 0.83), exp(-4.2 * depth));
	body += vec3(0.0, 0.042, 0.072) * rays;
	body += vec3(0.0, 0.14, 0.22) * exp(-28.0 * depth);
	float caustic = organic_water_caustics(uv, time * 0.75, vec2(26.0, 47.0));
	body += vec3(0.015, 0.085, 0.115) * caustic * smoothstep(0.20, 1.25, depth);
	if (bubbles) {
		body += organic_water_bubbles(uv, time, 6.4, 0.24) * vec3(0.68, 0.97, 1.0) * smoothstep(0.06, 0.16, depth);
	}
	return body;
}

void fragment() {
	vec2 p = UV * float(side);
	vec2 local = fract(p);
	ivec2 cell = min(ivec2(floor(p)), ivec2(side - 1));
	int tank = region_at(cell);
	float pixel = fwidth(p.x);
	float edge = glass_edge(cell, tank, local);
	float time = (still ? 0.0 : TIME) + float(tank) * 2.39;
	vec3 tint = tints[tank].rgb;
	float light = 0.93 + 0.075 * cos(p.x * 1.4 + p.y * 1.65 + float(tank));
	vec3 glass = tint * light;
	glass += vec3(0.10) * smoothstep(0.78, 1.0, cos(p.x * 3.0 + p.y * 1.4));
	glass *= 0.76 + 0.24 * smoothstep(0.035, 0.19, edge);
	glass += vec3(0.19) * (1.0 - smoothstep(0.0, 0.024, abs(edge - 0.059)));
	if (neon) {
		glass *= 0.74;
	}

	// The surface travels uninterrupted through every column of this tank.
	float height = p.y - levels[tank] - 0.18;
	float crest = 0.047 * sin(p.x * 3.3 + time * 1.8) + 0.021 * sin(p.x * 7.3 - time * 1.4);
	// Only the meniscus laps against the walls. The tank keeps one level.
	float lap = laps[tank];
	float wall = 1.0 - smoothstep(0.09, 0.48, edge);
	float wake = sin(lap * 3.14159) * (1.0 - lap);
	crest += (0.07 + 0.10 * wall) * wake * sin(p.x * 3.8 - lap * 10.0);
	float depth = height - crest + 0.04 * (1.0 - smoothstep(0.08, 0.19, edge));
	float rear = height + 0.036 + 0.048 * cos(p.x * 4.5 - time * 1.24);
	float inside = smoothstep(0.093 - pixel, 0.093, edge);
	vec3 fill = mix(glass, vec3(0.14, 0.78, 0.92), smoothstep(-pixel, pixel, rear) * 0.77);
	if (depth > -pixel) {
		vec3 liquid = water(UV, max(depth, 0.0), time);
		liquid *= (neon ? 0.79 : 1.0) * (0.78 + 0.22 * smoothstep(0.09, 0.17, edge));
		float foam = 1.0 - smoothstep(0.018, 0.018 + pixel, abs(depth));
		liquid = mix(liquid, vec3(0.79, 1.0, 1.0), foam);
		liquid += vec3(0.44, 0.61, 0.67) * wake * wall * (1.0 - smoothstep(0.0, 0.20, depth));
		fill = mix(fill, liquid, smoothstep(-pixel, pixel, depth));
	}
	vec3 color = mix(glass, fill, inside);
	vec2 seam = min(local, 1.0 - local);
	float grid = 1.0 - smoothstep(0.003, 0.003 + pixel, min(seam.x, seam.y));
	color = mix(color, depth > 0.0 ? vec3(0.69, 0.93, 1.0) : vec3(0.08, 0.14, 0.24), grid * 0.34);
	COLOR = vec4(color, smoothstep(0.034 - pixel * 0.5, 0.034 + pixel * 0.5, edge));
}
