shader_type canvas_item;
render_mode unshaded;

uniform vec2 dimensions = vec2(4.0, 4.0);
uniform vec4 tint : source_color = vec4(0.26, 0.14, 0.25, 1.0);
uniform bool neon = false;
uniform bool dark_mode = true;
uniform bool uses_glow = false;
uniform bool custom_palette = false;
uniform vec4 paper : source_color = vec4(0.06, 0.06, 0.14, 1.0);
uniform vec4 primary : source_color = vec4(0.0, 1.0, 1.0, 1.0);
uniform vec4 secondary : source_color = vec4(1.0, 0.2, 0.9, 1.0);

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
	vec2 dims = max(dimensions, vec2(1.0));
	vec2 p = UV * dims;
	vec2 local = fract(p);
	vec2 centered = local - 0.5;
	ivec2 cell = ivec2(floor(p));
	float pixel = max(fwidth(p.x), 0.002);

	// Smoothly rounded outer observatory plate matching GlassBoard's tray radius.
	float uv_px = max(fwidth(UV.x), 0.0015);
	float outer_d = sd_rounded_box(UV - 0.5, vec2(0.5), 0.032);
	float alpha = 1.0 - smoothstep(-uv_px, uv_px, outer_d);

	// Board-wide top-left celestial observatory dome lighting + subtle mineral grain.
	float dome_light = clamp(1.0 - length((UV - vec2(0.24, 0.16)) * vec2(0.95, 1.08)) * 0.85, 0.0, 1.0);
	float grain = (vnoise(p * 18.0) - 0.5) * 0.018 + (hash21(floor(p * 64.0)) - 0.5) * 0.008;
	float checker = float((cell.x + cell.y) & 1);

	// Recessed rounded-square tile pocket with a carved circular medallion dish inside.
	float pocket_d = sd_rounded_box(centered, vec2(0.432), 0.175);
	float in_pocket = 1.0 - smoothstep(-pixel * 1.1, pixel * 1.1, pocket_d);
	float dish_r = length(centered);
	float dish_mask = 1.0 - smoothstep(0.325, 0.385, dish_r);

	// Directional light from top-left (-0.58, -0.81): concave pockets shadow on
	// their top-left inner wall and catch warm light along their bottom-right lip.
	vec2 light_dir = normalize(vec2(-0.58, -0.81));
	float pocket_d_shifted = sd_rounded_box(centered - light_dir * 0.036, vec2(0.432), 0.175);
	float inner_shadow = in_pocket * smoothstep(-0.07, 0.025, pocket_d_shifted);
	float pocket_d_opp = sd_rounded_box(centered + light_dir * 0.028, vec2(0.432), 0.175);
	float inner_catchlight = in_pocket * smoothstep(-0.042, 0.018, pocket_d_opp) * (1.0 - inner_shadow);

	// Delicate engraved brass astrolabe ring inside the recessed dish + diagonal compass hairlines.
	float dish_ring = (1.0 - smoothstep(0.005, 0.005 + pixel * 1.35, abs(dish_r - 0.358))) * in_pocket;
	float diag_align = abs(abs(centered.x) - abs(centered.y));
	float diag_tick = (1.0 - smoothstep(0.008, 0.008 + pixel * 1.2, diag_align))
			* smoothstep(0.352, 0.365, dish_r) * (1.0 - smoothstep(0.405, 0.422, dish_r)) * in_pocket;

	// Crisp mortar groove along the cell seam + subtle chamfer sheen on the raised divider rim.
	vec2 seam = min(local, 1.0 - local);
	float seam_line = 1.0 - smoothstep(0.006, 0.006 + pixel * 1.3, min(seam.x, seam.y));
	float rim_bevel = (1.0 - in_pocket) * (1.0 - smoothstep(0.0, 0.055, pocket_d));
	float rim_slope = clamp(0.5 - dot(centered, light_dir), 0.0, 1.0);

	// Palette-calibrated obsidian / alabaster-slate observatory tones.
	vec3 frame_col;
	vec3 pocket_col;
	vec3 dish_col;
	vec3 shadow_col;
	vec3 catchlight_col;
	vec3 brass_etch_col;
	vec3 seam_col;

	if (custom_palette) {
		float paper_lum = dot(paper.rgb, vec3(0.2126, 0.7152, 0.0722));
		if (dark_mode || paper_lum < 0.45) {
			vec3 base = clamp(paper.rgb, vec3(0.025), vec3(0.24));
			frame_col = base * 1.48 + mix(primary.rgb, secondary.rgb, 0.35) * 0.06 + vec3(0.020, 0.018, 0.032);
			pocket_col = base * 0.88 + vec3(0.012, 0.010, 0.022);
			dish_col = base * 0.68 + vec3(0.008, 0.008, 0.016);
			shadow_col = base * 0.30;
			catchlight_col = mix(frame_col * 1.45, primary.rgb * 0.42, 0.48);
			brass_etch_col = mix(primary.rgb, secondary.rgb, 0.30) * 0.44;
			seam_col = base * 0.35;
		} else {
			vec3 base = clamp(paper.rgb, vec3(0.70), vec3(0.99));
			frame_col = mix(base, vec3(0.89, 0.88, 0.86), 0.25);
			pocket_col = mix(base * 0.90, primary.rgb * 0.14 + base * 0.78, 0.28);
			dish_col = pocket_col * 0.955;
			shadow_col = mix(pocket_col * 0.74, primary.rgb * 0.40, 0.22);
			catchlight_col = min(base + vec3(0.06), vec3(0.99));
			brass_etch_col = mix(primary.rgb, vec3(0.45, 0.38, 0.30), 0.45);
			seam_col = mix(base * 0.70, primary.rgb * 0.48, 0.30);
		}
	} else if (neon) {
		// Deep midnight obsidian-indigo with subtle antique brass & celestial violet rim whispers.
		frame_col = vec3(0.076, 0.070, 0.156);
		pocket_col = vec3(0.042, 0.040, 0.098);
		dish_col = vec3(0.030, 0.030, 0.076);
		shadow_col = vec3(0.010, 0.009, 0.030);
		catchlight_col = vec3(0.250, 0.205, 0.310);
		brass_etch_col = vec3(0.420, 0.340, 0.205);
		seam_col = vec3(0.016, 0.014, 0.042);
	} else if (dark_mode) {
		// Velvet midnight-slate obsidian with warm brushed brass observatory engraving.
		frame_col = vec3(0.128, 0.132, 0.196);
		pocket_col = vec3(0.076, 0.080, 0.130);
		dish_col = vec3(0.056, 0.060, 0.102);
		shadow_col = vec3(0.026, 0.028, 0.056);
		catchlight_col = vec3(0.310, 0.285, 0.275);
		brass_etch_col = vec3(0.460, 0.385, 0.255);
		seam_col = vec3(0.036, 0.038, 0.070);
	} else {
		// Warm alabaster-slate observatory stone with sculpted concave pockets and burnished bronze seams.
		frame_col = vec3(0.885, 0.870, 0.840);
		pocket_col = vec3(0.808, 0.796, 0.774);
		dish_col = vec3(0.768, 0.758, 0.740);
		shadow_col = vec3(0.605, 0.592, 0.578);
		catchlight_col = vec3(0.968, 0.958, 0.935);
		brass_etch_col = vec3(0.555, 0.465, 0.345);
		seam_col = vec3(0.635, 0.618, 0.592);
	}

	// Compose raised stone frame -> recessed pocket -> circular dish.
	vec3 col = frame_col;
	col = mix(col, pocket_col, in_pocket);
	col = mix(col, dish_col, dish_mask * 0.82 * in_pocket);

	// Board-wide dome lighting, delicate checker rhythm, and mineral texture.
	col *= (dark_mode ? 0.92 : 0.95) + (dark_mode ? 0.16 : 0.08) * dome_light;
	col *= 1.0 - checker * (dark_mode ? 0.045 : 0.026);
	col += grain;

	// Apply concave pocket inner shadow & grazing catchlight.
	col = mix(col, shadow_col, inner_shadow * (dark_mode ? 0.72 : 0.52));
	col = mix(col, catchlight_col, inner_catchlight * (dark_mode ? 0.42 : 0.58));

	// Apply subtle raised-rim directional sheen and crisp seam groove.
	col = mix(col, catchlight_col, rim_bevel * rim_slope * (dark_mode ? 0.28 : 0.36));
	col = mix(col, seam_col, seam_line * (dark_mode ? 0.70 : 0.55));

	// Etch delicate brass astrolabe ring + 4 diagonal compass ticks inside each pocket.
	float etch = max(dish_ring * 0.46, diag_tick * 0.55);
	col = mix(col, brass_etch_col, etch * (dark_mode ? 0.62 : 0.44));

	// Faint static celestial dust flecks on dark obsidian plates (zero idle redraws).
	if (dark_mode && !custom_palette) {
		vec2 star_cell = floor(p * 11.0);
		float s_rnd = hash21(star_cell + vec2(3.7, 9.2));
		if (s_rnd > 0.975) {
			vec2 s_pos = fract(p * 11.0) - vec2(hash21(star_cell + 1.3), hash21(star_cell + 7.1));
			float speck = exp(-dot(s_pos, s_pos) * 90.0);
			col += brass_etch_col * speck * 0.16 * in_pocket;
		}
	}

	// Soft outer edge vignette anchoring the observatory tablet inside its brass bezel.
	vec2 edge_uv = min(UV, 1.0 - UV) * dims;
	float edge_ao = smoothstep(0.0, 0.20, min(edge_uv.x, edge_uv.y));
	col *= (dark_mode ? 0.85 : 0.92) + (dark_mode ? 0.15 : 0.08) * edge_ao;

	// Stay strictly below WorldEnvironment's 0.8 ACES HDR bloom threshold.
	if (uses_glow) {
		col = min(col, vec3(0.58));
	}

	COLOR = vec4(col, alpha);
}
