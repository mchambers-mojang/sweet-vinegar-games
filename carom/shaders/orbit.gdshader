shader_type canvas_item;
render_mode unshaded;

// Keep the sky still when the camera banks or zooms on a goal.
vec2 scatter(vec2 cell) {
	vec3 h = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yzx + 33.33);
	return fract((h.xx + h.yz) * h.zy);
}

vec3 planet(vec3 sky, vec2 p, vec3 tint) {
	p = mat2(vec2(0.92, 0.4), vec2(-0.4, 0.92)) * p;
	float d = length(p);
	float edge = fwidth(d);
	float ring = abs(length(p * vec2(1.0, 4.4)) - 1.46);
	float feather = 0.5 * fwidth(ring);
	vec3 body = vec3(0.04, 0.045, 0.14);
	float sun = smoothstep(-0.4, 1.0, -p.x * 0.3 - p.y);
	body += tint * (0.11 + 0.42 * sun + 0.09 * smoothstep(-0.45, -0.4, -p.y));
	body += tint * (0.1 + sun) * smoothstep(0.9, 1.0, d);
	sky += tint * 0.14 * (1.0 - smoothstep(0.9, 1.8, d));
	sky = mix(body, sky, smoothstep(1.0 - edge, 1.0 + edge, d));
	if (p.y > 0.0 || d > 1.0) {
		sky += tint * (0.33 * (1.0 - smoothstep(0.16 - feather, 0.16 + feather, ring))
				+ 0.45 * (1.0 - smoothstep(0.03 - feather, 0.03 + feather, abs(ring - 0.24))));
	}
	return sky;
}

void fragment() {
	vec2 p = (UV - 0.5) * vec2(SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x, 1.0);
	vec3 sky = mix(vec3(0.16, 0.045, 0.19), vec3(0.025, 0.07, 0.19), UV.y);
	sky *= 0.55 + 0.45 * smoothstep(0.0, 0.5, abs(p.y));
	sky += vec3(0.055, 0.09, 0.22) * (1.0 - smoothstep(0.01, 0.32, abs(p.y + p.x * 0.72)));
	vec2 cell = p * 36.0;
	vec2 rand = scatter(floor(cell));
	vec2 offset = abs(fract(cell) - 0.16 - rand * 0.68);
	float star = length(offset);
	float light = 0.45 * (1.0 - smoothstep(0.0, 0.07, star));
	if (rand.x > 0.94) {
		light += 0.58 * (1.0 - smoothstep(0.0, 0.22, star + 5.0 * min(offset.x, offset.y)));
	}
	sky += vec3(0.78, 0.87, 1.0) * light * rand.y;
	sky = planet(sky, (p - vec2(0.244, -0.24)) / 0.068, vec3(0.66, 0.22, 0.48));
	sky = planet(sky, (p - vec2(-0.25, 0.27)) / 0.078, vec3(0.18, 0.32, 0.8));
	COLOR = vec4(sky, 1.0);
}
