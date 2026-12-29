shader_type canvas_item;
render_mode unshaded;

uniform int side;
// Nearest visible bulb along each axis, in squares. -1 is stone, 0 a bulb,
// and a distance >= side means no light on that axis.
uniform vec2 rays[169]; // AkariBoard.MAX_SIDE squared
uniform vec2 previous_rays[169];
uniform float retract;
uniform vec2 source;
uniform float pulse;
uniform float sunset = 1.0;
uniform bool neon;
uniform bool custom_palette;
uniform vec4 paper : source_color;

float beam(float offset, float distance_to_bulb, float pixel) {
	float core = 1.0 - smoothstep(0.006, 0.006 + pixel, offset);
	float band = 1.0 - smoothstep(0.0, 0.5, offset);
	return 0.34 * core + band * (0.78 - 0.04 * distance_to_bulb);
}

void fragment() {
	vec2 p = UV * float(side);
	ivec2 cell = min(ivec2(floor(p)), ivec2(side - 1));
	vec2 rays_here = rays[cell.y * side + cell.x];
	float nearest = min(rays_here.x, rays_here.y);
	// Only squares losing their last light participate in the retreat.
	float retreat = 0.0;
	if (retract > 0.0 && nearest >= float(side)) {
		vec2 prior = previous_rays[cell.y * side + cell.x];
		if (min(prior.x, prior.y) < float(side)) {
			rays_here = prior;
			nearest = min(prior.x, prior.y);
			retreat = length(p - source - 0.5) - retract;
			if (retreat >= 0.0) {
				nearest = float(side);
			}
		}
	}
	vec2 local = fract(p) - 0.5;
	vec2 offset = abs(local);
	float pixel = fwidth(p.x);
	float radius = nearest < 0.0 ? 0.12 : 0.08;
	vec2 corner = offset - (0.49 - radius);
	float edge = radius - length(max(corner, 0.0)) - min(max(corner.x, corner.y), 0.0);
	float slope = clamp(0.5 + dot(local, vec2(0.35, 0.9)), 0.0, 1.0);
	vec3 color;
	if (nearest < 0.0 || nearest >= float(side)) {
		vec3 stone = mix(vec3(0.16, 0.13, 0.22), vec3(0.05, 0.04, 0.13), slope);
		if (custom_palette) {
			stone = paper.rgb * (1.12 - 0.24 * slope);
		}
		vec3 dusk = mix(vec3(0.28, 0.32, 0.48), vec3(0.17, 0.2, 0.33), slope);
		color = nearest < 0.0 ? stone : dusk;
		float rim = 1.0 - smoothstep(0.002, pixel + 0.003, abs(edge - 0.06));
		color += vec3(0.13, 0.12, 0.14) * rim * (1.0 - slope);
	} else {
		color = mix(vec3(1.0, 0.74, 0.29), vec3(0.91, 0.42, 0.13), slope);
		color = mix(color, vec3(0.47, 0.13, 0.21), min(0.56, nearest * 0.122));
		float horizontal = rays_here.x < float(side) ? beam(offset.y, rays_here.x, pixel) : 0.0;
		float vertical = rays_here.y < float(side) ? beam(offset.x, rays_here.y, pixel) : 0.0;
		vec3 light = vec3(1.0, 0.96, 0.69);
		color = mix(color, light, clamp(max(horizontal, vertical), 0.0, 1.0));
		if (max(rays_here.x, rays_here.y) < float(side)) {
			float glow = 1.0 - smoothstep(0.0, nearest == 0.0 ? 0.72 : 0.44, length(local));
			color = mix(color, vec3(1.0, 1.0, 0.93), glow);
			float star = length(offset) + 4.0 * min(offset.x, offset.y);
			color += vec3(0.29, 0.37, 0.54) * (1.0 - smoothstep(0.02, 0.17, star));
		}
		float rim = 1.0 - smoothstep(0.002, 0.003 + pixel, abs(edge - 0.033));
		color = mix(color, vec3(1.0, 0.96, 0.82), 0.55 * rim);
		if (retreat < 0.0) {
			color += vec3(0.34, 0.28, 0.15) * smoothstep(-0.32, 0.0, retreat);
		}
		// Sweep only along unobstructed rays of the newly placed bulb.
		vec2 delta = abs(vec2(cell) - source);
		if (pulse > 0.0 && ((delta.y == 0.0 && delta.x == rays_here.x) ||
				(delta.x == 0.0 && delta.y == rays_here.y))) {
			float wave = abs(length(p - source - 0.5) - (1.0 - pulse) * float(side));
			color += vec3(0.32, 0.26, 0.19) * (1.0 - smoothstep(0.0, 0.7, wave));
		}
		if (sunset < 1.0) {
			float arrival = 0.09 * min(3.0, nearest);
			float warmth = sin(PI * clamp((sunset - arrival) / (1.0 - arrival), 0.0, 1.0));
			color = mix(color, vec3(1.25, 0.88, 0.32), warmth * 0.54);
			color += vec3(0.46, 0.31, 0.09) * warmth * (1.0 - smoothstep(0.1, 0.63, length(local)));
		}
	}
	if (neon && !(custom_palette && nearest < 0.0)) {
		color *= nearest > 0.0 && nearest < float(side) ? vec3(0.73, 0.67, 0.54) : vec3(0.76);
	}
	COLOR = vec4(color, smoothstep(-pixel * 0.5, pixel * 0.5, edge));
}
