shader_type canvas_item;
render_mode unshaded;

uniform int side = 4;
uniform int cage_ids[49];
uniform int cage_colors[49];
uniform int cage_states[49];
uniform vec4 cage_tints[4] : source_color;
uniform vec4 satisfied_tint : source_color = vec4(0.32, 0.88, 0.72, 1.0);
uniform vec4 error_tint : source_color = vec4(0.95, 0.28, 0.38, 1.0);
uniform vec4 wall_color : source_color = vec4(0.08, 0.12, 0.22, 1.0);
uniform bool neon = false;
uniform bool dark_mode = true;
uniform bool uses_glow = false;
uniform bool custom_palette = false;
uniform vec4 paper : source_color = vec4(0.08, 0.10, 0.18, 1.0);
uniform vec4 primary : source_color = vec4(0.0, 1.0, 1.0, 1.0);
uniform vec4 secondary : source_color = vec4(1.0, 0.2, 0.9, 1.0);

int region_at(ivec2 cell) {
	if (cell.x < 0 || cell.y < 0 || cell.x >= side || cell.y >= side) {
		return -1;
	}
	int idx = clamp(cell.y * side + cell.x, 0, 48);
	return cage_ids[idx];
}

#include "res://shaders/glass_edge.gdshaderinc"

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 45.32);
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
	int s = max(side, 1);
	vec2 p = UV * float(s);
	ivec2 cell = clamp(ivec2(floor(p)), ivec2(0), ivec2(s - 1));
	vec2 local = fract(p);
	int idx = clamp(cell.y * s + cell.x, 0, 48);
	int region = cage_ids[idx];
	int color_idx = clamp(cage_colors[idx], 0, 3);
	int state = cage_states[idx];
	float pixel = max(fwidth(p.x), 0.002);

	// Continuous frosted stained-glass pane per cage with rounded outer corners and L-fillets.
	float edge = glass_edge(cell, region, local, 0.135, 0.048);

	// Base frosted glass tint from graph-colored cage palette.
	vec3 tint = cage_tints[color_idx].rgb;
	float board_slope = dot(UV, vec2(0.30, 0.70));
	float cell_slope = dot(local, vec2(0.28, 0.72));

	// Subtle frosted glass micro-grain (two octaves) so panes feel tactile without hurting legibility.
	float frost_fine = vnoise(p * 26.0 + vec2(3.7, 8.1)) - 0.5;
	float frost_soft = vnoise(p * 9.5 + vec2(11.3, 2.9)) - 0.5;
	float frost = frost_fine * 0.65 + frost_soft * 0.35;

	// Diagonal studio glass sheen spanning cleanly across the stained-glass tray.
	float stripe = fract((p.x + 0.56 * p.y) * 0.235);
	float shine = smoothstep(0.10, 0.36, stripe) * (1.0 - smoothstep(0.36, 0.40, stripe));
	shine += 0.55 * smoothstep(0.42, 0.48, stripe) * (1.0 - smoothstep(0.48, 0.51, stripe));

	vec3 col = tint;
	if (dark_mode) {
		col = mix(tint * 1.12 + vec3(0.014, 0.018, 0.028), tint * 0.84, board_slope * 0.62 + cell_slope * 0.24);
		col += vec3(frost * 0.016);
		col += (uses_glow ? vec3(0.024, 0.032, 0.044) : vec3(0.036, 0.046, 0.062)) * shine;
	} else {
		col = mix(min(tint + vec3(0.024), vec3(0.99)), tint * 0.945, board_slope * 0.55 + cell_slope * 0.22);
		col += vec3(frost * 0.013);
		col = mix(col, vec3(1.0), shine * 0.095);
	}

	// Calm satisfied-cage luster & soft inner glass sheen.
	if (state == 1) {
		vec3 sat = satisfied_tint.rgb;
		float sat_wash = dark_mode ? (uses_glow ? 0.052 : 0.13) : 0.12;
		col = mix(col, sat, sat_wash);
		col = mix(col, dark_mode ? min(sat * 0.9, vec3(0.46)) : vec3(1.0), shine * (dark_mode ? (uses_glow ? 0.04 : 0.08) : 0.11));
	} else if (state == 2) {
		float err_wash = dark_mode ? (uses_glow ? 0.10 : 0.17) : 0.13;
		col = mix(col, error_tint.rgb, err_wash);
	}

	// Directional stained-glass bevel around each cage pane (top-left catch light, bottom-right depth).
	float channel = max(0.030, pixel * 1.35);
	bool wall_top = region_at(cell + ivec2(0, -1)) != region;
	bool wall_left = region_at(cell + ivec2(-1, 0)) != region;
	bool wall_bot = region_at(cell + ivec2(0, 1)) != region;
	bool wall_right = region_at(cell + ivec2(1, 0)) != region;

	float bevel_width = max(0.032, pixel * 2.2);
	float top_left_catch = 0.0;
	if (wall_top) {
		top_left_catch = max(top_left_catch, 1.0 - smoothstep(channel, channel + bevel_width * 1.4, local.y));
	}
	if (wall_left) {
		top_left_catch = max(top_left_catch, 1.0 - smoothstep(channel, channel + bevel_width * 1.4, local.x));
	}
	float bot_right_shade = 0.0;
	if (wall_bot) {
		bot_right_shade = max(bot_right_shade, 1.0 - smoothstep(channel, channel + bevel_width * 1.5, 1.0 - local.y));
	}
	if (wall_right) {
		bot_right_shade = max(bot_right_shade, 1.0 - smoothstep(channel, channel + bevel_width * 1.5, 1.0 - local.x));
	}

	float bevel_ring = 1.0 - smoothstep(0.0, max(0.015, pixel * 1.35), abs(edge - channel - 0.022));
	float inner_ao = smoothstep(channel, channel + 0.11, edge);

	if (dark_mode) {
		col *= 0.84 + 0.16 * inner_ao;
		vec3 rim_hi = custom_palette ? mix(vec3(0.75), primary.rgb, 0.35) : vec3(0.78, 0.90, 1.0);
		if (state == 1) {
			rim_hi = mix(rim_hi, satisfied_tint.rgb, 0.72);
		} else if (state == 2) {
			rim_hi = mix(rim_hi, error_tint.rgb, 0.72);
		}
		float hi_amt = (uses_glow ? 0.085 : 0.22) * top_left_catch + (state == 1 ? (uses_glow ? 0.18 : 0.34) : (uses_glow ? 0.10 : 0.16)) * bevel_ring;
		col = mix(col, rim_hi, clamp(hi_amt, 0.0, uses_glow ? 0.28 : 0.45));
		col *= 1.0 - bot_right_shade * 0.18;
	} else {
		col *= 0.91 + 0.09 * inner_ao;
		vec3 rim_hi = vec3(1.0);
		if (state == 1) {
			col = mix(col, satisfied_tint.rgb, bevel_ring * 0.42);
		} else if (state == 2) {
			col = mix(col, error_tint.rgb, bevel_ring * 0.42);
		}
		col = mix(col, rim_hi, clamp(top_left_catch * 0.46 + bevel_ring * 0.28, 0.0, 0.58));
		col *= 1.0 - bot_right_shade * 0.09;
	}

	// Fine etched internal seams between cells inside the same cage.
	vec2 seam = min(local, 1.0 - local);
	float seam_line = 1.0 - smoothstep(0.004, 0.004 + pixel * 1.15, min(seam.x, seam.y));
	float inside_pane = smoothstep(channel + 0.035, channel + 0.075, edge);
	vec3 seam_col = dark_mode ? vec3(0.72, 0.84, 0.98) : vec3(0.14, 0.20, 0.34);
	col = mix(col, seam_col, seam_line * inside_pane * (dark_mode ? 0.16 : 0.18));

	// Recessed stained-glass leading channel along cage boundaries.
	float pane_mask = smoothstep(channel - pixel * 0.55, channel + pixel * 0.55, edge);
	vec3 lead_col = wall_color.rgb;
	col = mix(lead_col, col, pane_mask);

	// Keep glow-enabled modes safely below WorldEnvironment's 0.8 HDR bloom threshold.
	if (uses_glow) {
		col = min(col, vec3(0.42));
	}

	float uv_px = max(fwidth(UV.x), 0.0015);
	float outer_d = sd_rounded_box(UV - 0.5, vec2(0.5), 0.026);
	float alpha = 1.0 - smoothstep(-uv_px, uv_px, outer_d);

	COLOR = vec4(col, alpha);
}
