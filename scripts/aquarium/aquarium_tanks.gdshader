shader_type canvas_item;
render_mode unshaded;

uniform int side;
uniform int tank_ids[121];
uniform vec4 tints[20] : source_color;
uniform float levels[20];
uniform float laps[20];
uniform vec4 impacts[20]; // Tap, signed strength (+ fill, - drain), left and right walls.
uniform float tap_rows[20];
uniform float finish = 1.0;
uniform bool still;
uniform bool neon;
uniform bool particles;

int region_at(ivec2 cell) {
	if (cell.x < 0 || cell.y < 0 || cell.x >= side || cell.y >= side) {
		return -1;
	}
	return tank_ids[cell.y * side + cell.x];
}

#include "res://shaders/glass_edge.gdshaderinc"
#include "res://shaders/organic_water.gdshaderinc"
#include "res://scripts/aquarium/aquarium_fish.gdshaderinc"

vec3 water(vec2 uv, float depth, float time) {
	float rays = organic_water_rays(uv, time);
	vec3 body = mix(vec3(0.015, 0.16, 0.39), vec3(0.01, 0.65, 0.83), exp(-4.2 * depth));
	body += vec3(0.0, 0.042, 0.072) * rays;
	body += vec3(0.0, 0.14, 0.22) * exp(-28.0 * depth);
	float caustic = organic_water_caustics(uv, time * 0.75, vec2(26.0, 47.0));
	body += vec3(0.015, 0.085, 0.115) * caustic * smoothstep(0.20, 1.25, depth);
	if (particles) {
		body += organic_water_bubbles(uv, time, 6.4, 0.24) * vec3(0.68, 0.97, 1.0) * smoothstep(0.06, 0.16, depth);
	}
	return body;
}

// Rounded wavefront in tank coordinates, continuous across grid seams.
float arrival(float x, vec4 impact) {
	float dx = x - impact.x;
	return 0.38 * (sqrt(dx * dx + 0.16) - 0.4) / max(2.0, impact.w - impact.z);
}

// A low swell travels away from the tap and rolls back off the glass.
vec2 swell(float x, float phase, vec4 impact) {
	float age = phase - arrival(x, impact);
	float envelope = smoothstep(0.0, 0.13, age) * (1.0 - smoothstep(0.18, 0.66, age));
	float across = (x - impact.z) / max(2.0, impact.w - impact.z);
	float reflection = sin(phase * 3.14159) * sin(phase * 10.0 - across * 4.0);
	float wave = -0.14 * cos((age - 0.13) * 14.0) * envelope + 0.053 * reflection;
	return vec2(wave * impact.y, envelope * abs(impact.y));
}

// Stagger the spray across the crest. Near the lid only the bubbles remain.
vec3 spray(vec3 base, vec2 pos, float phase, vec4 impact, float room, float pixel) {
	bool airborne = pos.y < 0.0;
	if (airborne && room <= 0.10) {
		return base;
	}
	int count = airborne && impact.w - impact.z >= 2.0 ? 6 : 4;
	for (int i = 0; i < count; i++) {
		float k = float(i) + (airborne ? 0.0 : 4.0);
		float u = 0.12 + 0.76 * fract(0.04 + k * 0.618);
		// Two smaller drops trail the first pair on wider surfaces.
		if (i >= 4) {
			u = i == 4 ? 0.56 : 0.21;
		}
		float origin = mix(impact.z, impact.w, u);
		float age = phase - arrival(origin, impact) - 0.05 - 0.10 * fract(k * 0.72);
		float flight = age / (0.35 + 0.15 * fract(0.2 + k * 0.43));
		if (flight <= 0.0 || flight >= 1.0) {
			continue;
		}
		float arc = 4.0 * flight * (1.0 - flight);
		float drift = (u - 0.5) * flight * min(0.82, 0.28 * (impact.w - impact.z));
		float r = max(pixel, 0.018 + 0.024 * fract(0.3 + k * 0.72));
		vec2 q = pos - vec2(origin + drift, 0.0);
		float fade = smoothstep(0.0, 0.45, arc);
		if (airborne) {
			float scale = i < 4 ? 1.0 : 0.62;
			float rise = arc * (0.27 + 0.18 * fract(0.4 + k * 0.43)) * abs(impact.y);
			q.y += scale * min(rise + 0.06 * (1.0 - flight), room * (0.58 + 0.2 * fract(k * 0.37)));
			q.x += q.y * (u - 0.5) * (1.0 - flight * 2.0);
			q.y *= 0.62 + 0.28 * arc;
			r *= 1.5 * scale;
			float d = length(q);
			float bead = 1.0 - smoothstep(r - pixel, r + pixel, d);
			float shine = max(smoothstep(0.55 * r, r, d), smoothstep(-0.1 * r, 0.7 * r, -q.y));
			vec3 tint = mix(vec3(0.05, 0.49, 0.83), vec3(0.85, 1.0, 1.0), shine);
			base = mix(base, tint, bead * fade * smoothstep(0.10, 0.38, room));
		} else {
			q.y -= arc * (0.13 + 0.25 * fract(k * 0.68));
			float rim = 1.0 - smoothstep(0.0, pixel + 0.008, abs(length(q) - r));
			base = mix(base, vec3(0.64, 0.96, 1.0), 0.63 * rim * fade);
		}
	}
	return base;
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
	float surface = levels[tank] + 0.18;
	float height = p.y - surface;
	float crest = 0.047 * sin(p.x * 3.3 + time * 1.8) + 0.021 * sin(p.x * 7.3 - time * 1.4);
	float lap = laps[tank];
	vec4 impact = impacts[tank];
	float churn = 0.0;
	float room = 0.0;
	if (lap > 0.0 && height > -0.85 && height < 0.65) {
		ivec2 above = ivec2(cell.x, int(floor(surface)) - 1);
		room = region_at(above) == tank ? 1.0 : max(0.0, fract(surface) - 0.10);
		vec2 roll = swell(p.x, lap, impact);
		churn = roll.y;
		crest = crest * (1.0 - 0.60 * churn) + roll.x;
		// At a shelf the excess rolls down rather than flattening against the lid.
		crest += 0.075 * churn * (1.0 - smoothstep(0.08, 0.28, room));
	}
	float depth = height - crest + 0.04 * (1.0 - smoothstep(0.08, 0.19, edge));
	float rear = height + 0.036 + 0.048 * cos(p.x * 4.5 - time * 1.24) - 0.56 * crest * churn;
	float inside = smoothstep(0.093 - pixel, 0.093, edge);
	vec3 fill = mix(glass, vec3(0.14, 0.78, 0.92), smoothstep(-pixel, pixel, rear) * 0.77);
	if (depth > -pixel) {
		vec3 liquid = water(UV, max(depth, 0.0), time);
		liquid *= (neon ? 0.79 : 1.0) * (0.78 + 0.22 * smoothstep(0.09, 0.17, edge));
		if (particles) {
			liquid = aquarium_fish(liquid, p, tank, time, pixel);
		}
		float line = 0.018 + churn * 0.025;
		float foam = 1.0 - smoothstep(line, line + pixel, abs(depth));
		liquid = mix(liquid, vec3(0.79, 1.0, 1.0), foam);
		if (finish < 1.0) {
			float glint = 1.0 - smoothstep(0.0, 0.17, abs(UV.x - (finish * 1.34 - 0.17)));
			liquid += vec3(0.68, 0.56, 0.42) * glint * exp(-5.0 * max(depth, 0.0));
		}
		liquid += vec3(0.09, 0.19, 0.24) * churn * (1.0 - smoothstep(0.0, 0.29, depth));
		fill = mix(fill, liquid, smoothstep(-pixel, pixel, depth));
	}
	// A dry shelf between two pockets has no surface to throw spray from.
	if (particles && lap > 0.0 && depth > -0.62 && depth < 0.50 && region_at(ivec2(cell.x, int(floor(surface)))) == tank) {
		fill = spray(fill, vec2(p.x, depth), lap, impact, max(0.0, room + crest), pixel);
	}
	vec3 color = mix(glass, fill, inside);
	vec2 seam = min(local, 1.0 - local);
	float grid = 1.0 - smoothstep(0.003, 0.003 + pixel, min(seam.x, seam.y));
	color = mix(color, depth > 0.0 ? vec3(0.69, 0.93, 1.0) : vec3(0.08, 0.14, 0.24), grid * 0.34);
	COLOR = vec4(color, smoothstep(0.034 - pixel * 0.5, 0.034 + pixel * 0.5, edge));
}
