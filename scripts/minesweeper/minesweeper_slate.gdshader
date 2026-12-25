shader_type canvas_item;
render_mode unshaded;

uniform vec2 dimensions = vec2(9.0, 9.0);
uniform vec4 tint : source_color = vec4(0.08, 0.14, 0.24, 1.0);
uniform bool neon = false;
uniform bool dark_mode = true;
uniform bool uses_glow = false;
uniform bool custom_palette = false;
uniform int side = 9;
uniform int revealed_mask[144];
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
	int s = clamp(side, 1, 12);
	vec2 p = UV * float(s);
	vec2 local = fract(p);
	ivec2 cell = clamp(ivec2(floor(p)), ivec2(0), ivec2(s - 1));
	int idx = cell.y * s + cell.x;
	float cell_px = max(fwidth(p.x), 0.002);
	float uv_px = max(fwidth(UV.x), 0.0015);

	// Subtle matte stone/ceramic mineral texture (completely static — zero idle redraws).
	float broad_stone = vnoise(UV * 7.5 + vec2(1.9, 3.7)) - 0.5;
	float fine_tooth = vnoise(UV * 46.0 + vec2(9.2, 5.1)) - 0.5;
	float micro_speck = hash21(floor(UV * 190.0)) - 0.5;
	float studio_light = clamp(1.0 - length((UV - vec2(0.24, 0.16)) * vec2(0.95, 1.08)) * 0.68, 0.0, 1.0);
	float checker = float((cell.x + cell.y) & 1);

	vec3 tray_col;
	vec3 mortar_col;
	vec3 pocket_col;
	vec3 pocket_shadow;
	vec3 pocket_lip;
	vec3 rim_sheen;
	vec3 explode_tint;

	if (custom_palette) {
		if (dark_mode) {
			vec3 base = min(paper.rgb, vec3(0.22));
			tray_col = base * 0.85 + vec3(0.015, 0.018, 0.028);
			mortar_col = base * 0.42;
			pocket_col = base * 0.58 + vec3(0.008, 0.010, 0.018);
			pocket_shadow = base * 0.24;
			pocket_lip = mix(base * 1.45, primary.rgb * 0.28, 0.35);
			rim_sheen = mix(primary.rgb, secondary.rgb, 0.35) * 0.34;
			explode_tint = vec3(0.28, 0.07, 0.10);
		} else {
			vec3 base = clamp(paper.rgb, vec3(0.75), vec3(0.99));
			tray_col = mix(base, primary.rgb, 0.10);
			mortar_col = mix(base * 0.82, primary.rgb, 0.14);
			pocket_col = mix(base, vec3(0.985, 0.990, 0.995), 0.42);
			pocket_shadow = mix(base * 0.78, primary.rgb, 0.12);
			pocket_lip = vec3(0.99, 0.995, 1.0);
			rim_sheen = mix(vec3(1.0), primary.rgb, 0.18);
			explode_tint = vec3(0.96, 0.78, 0.80);
		}
	} else if (neon) {
		tray_col = vec3(0.055, 0.088, 0.165);
		mortar_col = vec3(0.022, 0.036, 0.078);
		pocket_col = vec3(0.038, 0.062, 0.122);
		pocket_shadow = vec3(0.012, 0.020, 0.048);
		pocket_lip = vec3(0.140, 0.220, 0.340);
		rim_sheen = vec3(0.18, 0.46, 0.56);
		explode_tint = vec3(0.26, 0.055, 0.095);
	} else if (dark_mode) {
		tray_col = vec3(0.088, 0.118, 0.182);
		mortar_col = vec3(0.036, 0.052, 0.088);
		pocket_col = vec3(0.058, 0.084, 0.142);
		pocket_shadow = vec3(0.024, 0.036, 0.068);
		pocket_lip = vec3(0.195, 0.245, 0.335);
		rim_sheen = vec3(0.46, 0.40, 0.27);
		explode_tint = vec3(0.32, 0.085, 0.115);
	} else {
		tray_col = vec3(0.765, 0.812, 0.875);
		mortar_col = vec3(0.605, 0.670, 0.752);
		pocket_col = vec3(0.942, 0.956, 0.976);
		pocket_shadow = vec3(0.755, 0.805, 0.872);
		pocket_lip = vec3(0.995, 0.998, 1.000);
		rim_sheen = vec3(0.98, 0.99, 1.00);
		explode_tint = vec3(0.97, 0.77, 0.80);
	}

	// Base slate tray bed + fine mortar grid seams between cells.
	vec3 col = tray_col * (0.95 + 0.08 * studio_light);
	col += broad_stone * (dark_mode ? 0.014 : 0.016) + fine_tooth * 0.011 + micro_speck * 0.006;

	vec2 seam = min(local, 1.0 - local);
	float mortar = 1.0 - smoothstep(0.016, 0.028 + cell_px * 1.1, min(seam.x, seam.y));
	col = mix(col, mortar_col, mortar * (dark_mode ? 0.82 : 0.68));

	int cell_state = revealed_mask[idx];
	if (cell_state != 0) {
		// Crisp recessed stone/ceramic pocket on revealed squares.
		float pocket_d = sd_rounded_box(local - 0.5, vec2(0.458), 0.105);
		float pocket_mask = 1.0 - smoothstep(-cell_px * 1.1, cell_px * 1.1, pocket_d);
		float inward = max(0.0, -pocket_d);

		vec3 floor_col = pocket_col;
		if (cell_state == 2) {
			floor_col = mix(floor_col, explode_tint, dark_mode ? 0.75 : 0.65);
		}
		// Ultra-subtle checker whisper & mineral grain keep center floor calm for digits.
		floor_col *= 1.0 - checker * (dark_mode ? 0.028 : 0.016);
		floor_col += broad_stone * 0.009 + fine_tooth * 0.007;

		// Soft directional top-left cast shadow inside the recessed pocket wall.
		float tl_wall = (1.0 - smoothstep(0.04, 0.19, local.x))
				+ (1.0 - smoothstep(0.04, 0.19, local.y));
		tl_wall = clamp(tl_wall, 0.0, 1.0) * smoothstep(0.0, 0.06, inward);
		floor_col = mix(floor_col, pocket_shadow, tl_wall * (dark_mode ? 0.58 : 0.42));

		// Crisp subtle bottom-right catch-light rim along the pocket bevel edge.
		float br_mask = clamp(
			smoothstep(0.84, 0.96, local.x) + smoothstep(0.84, 0.96, local.y),
			0.0,
			1.0
		);
		float rim_band = 1.0 - smoothstep(0.0, 0.036 + cell_px, abs(pocket_d + 0.012));
		floor_col = mix(floor_col, pocket_lip, rim_band * br_mask * (dark_mode ? 0.55 : 0.75));

		// Crisp hairline pocket groove.
		float groove = 1.0 - smoothstep(0.0, cell_px * 1.4, abs(pocket_d));
		col = mix(col, floor_col, pocket_mask);
		col = mix(col, pocket_shadow, groove * (dark_mode ? 0.52 : 0.34));
	} else {
		// Deepened mortar well behind unrevealed raised slate tiles.
		float well_d = sd_rounded_box(local - 0.5, vec2(0.465), 0.10);
		float well_mask = 1.0 - smoothstep(-cell_px, cell_px, well_d);
		col = mix(col, mortar_col, well_mask * (dark_mode ? 0.65 : 0.45));
	}

	// Outer carved tray perimeter ambient occlusion + top-left lip sheen.
	float outer_d = sd_rounded_box(UV - 0.5, vec2(0.5), 0.028);
	float alpha = 1.0 - smoothstep(-uv_px, uv_px, outer_d);
	float outer_inward = max(0.0, -outer_d);
	col *= (dark_mode ? 0.86 : 0.94) + (dark_mode ? 0.14 : 0.06) * smoothstep(0.0, 0.045, outer_inward);

	float outer_lip = 1.0 - smoothstep(0.0, uv_px * 2.2, abs(outer_inward - uv_px * 1.8));
	float slope = dot(UV, vec2(0.35, 0.65));
	col = mix(col, rim_sheen, outer_lip * (0.55 - 0.35 * slope) * (dark_mode ? 0.48 : 0.55));

	// Keep glow-enabled themes safely below WorldEnvironment's 0.8 ACES HDR threshold.
	if (uses_glow) {
		col = min(col, vec3(0.58));
	}

	COLOR = vec4(col, alpha);
}
