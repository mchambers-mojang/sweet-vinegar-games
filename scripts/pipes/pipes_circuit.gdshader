shader_type canvas_item;
render_mode unshaded;

uniform vec2 dimensions = vec2(6.0, 6.0);
uniform vec4 tint : source_color = vec4(0.05, 0.10, 0.18, 1.0);
uniform bool neon = false;
uniform bool dark_mode = true;
uniform bool uses_glow = false;
uniform bool custom_palette = false;
uniform vec4 paper : source_color = vec4(0.06, 0.06, 0.14, 1.0);
uniform vec4 primary : source_color = vec4(0.0, 1.0, 1.0, 1.0);
uniform vec4 secondary : source_color = vec4(1.0, 0.2, 0.9, 1.0);
uniform vec4 error_color : source_color = vec4(1.0, 0.36, 0.45, 1.0);
uniform vec2 source_cell = vec2(-1.0, -1.0);
uniform vec2 second_source_cell = vec2(-1.0, -1.0);
uniform int powered_mask[64];
uniform int locked_mask[64];
uniform int cycle_mask[64];

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float smooth_grain(vec2 p) {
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
	int idx = clamp(cell.y * cols + cell.x, 0, 63);
	float pixel = max(fwidth(p.x), 0.002);

	// Calm matte anodized board colors across all 5 palettes (no noisy micro-grid).
	vec3 substrate_col;
	vec3 pocket_col;
	vec3 bevel_hi;
	vec3 bevel_lo;
	vec3 lock_tint;
	vec3 power_tint;
	vec3 hub_tint;
	vec3 err_tint;

	if (custom_palette) {
		if (dark_mode) {
			vec3 base = min(paper.rgb, vec3(0.20));
			substrate_col = base * 0.56 + vec3(0.015, 0.022, 0.036);
			pocket_col = base * 0.86 + vec3(0.020, 0.028, 0.044);
			bevel_hi = mix(vec3(0.22, 0.28, 0.36), primary.rgb * 0.36, 0.42);
			bevel_lo = base * 0.22;
			lock_tint = mix(pocket_col, vec3(0.26, 0.32, 0.42), 0.22);
			power_tint = mix(pocket_col, primary.rgb * 0.30, 0.16);
			hub_tint = mix(secondary.rgb, primary.rgb, 0.35) * 0.30;
			err_tint = mix(pocket_col, error_color.rgb * 0.40, 0.28);
		} else {
			vec3 base = mix(paper.rgb, vec3(1.0), 0.22);
			substrate_col = mix(base, primary.rgb, 0.085) * 0.91;
			pocket_col = mix(base, vec3(1.0), 0.35);
			bevel_hi = vec3(1.0);
			bevel_lo = mix(substrate_col * 0.80, primary.rgb * 0.55, 0.25);
			lock_tint = mix(pocket_col, primary.rgb, 0.09);
			power_tint = mix(pocket_col, primary.rgb, 0.045);
			hub_tint = mix(secondary.rgb, vec3(0.95, 0.82, 0.52), 0.45);
			err_tint = mix(pocket_col, error_color.rgb, 0.14);
		}
	} else if (neon) {
		substrate_col = vec3(0.028, 0.052, 0.096);
		pocket_col = vec3(0.046, 0.082, 0.140);
		bevel_hi = vec3(0.16, 0.34, 0.46);
		bevel_lo = vec3(0.012, 0.024, 0.050);
		lock_tint = vec3(0.072, 0.118, 0.188);
		power_tint = vec3(0.056, 0.104, 0.168);
		hub_tint = vec3(0.24, 0.34, 0.38);
		err_tint = vec3(0.145, 0.052, 0.082);
	} else if (dark_mode) {
		substrate_col = vec3(0.045, 0.074, 0.122);
		pocket_col = vec3(0.072, 0.112, 0.176);
		bevel_hi = vec3(0.22, 0.31, 0.42);
		bevel_lo = vec3(0.022, 0.038, 0.068);
		lock_tint = vec3(0.104, 0.152, 0.224);
		power_tint = vec3(0.084, 0.132, 0.204);
		hub_tint = vec3(0.26, 0.32, 0.36);
		err_tint = vec3(0.190, 0.074, 0.102);
	} else {
		substrate_col = vec3(0.79, 0.84, 0.90);
		pocket_col = vec3(0.935, 0.955, 0.980);
		bevel_hi = vec3(1.00, 1.00, 1.00);
		bevel_lo = vec3(0.67, 0.74, 0.82);
		lock_tint = vec3(0.865, 0.900, 0.945);
		power_tint = vec3(0.910, 0.948, 0.985);
		hub_tint = vec3(0.97, 0.91, 0.76);
		err_tint = vec3(0.96, 0.85, 0.87);
	}

	// Soft top-left directional matte sheen across the whole circuit tray.
	float light_min = dark_mode ? 0.89 : 0.96;
	float light_max = dark_mode ? 1.05 : 1.02;
	float board_light = clamp(1.0 - dot(UV - vec2(0.18, 0.14), vec2(0.42, 0.58)) * (dark_mode ? 0.36 : 0.16), light_min, light_max);
	// Ultra-subtle satin anodized matte grain (zero distracting high-frequency noise).
	float grain = (smooth_grain(UV * dims * 3.5 + vec2(4.1, 7.3)) - 0.5) * (dark_mode ? 0.012 : 0.010);

	// Recessed rounded tile pocket inside each grid cell.
	float pocket_d = sd_rounded_box(local - 0.5, vec2(0.452), 0.105);
	float pocket_mask = 1.0 - smoothstep(-pixel * 1.1, pixel * 1.1, pocket_d);

	// Subtle recessed bevel: top-left inner wall casts soft shade, bottom-right catches quiet rim light.
	float rim_band = (1.0 - smoothstep(0.0, pixel * 2.2, abs(pocket_d))) * 0.75;
	float diag = dot(normalize(local - 0.5 + vec2(0.0001)), vec2(0.65, 0.76));
	float inner_ao = smoothstep(0.0, 0.13, -pocket_d);

	vec3 cell_base = pocket_col;
	if (cycle_mask[idx] != 0) {
		cell_base = err_tint;
	} else if (locked_mask[idx] != 0) {
		cell_base = lock_tint;
	} else if (powered_mask[idx] != 0) {
		cell_base = power_tint;
	}

	// Gentle top-to-bottom recession depth inside each tile pocket.
	float pocket_depth = 0.94 + 0.06 * inner_ao;
	vec3 pocket_shaded = cell_base * pocket_depth + grain;
	pocket_shaded = mix(pocket_shaded, bevel_lo, rim_band * clamp(-diag, 0.0, 1.0) * (dark_mode ? 0.55 : 0.45));
	pocket_shaded = mix(pocket_shaded, bevel_hi, rim_band * clamp(diag, 0.0, 1.0) * (dark_mode ? 0.28 : 0.55));

	vec3 col = mix(substrate_col + grain * 0.6, pocket_shaded, pocket_mask);
	col *= board_light;

	// Quiet radial ambient glow strictly centered at the power hub (never overwhelming on 8x8).
	if (source_cell.x >= 0.0 && source_cell.y >= 0.0) {
		float dist_hub = length(p - (source_cell + vec2(0.5)));
		if (second_source_cell.x >= 0.0) {
			dist_hub = min(dist_hub, length(p - (second_source_cell + vec2(0.5))));
		}
		float hub_pool = exp(-dist_hub * dist_hub * 1.55);
		if (dark_mode) {
			col += hub_tint * hub_pool * (uses_glow ? 0.28 : 0.32);
		} else {
			col = mix(col, hub_tint, hub_pool * 0.28);
		}
	}

	// Soft outer edge vignette framing the circuit tray cleanly inside the panel frame.
	vec2 edge_d = min(UV, 1.0 - UV) * dims;
	float vig = smoothstep(0.0, 0.38, min(edge_d.x, edge_d.y));
	col *= (dark_mode ? 0.84 : 0.93) + (dark_mode ? 0.16 : 0.07) * vig;

	// Keep glow-enabled palettes comfortably below ACES 0.8 bloom threshold.
	if (uses_glow) {
		col = min(col, vec3(0.58));
	}

	// Smoothly rounded tray silhouette matching GlassBoard's 14px frame radius.
	float uv_px = max(fwidth(UV.x), 0.0015);
	float outer_d = sd_rounded_box(UV - 0.5, vec2(0.5), 0.032);
	float alpha = 1.0 - smoothstep(-uv_px, uv_px, outer_d);

	COLOR = vec4(col, alpha);
}
