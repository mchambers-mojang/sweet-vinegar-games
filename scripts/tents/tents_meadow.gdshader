shader_type canvas_item;
render_mode unshaded;

uniform int side = 5;
uniform int grass_mask[81];
uniform int tent_mask[81];
uniform int tree_mask[81];
uniform int row_met[9];
uniform int col_met[9];
uniform bool neon = false;
uniform bool dark_mode = false;
uniform bool custom_palette = false;
uniform bool uses_glow = false;
uniform bool animate_meadow = true;
uniform vec4 paper : source_color = vec4(0.95, 0.93, 0.88, 1.0);
uniform vec4 primary : source_color = vec4(0.10, 0.25, 0.40, 1.0);
uniform vec4 secondary : source_color = vec4(0.15, 0.75, 0.65, 1.0);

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

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.56;
	for (int i = 0; i < 3; i++) {
		v += amp * vnoise(p);
		p = mat2(vec2(1.6, 1.2), vec2(-1.2, 1.6)) * p;
		amp *= 0.45;
	}
	return v;
}

float sd_rounded_box(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + vec2(r);
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	int s = max(side, 1);
	vec2 p = UV * float(s);
	vec2 local = fract(p);
	ivec2 cell = clamp(ivec2(floor(p)), ivec2(0), ivec2(s - 1));
	int idx = cell.y * s + cell.x;
	float pixel = max(fwidth(p.x), 0.002);
	float t = animate_meadow ? TIME : 0.0;

	// Gentle breeze sweeping diagonally across the sunlit woodland clearing.
	float wind = sin(p.x * 1.15 - p.y * 0.72 + t * 1.35) * 0.085
			+ cos(p.x * 2.1 + p.y * 1.4 - t * 0.95) * 0.035;
	vec2 swayed_p = p + vec2(wind, -wind * 0.35);

	// Multi-scale organic meadow patches & fine directional grass-blade weave.
	float glade = fbm(p * 0.85 + vec2(2.3, 5.7));
	float turf = fbm(swayed_p * 2.6 + vec2(9.1, 3.4));
	float blades = vnoise(vec2(swayed_p.x * 18.0 + sin(swayed_p.y * 5.0) * 0.35, swayed_p.y * 7.5));
	float fine_grain = vnoise(p * 28.0) - 0.5;

	// Soft drifting sunbeams / dappled canopy light across the meadow.
	float sun_axis = (UV.x * 0.82 + UV.y * 0.58) * 5.2 + sin(UV.y * 4.5 + t * 0.28) * 0.35;
	float sun_dapple = smoothstep(0.32, 0.88, 0.5 + 0.5 * sin(sun_axis) * 0.65 + (glade - 0.5) * 0.9);
	float top_left_sun = clamp(1.0 - length(UV - vec2(0.18, 0.14)) * 0.95, 0.0, 1.0);

	// Subtle alternating plot whisper so rows & columns scan effortlessly at 7x7 and 9x9.
	float checker = float((cell.x + cell.y) & 1);

	vec3 meadow_deep;
	vec3 meadow_mid;
	vec3 meadow_sun;
	vec3 grass_deep;
	vec3 grass_mid;
	vec3 lantern_col;
	vec3 grid_col;

	if (custom_palette) {
		float paper_lum = dot(paper.rgb, vec3(0.2126, 0.7152, 0.0722));
		bool dark_paper = paper_lum < 0.45;
		if (dark_paper) {
			vec3 base = min(paper.rgb, vec3(0.26));
			meadow_deep = base * 0.96 + vec3(0.025, 0.020, 0.035);
			meadow_mid = mix(base * 1.38 + vec3(0.04, 0.03, 0.055), secondary.rgb * 0.28, 0.28);
			meadow_sun = mix(base * 1.60 + vec3(0.06, 0.05, 0.07), mix(primary.rgb, secondary.rgb, 0.55) * 0.36, 0.32);
			grass_deep = mix(base * 0.48, secondary.rgb * 0.14, 0.30);
			grass_mid = mix(base * 0.64, secondary.rgb * 0.20, 0.35);
			lantern_col = mix(vec3(0.86, 0.66, 0.24), primary.rgb * 0.70, 0.52);
			grid_col = mix(primary.rgb, secondary.rgb, 0.45) * 0.55;
		} else {
			meadow_deep = mix(paper.rgb, secondary.rgb, 0.085);
			meadow_mid = mix(paper.rgb, vec3(0.95, 0.97, 0.90), 0.14);
			meadow_sun = min(paper.rgb + vec3(0.025, 0.025, 0.015), vec3(0.99));
			grass_deep = mix(paper.rgb, secondary.rgb, 0.28);
			grass_mid = mix(paper.rgb, secondary.rgb, 0.21);
			lantern_col = mix(vec3(0.98, 0.80, 0.36), primary.rgb, 0.20);
			grid_col = mix(primary.rgb, paper.rgb * 0.55, 0.55);
		}
	} else if (neon) {
		// Calibrated below the 0.8 ACES bloom threshold so neon stays crisp & lush without washout.
		meadow_deep = vec3(0.075, 0.195, 0.150);
		meadow_mid = vec3(0.115, 0.285, 0.210);
		meadow_sun = vec3(0.165, 0.365, 0.245);
		grass_deep = vec3(0.042, 0.120, 0.102);
		grass_mid = vec3(0.065, 0.168, 0.136);
		lantern_col = vec3(0.62, 0.44, 0.13);
		grid_col = vec3(0.26, 0.60, 0.48);
	} else if (dark_mode) {
		// Cozy sunlit twilight clearing with strong empty-vs-grass luminance separation.
		meadow_deep = vec3(0.125, 0.255, 0.170);
		meadow_mid = vec3(0.180, 0.345, 0.222);
		meadow_sun = vec3(0.252, 0.435, 0.262);
		grass_deep = vec3(0.074, 0.156, 0.124);
		grass_mid = vec3(0.100, 0.202, 0.154);
		lantern_col = vec3(0.96, 0.72, 0.28);
		grid_col = vec3(0.35, 0.58, 0.45);
	} else {
		// Sunlit woodland spring meadow: airy golden-sage glades vs rich clipped clover pads.
		meadow_deep = vec3(0.70, 0.84, 0.55);
		meadow_mid = vec3(0.79, 0.90, 0.63);
		meadow_sun = vec3(0.90, 0.96, 0.73);
		grass_deep = vec3(0.46, 0.70, 0.47);
		grass_mid = vec3(0.54, 0.76, 0.53);
		lantern_col = vec3(1.00, 0.84, 0.40);
		grid_col = vec3(0.30, 0.49, 0.29);
	}

	float meadow_mix = clamp(glade * 0.58 + turf * 0.42, 0.0, 1.0);
	vec3 col = mix(meadow_deep, meadow_mid, meadow_mix);
	col = mix(col, meadow_sun, sun_dapple * 0.42 + top_left_sun * 0.16);
	col += (blades - 0.5) * (dark_mode ? 0.042 : 0.055);
	col += fine_grain * 0.018;
	col *= 1.0 - checker * (dark_mode ? 0.045 : 0.032);

	// Marked Grass cells render as a soft inset clover patch with unmistakable tonal contrast.
	if (grass_mask[idx] != 0) {
		float box_d = sd_rounded_box(local - 0.5, vec2(0.43), 0.17);
		float pad_mask = 1.0 - smoothstep(-pixel * 1.4, pixel * 1.4, box_d);
		vec3 patch_col = mix(grass_deep, grass_mid, 0.35 + 0.55 * turf);
		patch_col += (blades - 0.5) * 0.032;
		// Subtle recessed top edge shadow + bright bottom edge lip for tactile tile feel.
		float lip = smoothstep(0.0, 0.11, -box_d);
		patch_col *= 0.93 + 0.07 * lip;
		col = mix(col, patch_col, pad_mask * 0.92);
	}

	// Soft pine canopy ground-shadow under tree cells (and slight bottom-right overhang).
	float tree_shade = 0.0;
	for (int dy = -1; dy <= 0; dy++) {
		for (int dx = -1; dx <= 0; dx++) {
			ivec2 nc = cell + ivec2(dx, dy);
			if (nc.x >= 0 && nc.y >= 0 && nc.x < s && nc.y < s) {
				if (tree_mask[nc.y * s + nc.x] != 0) {
					vec2 d_tree = p - (vec2(nc) + vec2(0.55, 0.67));
					d_tree.y *= 1.45;
					float sh = exp(-dot(d_tree, d_tree) * 6.5);
					tree_shade = max(tree_shade, sh);
				}
			}
		}
	}
	col *= 1.0 - tree_shade * (dark_mode ? 0.28 : 0.18);

	// Seamless warm campfire / lantern light spilling softly onto the meadow around tents.
	float lantern_pool = 0.0;
	float flicker = animate_meadow ? (0.94 + 0.06 * sin(t * 3.1 + p.x * 2.3 - p.y * 1.9)) : 1.0;
	for (int dy = -1; dy <= 1; dy++) {
		for (int dx = -1; dx <= 1; dx++) {
			ivec2 nc = cell + ivec2(dx, dy);
			if (nc.x >= 0 && nc.y >= 0 && nc.x < s && nc.y < s) {
				if (tent_mask[nc.y * s + nc.x] != 0) {
					vec2 d_tent = p - (vec2(nc) + vec2(0.50, 0.62));
					float glow = exp(-dot(d_tent, d_tent) * 3.4);
					lantern_pool = max(lantern_pool, glow);
				}
			}
		}
	}
	if (lantern_pool > 0.005) {
		float pool_strength = custom_palette ? (dark_mode ? 0.28 : 0.24) : (uses_glow ? 0.36 : (dark_mode ? 0.42 : 0.38));
		col = mix(col, lantern_col, clamp(lantern_pool * pool_strength * flicker, 0.0, 0.58));
	}

	// Crisp, delicate meadow plot grid lines for instant row/column counting.
	vec2 seam = min(local, 1.0 - local);
	float grid = 1.0 - smoothstep(0.005, 0.005 + pixel * 1.25, min(seam.x, seam.y));
	float grid_alpha = custom_palette ? 0.24 : (neon ? 0.30 : (dark_mode ? 0.28 : 0.26));
	col = mix(col, grid_col, grid * grid_alpha);

	// Subtle satisfied-line accent rail tucked cleanly inside the left/top meadow edge.
	vec3 met_rail_col = custom_palette ? secondary.rgb : (neon ? vec3(0.28, 0.62, 0.46) : (dark_mode ? vec3(0.32, 0.78, 0.52) : vec3(0.11, 0.47, 0.27)));
	if (cell.x == 0 && cell.y < 9 && row_met[cell.y] != 0) {
		float rail = (1.0 - smoothstep(0.035, 0.055 + pixel, local.x))
				* smoothstep(0.14, 0.20, local.y) * (1.0 - smoothstep(0.80, 0.86, local.y));
		col = mix(col, met_rail_col, rail * (dark_mode ? 0.75 : 0.68));
	}
	if (cell.y == 0 && cell.x < 9 && col_met[cell.x] != 0) {
		float rail = (1.0 - smoothstep(0.035, 0.055 + pixel, local.y))
				* smoothstep(0.14, 0.20, local.x) * (1.0 - smoothstep(0.80, 0.86, local.x));
		col = mix(col, met_rail_col, rail * (dark_mode ? 0.75 : 0.68));
	}

	// Soft edge vignette framing the meadow inside the board tray.
	vec2 board_edge = min(UV, 1.0 - UV) * float(s);
	float outer_vig = smoothstep(0.0, 0.22, min(board_edge.x, board_edge.y));
	col *= (dark_mode ? 0.86 : 0.92) + (dark_mode ? 0.14 : 0.08) * outer_vig;

	// Guard against HDR ACES bloom clipping when WorldEnvironment glow is active.
	if (uses_glow) {
		col = min(col, vec3(0.64));
	}

	// Smoothly round the meadow quad corners so they sit flush inside the GlassBoard tray frame.
	float uv_px = max(fwidth(UV.x), 0.0015);
	float outer_d = sd_rounded_box(UV - 0.5, vec2(0.5), 0.034);
	float alpha = 1.0 - smoothstep(-uv_px, uv_px, outer_d);

	COLOR = vec4(col, alpha);
}
