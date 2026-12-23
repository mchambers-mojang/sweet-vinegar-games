shader_type canvas_item;
render_mode unshaded;

uniform int side;
uniform int tank_ids[121];
uniform vec4 tints[20] : source_color;
uniform float levels[20];
uniform bool neon;
uniform bool bubbles;

int tank_at(ivec2 cell) {
	if (cell.x < 0 || cell.y < 0 || cell.x >= side || cell.y >= side) {
		return -1;
	}
	return tank_ids[cell.y * side + cell.x];
}

// Distance to the outline of the whole polyomino, not an individual square.
float glass_edge(ivec2 cell, int tank, vec2 local) {
	ivec2 dir = ivec2(sign(local - 0.5));
	vec2 edge = min(local, 1.0 - local);
	bool horizontal = tank_at(cell + ivec2(dir.x, 0)) != tank;
	bool vertical = tank_at(cell + ivec2(0, dir.y)) != tank;
	if (horizontal && vertical) {
		vec2 d = 0.18 - edge;
		return 0.18 - length(max(d, 0.0)) - min(max(d.x, d.y), 0.0);
	}
	if (horizontal) {
		return edge.x;
	}
	if (vertical) {
		return edge.y;
	}
	if (tank_at(cell + dir) != tank) {
		return length(edge);
	}
	return 1.0;
}

// Sparse, drifting pockets of air. Their coordinates are independent of the grid.
float air(vec2 p, float time) {
	vec2 q = p * vec2(1.39, 0.87) + vec2(0.043 * sin(time + p.y * 3.0), time * 0.34);
	vec2 id = floor(q);
	float seed = fract(52.982 * fract(dot(id, vec2(0.06711, 0.00584))));
	vec2 center = vec2(0.2 + 0.6 * seed, 0.2 + 0.6 * fract(seed * 13.0));
	vec2 delta = (fract(q) - center) / vec2(1.39, 0.87);
	float radius = 0.018 + 0.04 * fract(seed * 5.0);
	float rim = 1.0 - smoothstep(0.0, 0.014, abs(length(delta) - radius));
	float glint = 1.0 - smoothstep(0.0, radius * 0.7, length(delta + radius * 0.45));
	return (rim * 0.36 + glint * 0.8) * smoothstep(0.08, 0.56, seed);
}

vec3 water(vec2 p, float depth, float time) {
	float x = p.x - p.y * 0.26 + 0.07 * sin(p.y * 2.0 + time);
	float rays = sin(x * 5.1 + sin(x * 3.7 + time)) + sin(x * 14.0 + time * 0.7);
	vec3 body = mix(vec3(0.015, 0.16, 0.39), vec3(0.01, 0.65, 0.83), exp(-4.2 * depth));
	body += vec3(0.0, 0.035, 0.06) * (0.5 + 0.5 * rays);
	body += vec3(0.0, 0.14, 0.22) * exp(-28.0 * depth);
	// Light refracted by the ripples forms drifting, intersecting threads at depth.
	vec2 q = p * vec2(5.5, 10.0) + sin(p.yx * 4.0 + time * 0.73);
	float folds = sin(q.x + time * 0.5) + sin(q.y - time * 0.61) + 0.55 * sin(q.x + q.y);
	float caustic = 1.0 - smoothstep(0.0, 0.44, abs(folds));
	body += vec3(0.01, 0.065, 0.085) * caustic * smoothstep(0.25, 1.3, depth);
	if (bubbles) {
		body += air(p, time) * vec3(0.68, 0.97, 1.0) * smoothstep(0.06, 0.16, depth);
	}
	return body;
}

void fragment() {
	vec2 p = UV * float(side);
	vec2 local = fract(p);
	ivec2 cell = min(ivec2(floor(p)), ivec2(side - 1));
	int tank = tank_at(cell);
	float pixel = fwidth(p.x);
	float edge = glass_edge(cell, tank, local);
	float time = TIME + float(tank) * 2.39;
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
	float depth = height - crest + 0.04 * (1.0 - smoothstep(0.08, 0.19, edge));
	float rear = height + 0.036 + 0.048 * cos(p.x * 4.5 - time * 1.24);
	float inside = smoothstep(0.093 - pixel, 0.093, edge);
	vec3 fill = mix(glass, vec3(0.14, 0.78, 0.92), smoothstep(-pixel, pixel, rear) * 0.77);
	if (depth > -pixel) {
		vec3 liquid = water(p, max(depth, 0.0), time);
		liquid *= (neon ? 0.79 : 1.0) * (0.78 + 0.22 * smoothstep(0.09, 0.17, edge));
		float foam = 1.0 - smoothstep(0.018, 0.018 + pixel, abs(depth));
		liquid = mix(liquid, vec3(0.79, 1.0, 1.0), foam);
		fill = mix(fill, liquid, smoothstep(-pixel, pixel, depth));
	}
	vec3 color = mix(glass, fill, inside);
	vec2 seam = min(local, 1.0 - local);
	float grid = 1.0 - smoothstep(0.003, 0.003 + pixel, min(seam.x, seam.y));
	color = mix(color, depth > 0.0 ? vec3(0.69, 0.93, 1.0) : vec3(0.08, 0.14, 0.24), grid * 0.34);
	COLOR = vec4(color, smoothstep(0.034 - pixel * 0.5, 0.034 + pixel * 0.5, edge));
}
