uniform sampler2D fish_atlas : source_color, filter_linear, repeat_disable;
uniform vec4 fish_tint : source_color = vec4(1.0);
// Left edge, row and contiguous width in cells. Zero width means no lane.
uniform vec3 reef_lanes[20];
uniform vec3 school_lanes[20];

vec3 swim_lane(vec3 water_color, vec2 p, vec3 lane, int species, float level, float time, float lap, float pixel) {
	bool school = species == 6;
	float width = lane.z;
	vec2 local = p - lane.xy;
	if (width == 0.0 || local.x < 0.0 || local.x > width || local.y > 1.0 || local.y < -0.5) {
		return water_color;
	}
	// Lose the school first as the surface falls, then the resident reef fish.
	float fade = 1.0 - smoothstep(0.0, school ? 0.27 : 0.47, level - lane.y);
	if (fade == 0.0) {
		return water_color;
	}
	float phase = time * (school ? 1.24 : 1.0) / max(1.0, width * 0.64) + 0.18 * sin(time * 0.84);
	float kick = sin(lap * PI);
	float travel = width == 1.0 ? 0.11 : 0.5 * width - (school ? 0.34 : 0.46);
	float lift = smoothstep(0.0, 1.0, lane.y - level) * 0.23;
	if (width == 1.0 && region_at(ivec2(lane.xy) - ivec2(0, 1)) == region_at(ivec2(lane.xy))) {
		lift *= 2.5;
	}
	int count = school ? min(3, int(width)) : 1;
	for (int i = 0; i < count; i++) {
		// Each minnow turns just behind its neighbor.
		float j = float(i);
		float a = phase - 0.36 * j;
		float size = school ? 0.345 - 0.03 * j : (width == 1.0 ? 0.53 : 0.69);
		float x = local.x - 0.5 * width - travel * sin(a);
		if (abs(x) > 0.62 * size) {
			continue;
		}
		float offset = count == 2 ? (j - 0.5) * 0.19 : (i == 0 ? 0.0 : (i == 1 ? -0.14 : 0.14));
		float y = 0.60 + offset + 0.05 * sin(time * 1.73 - j * 0.5) + 0.08 * kick;
		y -= lift * (0.67 + 0.33 * sin(time * 0.89));
		float turn = tanh(5.5 * cos(a));
		vec2 q = vec2(x, local.y - y) / size;
		q.x /= (turn < 0.0 ? -1.0 : 1.0) * (0.26 + 0.74 * abs(turn));
		float beat = time * (school ? 14.0 : 9.0) - 1.62 * j + 3.0 * kick;
		q.y += 0.06 * sin(beat) * smoothstep(0.22, 0.54, -q.x) - 0.10 * q.x * cos(time * 1.73);
		vec2 uv = q / vec2(1.28, 0.64) + 0.5;
		if (uv.x > 0.0 && uv.x < 1.0 && uv.y > 0.0 && uv.y < 1.0) {
			uv.y = (uv.y + float(species)) / 7.0;
			// Smooth two-pixel minnows without sampling the neighboring frame in previews.
			vec2 dy = vec2(0.0, min(0.01, 0.25 * pixel / (size * 0.64 * 7.0)));
			vec4 fish = 0.5 * (textureLod(fish_atlas, uv - dy, 0.0) + textureLod(fish_atlas, uv + dy, 0.0));
			water_color = mix(water_color, fish.rgb * fish_tint.rgb, fish.a * fade * (1.0 - 0.06 * j));
		}
	}
	return water_color;
}

vec3 aquarium_fish(vec3 water_color, vec2 p, int tank, float time, float pixel) {
	vec3 color = swim_lane(water_color, p, school_lanes[tank], 6, levels[tank], time + 2.5, laps[tank], pixel);
	return swim_lane(color, p, reef_lanes[tank], tank % 6, levels[tank], time, laps[tank], pixel);
}
