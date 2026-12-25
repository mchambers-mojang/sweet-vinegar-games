shader_type canvas_item;
render_mode unshaded;

uniform vec2 dimensions = vec2(5.0, 5.0);
uniform vec4 tint : source_color = vec4(0.075, 0.23, 0.35, 1.0);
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

	// Smoothly rounded outer board corners flush with GlassBoard's tray.
	float uv_px = max(fwidth(UV.x), 0.0015);
	float outer_d = sd_rounded_box(UV - 0.5, vec2(0.5), 0.032);
	float alpha = 1.0 - smoothstep(-uv_px, uv_px, outer_d);

	// Directional top-left studio illumination + fine architectural surface grain.
	float board_light = clamp(1.0 - length((UV - vec2(0.22, 0.16)) * vec2(0.95, 1.05)) * 0.82, 0.0, 1.0);
	float grain = (vnoise(p * 16.0) - 0.5) * 0.016;
	float checker = float((cell.x + cell.y) & 1);

	// Recessed square tile pocket carved into raised architectural grid ribs.
	float pocket_d = sd_rounded_box(centered, vec2(0.434), 0.135);
	float in_pocket = 1.0 - smoothstep(-pixel * 1.1, pixel * 1.1, pocket_d);

	// Concave depth lighting: top-left inner shadow wall + bottom-right catchlight lip.
	vec2 light_dir = normalize(vec2(-0.56, -0.83));
	float d_shadow = sd_rounded_box(centered - light_dir * 0.038, vec2(0.434), 0.135);
	float inner_shadow = in_pocket * smoothstep(-0.072, 0.025, d_shadow);
	float d_catch = sd_rounded_box(centered + light_dir * 0.030, vec2(0.434), 0.135);
	float inner_catchlight = in_pocket * smoothstep(-0.045, 0.018, d_catch) * (1.0 - inner_shadow);

	// Subtle recessed concavity toward cell center for tactile tile pocket depth.
	float center_bowl = clamp(1.0 - dot(centered, centered) * 3.0, 0.0, 1.0);

	// Raised cell mortar grid seams and crisp outer bevel rim.
	vec2 seam = min(local, 1.0 - local);
	float seam_groove = 1.0 - smoothstep(0.006, 0.006 + pixel * 1.3, min(seam.x, seam.y));
	float rib_bevel = (1.0 - in_pocket) * (1.0 - smoothstep(0.0, 0.055, pocket_d));
	float rib_slope = clamp(0.5 - dot(centered, light_dir), 0.0, 1.0);

	vec3 rib_col;
	vec3 pocket_col;
	vec3 bowl_col;
	vec3 shadow_col;
	vec3 catchlight_col;
	vec3 seam_col;

	if (custom_palette) {
		float paper_lum = dot(paper.rgb, vec3(0.2126, 0.7152, 0.0722));
		if (dark_mode || paper_lum < 0.45) {
			vec3 base = clamp(paper.rgb, vec3(0.022), vec3(0.24));
			rib_col = base * 1.48 + primary.rgb * 0.075 + vec3(0.018, 0.022, 0.036);
			pocket_col = base * 0.86 + vec3(0.010, 0.014, 0.024);
			bowl_col = base * 0.68 + vec3(0.006, 0.010, 0.018);
			shadow_col = base * 0.28;
			catchlight_col = mix(rib_col * 1.45, primary.rgb * 0.44, 0.50);
			seam_col = base * 0.34;
		} else {
			vec3 base = clamp(paper.rgb, vec3(0.70), vec3(0.99));
			rib_col = mix(base, vec3(0.88, 0.90, 0.94), 0.28);
			pocket_col = mix(base * 0.89, primary.rgb * 0.14 + base * 0.78, 0.28);
			bowl_col = pocket_col * 0.955;
			shadow_col = mix(pocket_col * 0.74, primary.rgb * 0.40, 0.22);
			catchlight_col = min(base + vec3(0.05), vec3(0.99));
			seam_col = mix(base * 0.68, primary.rgb * 0.48, 0.30);
		}
	} else if (neon) {
		// Deep sapphire-obsidian recessed pockets calibrated well under ACES 0.8 glow threshold.
		rib_col = vec3(0.056, 0.140, 0.258);
		pocket_col = vec3(0.026, 0.072, 0.152);
		bowl_col = vec3(0.017, 0.048, 0.108);
		shadow_col = vec3(0.007, 0.018, 0.048);
		catchlight_col = vec3(0.145, 0.410, 0.560);
		seam_col = vec3(0.010, 0.028, 0.068);
	} else if (dark_mode) {
		// Rich deep slate-cobalt tile pockets with crisp brushed-steel directional catchlights.
		rib_col = vec3(0.122, 0.178, 0.264);
		pocket_col = vec3(0.074, 0.114, 0.180);
		bowl_col = vec3(0.056, 0.088, 0.145);
		shadow_col = vec3(0.026, 0.044, 0.082);
		catchlight_col = vec3(0.300, 0.430, 0.575);
		seam_col = vec3(0.038, 0.058, 0.102);
	} else {
		// Crisp architectural pearl-slate pockets with high contrast for beacons, ribbon & 3D walls.
		rib_col = vec3(0.865, 0.892, 0.930);
		pocket_col = vec3(0.778, 0.818, 0.872);
		bowl_col = vec3(0.740, 0.784, 0.844);
		shadow_col = vec3(0.560, 0.620, 0.708);
		catchlight_col = vec3(0.955, 0.972, 0.995);
		seam_col = vec3(0.595, 0.652, 0.735);
	}

	// Compose raised grid ribs -> recessed tile pocket -> soft concave bowl.
	vec3 col = rib_col;
	col = mix(col, pocket_col, in_pocket);
	col = mix(col, bowl_col, center_bowl * 0.48 * in_pocket);

	// Directional board lighting, subtle checker rhythm, and micro-grain.
	col *= (dark_mode ? 0.92 : 0.95) + (dark_mode ? 0.15 : 0.08) * board_light;
	col *= 1.0 - checker * (dark_mode ? 0.042 : 0.025);
	col += grain;

	// Concave inner pocket depth shadow and grazing lower-right catchlight.
	col = mix(col, shadow_col, inner_shadow * (dark_mode ? 0.74 : 0.54));
	col = mix(col, catchlight_col, inner_catchlight * (dark_mode ? 0.36 : 0.56));

	// Raised divider bevel sheen and crisp recessed mortar seam.
	col = mix(col, catchlight_col, rib_bevel * rib_slope * (dark_mode ? 0.30 : 0.38));
	col = mix(col, seam_col, seam_groove * (dark_mode ? 0.72 : 0.58));

	// Soft outer vignette anchoring the grid inside the GlassBoard tray frame.
	vec2 edge_uv = min(UV, 1.0 - UV) * dims;
	float edge_ao = smoothstep(0.0, 0.22, min(edge_uv.x, edge_uv.y));
	col *= (dark_mode ? 0.85 : 0.92) + (dark_mode ? 0.15 : 0.08) * edge_ao;

	// Keep glow-enabled modes safely below WorldEnvironment's 0.8 HDR bloom threshold.
	if (uses_glow) {
		col = min(col, vec3(0.56));
	}

	COLOR = vec4(col, alpha);
}
