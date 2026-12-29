shader_type canvas_item;
render_mode unshaded;

uniform int side = 5;
uniform float sea_levels[81];
uniform int pool_flags[81];
uniform bool neon = false;
uniform bool dark_mode = false;
uniform bool custom_palette = false;
uniform bool bubbles = true;
uniform bool animate_water = true;
uniform vec4 paper : source_color = vec4(0.95, 0.93, 0.88, 1.0);
uniform vec4 primary : source_color = vec4(0.10, 0.25, 0.40, 1.0);
uniform vec4 secondary : source_color = vec4(0.15, 0.75, 0.65, 1.0);
uniform vec4 error_color : source_color = vec4(0.90, 0.22, 0.34, 1.0);

// Treat outside the chart as open ocean so islands along the border still get
// natural rounded sandy beaches and lapping coastlines.
float water_at(ivec2 cell) {
	if (cell.x < 0 || cell.y < 0 || cell.x >= side || cell.y >= side) {
		return 1.0;
	}
	return sea_levels[cell.y * side + cell.x];
}

// Interpolate between cell centers, not grid edges. Sand, foam and water
// share one moving contour on both sides of every tile boundary.
float coast_distance(vec2 p) {
	vec2 uv = p - 0.5;
	ivec2 base = ivec2(floor(uv));
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(uv));
	float top = mix(water_at(base), water_at(base + ivec2(1, 0)), f.x);
	float bottom = mix(water_at(base + ivec2(0, 1)), water_at(base + ivec2(1, 1)), f.x);
	return (0.5 - mix(top, bottom, f.y)) * 0.78;
}

#include "res://shaders/organic_water.gdshaderinc"

vec3 render_ocean(vec2 uv, vec2 p, float shore_depth, float t, bool is_pool) {
	float rays = organic_water_rays(uv, t);

	vec3 deep_col;
	vec3 shallow_col;
	vec3 caustic_tint;
	vec3 foam_col;

	if (custom_palette) {
		float paper_lum = dot(paper.rgb, vec3(0.2126, 0.7152, 0.0722));
		bool dark_paper = paper_lum < 0.45;
		if (dark_paper) {
			deep_col = mix(vec3(0.015, 0.14, 0.34), primary.rgb * 0.34, 0.45);
			shallow_col = mix(vec3(0.03, 0.58, 0.76), primary.rgb * 0.72, 0.42);
		} else {
			deep_col = mix(vec3(0.018, 0.18, 0.38), primary.rgb * 0.45, 0.55);
			shallow_col = mix(vec3(0.03, 0.54, 0.70), primary.rgb * 0.78, 0.45);
		}
		caustic_tint = mix(vec3(0.04, 0.15, 0.19), secondary.rgb * 0.22, 0.45);
		foam_col = vec3(0.84, 0.97, 1.0);
	} else if (neon) {
		deep_col = vec3(0.014, 0.12, 0.30);
		shallow_col = vec3(0.02, 0.52, 0.68);
		caustic_tint = vec3(0.025, 0.15, 0.20);
		foam_col = vec3(0.56, 0.92, 0.96);
	} else if (dark_mode) {
		deep_col = vec3(0.016, 0.15, 0.36);
		shallow_col = vec3(0.02, 0.58, 0.75);
		caustic_tint = vec3(0.025, 0.14, 0.18);
		foam_col = vec3(0.76, 0.97, 1.0);
	} else {
		deep_col = vec3(0.02, 0.23, 0.49);
		shallow_col = vec3(0.03, 0.68, 0.84);
		caustic_tint = vec3(0.035, 0.15, 0.18);
		foam_col = vec3(0.86, 0.99, 1.0);
	}

	float shallow_mix = 0.62 * (1.0 - smoothstep(0.0, 0.5, shore_depth));
	vec3 body = mix(deep_col, shallow_col, shallow_mix);
	body += vec3(0.0, 0.040, 0.068) * rays;

	// Diffuse the reflection in the water without widening the foam at the shore.
	float folds = organic_water_fold_distance(uv, t * 0.78, vec2(22.0, 26.0));
	float reflection = 1.0 - smoothstep(0.0, 0.60, folds);
	body += caustic_tint * reflection * (0.32 + 0.09 * shallow_mix);

	if (bubbles) {
		body += organic_water_bubbles(uv, t, 5.3, -0.14) * vec3(0.62, 0.95, 1.0) * smoothstep(0.03, 0.22, shore_depth);
	}

	// A single broken wash of foam, strongest where a ripple meets the sand.
	float tide = 0.015 * sin(t * 1.8 + uv.x * 11.0 - uv.y * 9.0) + 0.007 * cos(t * 1.2 - uv.x * 17.0 + uv.y * 13.0);
	float surf = 1.0 - smoothstep(0.0, 0.055, abs(shore_depth - (0.04 + tide)));
	float glint = 1.0 - smoothstep(0.0, 0.44, folds);
	body = mix(body, foam_col, surf * (0.42 + 0.12 * glint));

	if (is_pool) {
		float swirl = 0.5 + 0.5 * sin(p.x * 11.0 + p.y * 11.0 - t * 3.2);
		body = mix(body, error_color.rgb * (neon ? 0.58 : 0.72), 0.30 + 0.14 * swirl);
	}
	if (neon) {
		body *= 0.80;
	}
	return body;
}

// Smooth 2D value noise for organic island topography & natural beach texture (no plaid tiling).
float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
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
	float amp = 0.55;
	for (int i = 0; i < 3; i++) {
		v += amp * vnoise(p);
		p = mat2(vec2(1.6, 1.2), vec2(-1.2, 1.6)) * p;
		amp *= 0.45;
	}
	return v;
}

vec3 render_island(vec2 p, float land_edge, float t) {
	// Organic sand grain and tropical canopy hills via value noise (zero repeating grid artifacts).
	float hill = fbm(p * 2.3 + vec2(3.1, 7.4));
	float canopy = fbm(p * 5.2 + vec2(11.3, 4.7));
	float fine_sand = vnoise(p * 24.0) - 0.5;
	float wobble = (fbm(p * 2.8) - 0.5) * 0.075;
	float inland = land_edge + wobble;

	vec3 wet_sand;
	vec3 beach_sand;
	vec3 flora_low;
	vec3 flora_high;

	if (custom_palette) {
		float paper_lum = dot(paper.rgb, vec3(0.2126, 0.7152, 0.0722));
		bool dark_paper = paper_lum < 0.45;
		if (dark_paper) {
			wet_sand = paper.rgb * 0.82;
			beach_sand = mix(paper.rgb, vec3(0.84, 0.76, 0.58), 0.32);
			flora_low = mix(paper.rgb * 1.18, secondary.rgb * 0.45, 0.50);
			flora_high = mix(paper.rgb * 1.32, secondary.rgb * 0.62, 0.55);
		} else {
			wet_sand = mix(paper.rgb, vec3(0.76, 0.68, 0.48), 0.28);
			beach_sand = mix(paper.rgb, vec3(0.96, 0.90, 0.72), 0.36);
			flora_low = mix(paper.rgb, secondary.rgb * 0.85, 0.32);
			flora_high = mix(paper.rgb, secondary.rgb * 0.96, 0.42);
		}
	} else if (neon) {
		// Luminous nocturnal emerald-sand atolls calibrated to avoid WorldEnvironment bloom washout.
		wet_sand = vec3(0.30, 0.33, 0.27);
		beach_sand = vec3(0.49, 0.46, 0.34);
		flora_low = vec3(0.09, 0.38, 0.33);
		flora_high = vec3(0.19, 0.57, 0.44);
	} else if (dark_mode) {
		wet_sand = vec3(0.54, 0.47, 0.34);
		beach_sand = vec3(0.78, 0.71, 0.54);
		flora_low = vec3(0.15, 0.46, 0.37);
		flora_high = vec3(0.28, 0.66, 0.47);
	} else {
		wet_sand = vec3(0.76, 0.64, 0.42);
		beach_sand = vec3(0.95, 0.88, 0.67);
		flora_low = vec3(0.17, 0.60, 0.44);
		flora_high = vec3(0.38, 0.80, 0.55);
	}

	// Transition from damp shore -> sunlit golden beach -> lush tropical hills & canopy.
	vec3 sand = mix(wet_sand, beach_sand, smoothstep(0.065, 0.165, inland));
	sand += vec3(0.032) * fine_sand;

	float elevation = smoothstep(0.22, 0.55, inland) * 0.55 + hill * 0.35 + canopy * 0.22;
	vec3 foliage = mix(flora_low, flora_high, clamp(elevation, 0.0, 1.0));
	// Soft sunlit ridge highlight on elevated inland pockets.
	foliage += vec3(0.03, 0.055, 0.025) * smoothstep(0.62, 0.88, hill) * smoothstep(0.22, 0.42, inland);

	float flora_mask = smoothstep(0.16, 0.23, inland);
	vec3 land = mix(sand, foliage, flora_mask);

	float ridge = 1.0 - smoothstep(0.0, 0.024, abs(inland - 0.205));
	land *= 1.0 - 0.085 * ridge;
	return land;
}

void fragment() {
	vec2 p = UV * float(side);
	vec2 local = fract(p);
	ivec2 cell = min(ivec2(floor(p)), ivec2(side - 1));
	int idx = cell.y * side + cell.x;
	float pixel = max(fwidth(p.x), 0.002);
	float t = animate_water ? TIME : 0.0;

	bool is_pool = pool_flags[idx] != 0;
	float coast_inset = 0.065;
	float tide = 0.005 * sin(t * 2.0 + p.x * 3.2 - p.y * 2.6);
	float land_edge = coast_distance(p) + tide;
	float shore = coast_inset - land_edge;
	float is_water_pixel = smoothstep(-pixel, pixel, shore);
	float water_grid_strength = mix(0.11, 0.25, smoothstep(0.065, 0.145, shore));
	vec3 color = vec3(0.0);
	if (is_water_pixel < 1.0) {
		color = render_island(p, land_edge, t);
	}
	if (is_water_pixel > 0.0) {
		vec3 water = render_ocean(UV, p, max(shore, 0.0), t, is_pool);
		water *= 0.84 + 0.16 * smoothstep(0.065, 0.185, shore);
		color = mix(color, water, is_water_pixel);
	}

	// Crisp subtle survey grid lines so players can count exact island sizes at a glance.
	vec2 seam = min(local, 1.0 - local);
	float grid = 1.0 - smoothstep(0.004, 0.004 + pixel * 1.1, min(seam.x, seam.y));
	vec3 water_grid = neon ? vec3(0.42, 0.85, 0.96) : vec3(0.68, 0.93, 1.0);
	vec3 land_grid = custom_palette ? mix(paper.rgb * 0.4, primary.rgb, 0.5) : vec3(0.08, 0.22, 0.24);
	color = mix(color, mix(land_grid, water_grid, is_water_pixel), grid * mix(0.22, water_grid_strength, is_water_pixel));

	// Subtle glass board edge bevel around the entire chart.
	vec2 board_edge = min(UV, 1.0 - UV) * float(side);
	float outer_vignette = smoothstep(0.0, 0.18, min(board_edge.x, board_edge.y));
	color *= 0.88 + 0.12 * outer_vignette;

	COLOR = vec4(color, 1.0);
}
