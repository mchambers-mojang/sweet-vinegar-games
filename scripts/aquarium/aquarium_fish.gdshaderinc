uniform sampler2D fish_atlas : source_color, filter_linear, repeat_disable;
uniform vec4 fish_tint : source_color = vec4(1.0);
// Left edge, row, contiguous width in cells, and species (0-5 reef fish, 6 minnow school).
// Zero width means no lane.
uniform vec4 swim_lanes_a[20];
uniform vec4 swim_lanes_b[20];

vec3 swim_lane(vec3 water_color, vec2 p, vec3 lane, int species, int tank, float time, float pixel) {
	bool school = species == 6;
	float width = lane.z;
	vec2 local = p - lane.xy;
	if (width == 0.0 || local.x < 0.0 || local.x > width || local.y > 1.0 || local.y < -0.5) {
		return water_color;
	}
	float level = levels[tank];
	// Lose the school first as the surface falls, then the resident reef fish.
	float fade = 1.0 - smoothstep(0.0, school ? 0.27 : 0.47, level - lane.y);
	if (fade == 0.0) {
		return water_color;
	}
	float speed = (school ? 1.24 : 1.0) / max(1.0, width * 0.64);
	float phase = time * speed + 0.18 * sin(time * 0.84);
	float travel = width == 1.0 ? 0.11 : 0.5 * width - (school ? 0.34 : 0.46);
	float dart = 0.0;
	float kick = 0.0;
	float lap = laps[tank];
	if (school && lap > 0.0 && tap_rows[tank] >= 0.0) {
		// Sample the school at impact, so crossing the tap mid-dart never flips its heading.
		float start = time - 0.60 * lap;
		float lag = width == 2.0 ? 0.18 : 0.36;
		float center = lane.x + width * 0.5 + travel * sin(start * speed + 0.18 * sin(start * 0.84) - lag);
		vec2 away = vec2(center - impacts[tank].x, lane.y + 0.60 - tap_rows[tank]);
		float nearby = 1.0 - smoothstep(0.65, 2.15, length(away));
		kick = nearby * smoothstep(0.0, 0.21, lap) * (1.0 - smoothstep(0.21, 1.0, lap));
		float direction = abs(away.x) < 0.12 ? (center < lane.x + width * 0.5 ? 1.0 : -1.0) : sign(away.x);
		dart = direction * kick;
	}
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
		float swim = travel * sin(a);
		if (kick > 0.0) {
			float room = travel - sign(dart) * swim;
			swim += dart * min(0.77, room * 0.68);
		}
		float x = local.x - 0.5 * width - swim;
		if (abs(x) > 0.62 * size) {
			continue;
		}
		float offset = count == 2 ? (j - 0.5) * 0.19 : (i == 0 ? 0.0 : (i == 1 ? -0.14 : 0.14));
		float y = 0.60 + offset + 0.05 * sin(time * 1.73 - j * 0.5) + 0.045 * kick;
		y -= lift * (0.67 + 0.33 * sin(time * 0.89));
		float turn = tanh(5.5 * cos(a));
		turn = mix(turn, sign(dart), smoothstep(0.0, 0.55, kick) * (1.0 - smoothstep(0.23, 0.46, lap)));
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
	vec4 a = swim_lanes_a[tank];
	vec4 b = swim_lanes_b[tank];
	vec3 color = swim_lane(water_color, p, b.xyz, int(round(b.w)), tank, time + 2.5, pixel);
	return swim_lane(color, p, a.xyz, int(round(a.w)), tank, time, pixel);
}
