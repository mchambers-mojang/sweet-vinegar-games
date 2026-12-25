shader_type canvas_item;
render_mode unshaded;

uniform vec2 dimensions = vec2(5.0, 5.0);
uniform vec4 tint : source_color = vec4(0.06, 0.27, 0.32, 1.0);
uniform bool neon = false;
uniform bool dark_mode = true;
uniform bool uses_glow = false;
uniform bool custom_palette = false;
uniform vec4 paper : source_color = vec4(0.95, 0.96, 0.98, 1.0);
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
	ivec2 cell = clamp(ivec2(floor(p)), ivec2(0), ivec2(dims) - ivec2(1));
	float pixel = max(fwidth(p.x), 0.002);

	// Soft upper-left studio light across the drafting glass / vellum substrate.
	float radial = length((UV - vec2(0.22, 0.16)) * vec2(0.92, 1.06));
	float studio_light = clamp(1.0 - radial * 0.85, 0.0, 1.0);
	float slope = dot(UV, vec2(0.30, 0.70));
	float checker = float((cell.x + cell.y) & 1);

	// Fine cotton-vellum paper weave & frosted drafting-glass micro-grain.
	float grain = vnoise(p * 26.0 + vec2(4.1, 7.3)) - 0.5;
	float weave_h = vnoise(vec2(p.x * 11.0, p.y * 44.0) + vec2(1.7, 5.2)) - 0.5;
	float weave_v = vnoise(vec2(p.x * 44.0, p.y * 11.0) + vec2(8.4, 2.3)) - 0.5;
	float paper_tex = grain * 0.55 + (weave_h + weave_v) * 0.225;

	// Subtle diagonal drafting-glass reflection band.
	float stripe = fract((p.x + 0.55 * p.y) * 0.22);
	float sheen = smoothstep(0.12, 0.38, stripe) * (1.0 - smoothstep(0.38, 0.42, stripe));

	vec3 base_hi;
	vec3 base_lo;
	vec3 grid_col;
	vec3 tick_col;
	vec3 rim_col;

	if (custom_palette) {
		if (dark_mode) {
			vec3 base = min(paper.rgb, vec3(0.24));
			base_hi = mix(base * 1.16 + vec3(0.025, 0.032, 0.052), primary.rgb * 0.18, 0.16);
			base_lo = base * 0.82 + vec3(0.014, 0.018, 0.030);
			grid_col = mix(primary.rgb, vec3(0.55, 0.68, 0.80), 0.50);
			tick_col = mix(secondary.rgb, primary.rgb, 0.55);
			rim_col = mix(primary.rgb, vec3(0.80, 0.90, 1.0), 0.45);
		} else {
			base_hi = min(paper.rgb + vec3(0.018), vec3(0.992));
			base_lo = mix(paper.rgb * 0.955, primary.rgb, 0.035);
			grid_col = mix(primary.rgb, vec3(0.34, 0.42, 0.56), 0.58);
			tick_col = mix(primary.rgb, secondary.rgb, 0.35);
			rim_col = vec3(1.0);
		}
	} else if (neon) {
		base_hi = vec3(0.068, 0.132, 0.228);
		base_lo = vec3(0.038, 0.072, 0.146);
		grid_col = vec3(0.24, 0.58, 0.70);
		tick_col = vec3(0.38, 0.78, 0.86);
		rim_col = vec3(0.32, 0.74, 0.85);
	} else if (dark_mode) {
		base_hi = vec3(0.112, 0.156, 0.236);
		base_lo = vec3(0.074, 0.106, 0.172);
		grid_col = vec3(0.34, 0.46, 0.64);
		tick_col = vec3(0.52, 0.68, 0.86);
		rim_col = vec3(0.46, 0.62, 0.82);
	} else {
		// Fine cool-warm architectural vellum drafting paper.
		base_hi = vec3(0.962, 0.970, 0.986);
		base_lo = vec3(0.906, 0.924, 0.954);
		grid_col = vec3(0.56, 0.64, 0.76);
		tick_col = vec3(0.36, 0.46, 0.62);
		rim_col = vec3(1.0);
	}

	vec3 col = mix(base_lo, base_hi, studio_light * 0.72 + (1.0 - slope) * 0.28);
	col *= 1.0 - checker * (dark_mode ? 0.036 : 0.018);
	col += vec3(paper_tex * (dark_mode ? 0.015 : 0.014));
	if (dark_mode) {
		col += (uses_glow ? vec3(0.018, 0.028, 0.038) : vec3(0.028, 0.040, 0.056)) * sheen;
	} else {
		col = mix(col, vec3(1.0), sheen * 0.065);
	}

	// Crisp architectural drafting grid hairlines & subtle cell-corner registration crosshairs.
	vec2 seam = min(local, 1.0 - local);
	float line_w = max(0.006, pixel * 0.95);
	float grid = 1.0 - smoothstep(line_w * 0.4, line_w * 0.4 + pixel * 1.15, min(seam.x, seam.y));
	float grid_strength = dark_mode ? (neon ? 0.34 : 0.30) : 0.40;

	// Avoid drawing extra interior lines right along the outer perimeter edge.
	vec2 outer_dist = min(p, dims - p);
	float inner_board = smoothstep(0.05, 0.14, min(outer_dist.x, outer_dist.y));
	col = mix(col, grid_col, grid * grid_strength * inner_board);

	// Tiny precision drafting crosshairs at interior cell intersections.
	float arm_len = clamp(0.095, pixel * 2.5, 0.14);
	float arm_w = max(0.008, pixel * 1.05);
	float cross_h = (1.0 - smoothstep(arm_w * 0.4, arm_w * 0.4 + pixel, seam.y))
			* (1.0 - smoothstep(arm_len - pixel, arm_len + pixel, seam.x));
	float cross_v = (1.0 - smoothstep(arm_w * 0.4, arm_w * 0.4 + pixel, seam.x))
			* (1.0 - smoothstep(arm_len - pixel, arm_len + pixel, seam.y));
	float cross_mask = max(cross_h, cross_v) * inner_board;
	col = mix(col, tick_col, cross_mask * (dark_mode ? 0.38 : 0.42));

	// Soft recessed perimeter bevel vignette + crisp top-left inner bezel highlight.
	float uv_px = max(fwidth(UV.x), 0.0015);
	float outer_d = sd_rounded_box(UV - 0.5, vec2(0.5), 0.026);
	float inward = max(0.0, -outer_d);
	float vig = smoothstep(0.0, 0.055, inward);
	col *= (dark_mode ? 0.84 : 0.945) + (dark_mode ? 0.16 : 0.055) * vig;

	float lip = 1.0 - smoothstep(0.0, 2.2 * uv_px, abs(inward - 2.0 * uv_px));
	col = mix(col, rim_col, lip * (dark_mode ? 0.24 : 0.50) * (1.0 - slope * 0.65));

	// Keep glow-enabled modes safely below WorldEnvironment's 0.8 HDR bloom threshold.
	if (uses_glow) {
		col = min(col, vec3(0.58));
	}

	float alpha = 1.0 - smoothstep(-uv_px, uv_px, outer_d);
	COLOR = vec4(col, alpha);
}
