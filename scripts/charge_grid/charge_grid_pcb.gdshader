shader_type canvas_item;
render_mode unshaded;

uniform vec2 dimensions = vec2(4.0, 3.0);
uniform vec4 tint : source_color = vec4(0.08, 0.14, 0.24, 1.0);
uniform bool neon = false;
uniform bool dark_mode = true;
uniform bool uses_glow = false;
uniform bool custom_palette = false;
uniform vec4 paper : source_color = vec4(0.06, 0.06, 0.14, 1.0);
uniform vec4 primary : source_color = vec4(0.47, 0.96, 0.84, 1.0);
uniform vec4 secondary : source_color = vec4(1.0, 0.85, 0.51, 1.0);
// 0 = hole, 1 = spent dark square, 2 = active number chip, 3 = battery terminal
uniform int cell_states[32];

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 41.7);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float sd_rounded_box(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + vec2(r);
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 dims = max(dimensions, vec2(1.0));
	int cols = int(round(dims.x));
	int rows = int(round(dims.y));
	vec2 p = UV * dims;
	vec2 local = fract(p);
	ivec2 cell = clamp(ivec2(floor(p)), ivec2(0), ivec2(cols - 1, rows - 1));
	int idx = clamp(cell.y * cols + cell.x, 0, 31);
	int state = cell_states[idx];
	float pixel = max(fwidth(p.x), 0.002);

	vec3 board_deep;
	vec3 board_mid;
	vec3 socket_well;
	vec3 socket_rim_hi;
	vec3 socket_rim_lo;
	vec3 copper_etch;
	vec3 spent_well;

	if (custom_palette) {
		if (dark_mode) {
			vec3 base = min(paper.rgb, vec3(0.22));
			board_deep = base * 0.64 + vec3(0.018, 0.026, 0.040);
			board_mid = base * 0.94 + vec3(0.028, 0.038, 0.058);
			socket_well = base * 0.42 + vec3(0.008, 0.012, 0.022);
			socket_rim_hi = mix(vec3(0.26, 0.34, 0.44), primary.rgb * 0.40, 0.45);
			socket_rim_lo = base * 0.16;
			copper_etch = mix(vec3(0.32, 0.24, 0.17), secondary.rgb * 0.34, 0.48);
			spent_well = base * 0.34 + vec3(0.006, 0.010, 0.018);
		} else {
			vec3 base = mix(paper.rgb, vec3(0.95, 0.96, 0.98), 0.25);
			board_deep = mix(base, primary.rgb, 0.10) * 0.90;
			board_mid = mix(base, vec3(1.0), 0.18);
			socket_well = mix(board_deep, primary.rgb, 0.12) * 0.88;
			socket_rim_hi = vec3(1.0);
			socket_rim_lo = mix(board_deep * 0.76, primary.rgb * 0.55, 0.24);
			copper_etch = mix(vec3(0.66, 0.53, 0.40), secondary.rgb, 0.30);
			spent_well = mix(board_deep * 0.82, primary.rgb * 0.50, 0.14);
		}
	} else if (neon) {
		board_deep = vec3(0.036, 0.072, 0.128);
		board_mid = vec3(0.058, 0.108, 0.182);
		socket_well = vec3(0.020, 0.040, 0.076);
		socket_rim_hi = vec3(0.18, 0.34, 0.44);
		socket_rim_lo = vec3(0.008, 0.018, 0.038);
		copper_etch = vec3(0.32, 0.24, 0.16);
		spent_well = vec3(0.016, 0.030, 0.058);
	} else if (dark_mode) {
		board_deep = vec3(0.056, 0.098, 0.158);
		board_mid = vec3(0.084, 0.138, 0.214);
		socket_well = vec3(0.034, 0.060, 0.102);
		socket_rim_hi = vec3(0.24, 0.34, 0.44);
		socket_rim_lo = vec3(0.014, 0.026, 0.050);
		copper_etch = vec3(0.42, 0.30, 0.19);
		spent_well = vec3(0.026, 0.048, 0.084);
	} else {
		board_deep = vec3(0.80, 0.85, 0.90);
		board_mid = vec3(0.88, 0.91, 0.95);
		socket_well = vec3(0.73, 0.79, 0.85);
		socket_rim_hi = vec3(0.98, 0.99, 1.00);
		socket_rim_lo = vec3(0.60, 0.67, 0.75);
		copper_etch = vec3(0.66, 0.51, 0.38);
		spent_well = vec3(0.70, 0.76, 0.82);
	}

	// Calm brushed metallic / fiberglass circuit-board grain.
	float radial = clamp(1.0 - length((UV - vec2(0.24, 0.18)) * vec2(1.0, 1.1)) * 0.75, 0.0, 1.0);
	float brushed = (vnoise(vec2(p.x * 2.2, p.y * 16.0)) - 0.5) * 0.018
			+ (vnoise(p * 5.0 + vec2(3.7, 9.1)) - 0.5) * 0.014;
	vec3 col = mix(board_deep, board_mid, radial * 0.75 + 0.15) + brushed;

	// Quiet etched copper rail framing the perimeter of the PCB.
	vec2 board_edge = min(UV, 1.0 - UV) * dims;
	float perim = min(board_edge.x, board_edge.y);
	float etch_line = 1.0 - smoothstep(0.0, pixel * 1.4, abs(perim - 0.055));
	col = mix(col, copper_etch, etch_line * (dark_mode ? 0.36 : 0.42));

	// Subtle grid hairline separation between PCB bays.
	vec2 seam = min(local, 1.0 - local);
	float bay_line = 1.0 - smoothstep(0.0, pixel * 1.2, min(seam.x, seam.y));
	col = mix(col, socket_rim_lo, bay_line * (dark_mode ? 0.28 : 0.22));

	// Recessed node sockets for active chips, batteries, and spent squares.
	if (state != 0) {
		float half_ext = state == 3 ? 0.435 : 0.420;
		float rad = state == 3 ? 0.155 : 0.165;
		float sock_d = sd_rounded_box(local - 0.5, vec2(half_ext), rad);
		float sock_mask = 1.0 - smoothstep(-pixel * 1.2, pixel * 1.2, sock_d);
		float rim_band = 1.0 - smoothstep(0.0, pixel * 2.4, abs(sock_d));
		float diag = dot(normalize(local - 0.5 + vec2(0.0001)), vec2(0.65, 0.76));

		vec3 well = state == 1 ? spent_well : socket_well;
		float inner_ao = smoothstep(0.0, 0.14, -sock_d);
		vec3 well_shaded = well * (0.90 + 0.10 * inner_ao) + brushed * 0.4;
		col = mix(col, well_shaded, sock_mask * 0.94);

		// Recessed inner bevel: shadowed top-left, subtle catchlight bottom-right.
		col = mix(col, socket_rim_lo, rim_band * clamp(-diag, 0.0, 1.0) * (dark_mode ? 0.72 : 0.52));
		col = mix(col, socket_rim_hi, rim_band * clamp(diag, 0.0, 1.0) * (dark_mode ? 0.36 : 0.65));

		// Subtle copper contact ring etched around active chip & battery sockets.
		if (state >= 2) {
			float etch_ring = 1.0 - smoothstep(0.0, pixel * 1.4, abs(sock_d - 0.028));
			col = mix(col, copper_etch, etch_ring * (dark_mode ? 0.42 : 0.46));
		}
	}

	// Soft vignette around board perimeter.
	float vig = smoothstep(0.0, 0.35, perim);
	col *= (dark_mode ? 0.85 : 0.93) + (dark_mode ? 0.15 : 0.07) * vig;

	// Guard against ACES bloom washout in glow-enabled modes.
	if (uses_glow) {
		col = min(col, vec3(0.58));
	}

	float outer_d = sd_rounded_box(p - dims * 0.5, dims * 0.5, 0.14);
	float alpha = 1.0 - smoothstep(-pixel * 1.1, pixel * 1.1, outer_d);

	COLOR = vec4(col, alpha);
}
