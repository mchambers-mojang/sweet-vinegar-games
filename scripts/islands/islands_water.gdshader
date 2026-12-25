shader_type canvas_item;
render_mode unshaded;

uniform int side = 5;
uniform float sea_levels[81];
uniform int sea_mask[81];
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
int region_at(ivec2 cell) {
	if (cell.x < 0 || cell.y < 0 || cell.x >= side || cell.y >= side) {
		return 1;
	}
	return sea_mask[cell.y * side + cell.x];
}

#include "res://shaders/glass_edge.gdshaderinc"

// Sparse shimmering ocean glints / drifting bubbles (Aquarium-style optical depth).
float ocean_sparkle(vec2 p, float t) {
	vec2 q = p * vec2(1.42, 1.18) + vec2(0.05 * sin(t * 0.9 + p.y * 2.8), -t * 0.22);
	vec2 id = floor(q);
	float seed = fract(52.982 * fract(dot(id, vec2(0.06711, 0.00584))));
	vec2 center = vec2(0.2 + 0.6 * seed, 0.2 + 0.6 * fract(seed * 13.0));
	vec2 delta = (fract(q) - center) / vec2(1.42, 1.18);
	float radius = 0.016 + 0.032 * fract(seed * 5.0);
	float rim = 1.0 - smoothstep(0.0, 0.013, abs(length(delta) - radius));
	float glint = 1.0 - smoothstep(0.0, radius * 0.72, length(delta + radius * 0.42));
	float twinkle = 0.55 + 0.45 * sin(t * 2.4 + seed * 19.0);
	return (rim * 0.32 + glint * 0.78) * smoothstep(0.18, 0.68, seed) * twinkle;
}

vec3 render_ocean(vec2 p, float shore_depth, float t, bool is_pool) {
	// Swell rays and refracted intersecting caustics adapted from Aquarium's water shader.
	float x = p.x - p.y * 0.28 + 0.07 * sin(p.y * 2.1 + t * 0.85);
	float rays = sin(x * 4.8 + sin(x * 3.5 + t * 0.9)) + 0.6 * sin(x * 12.5 + t * 0.65);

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
		caustic_tint = mix(vec3(0.04, 0.14, 0.18), secondary.rgb * 0.22, 0.45);
		foam_col = vec3(0.84, 0.97, 1.0);
	} else if (neon) {
		deep_col = vec3(0.014, 0.12, 0.30);
		shallow_col = vec3(0.02, 0.52, 0.68);
		caustic_tint = vec3(0.02, 0.14, 0.19);
		foam_col = vec3(0.56, 0.92, 0.96);
	} else if (dark_mode) {
		deep_col = vec3(0.016, 0.15, 0.36);
		shallow_col = vec3(0.02, 0.58, 0.75);
		caustic_tint = vec3(0.02, 0.12, 0.16);
		foam_col = vec3(0.76, 0.97, 1.0);
	} else {
		deep_col = vec3(0.02, 0.23, 0.49);
		shallow_col = vec3(0.03, 0.68, 0.84);
		caustic_tint = vec3(0.03, 0.13, 0.16);
		foam_col = vec3(0.86, 0.99, 1.0);
	}

	float shallow_mix = exp(-3.4 * max(shore_depth, 0.0));
	vec3 body = mix(deep_col, shallow_col, shallow_mix);
	body += vec3(0.0, 0.032, 0.055) * (0.5 + 0.5 * rays);
	body += vec3(0.01, 0.10, 0.15) * exp(-18.0 * max(shore_depth, 0.0));

	// Drifting intersecting caustic threads.
	vec2 q = p * vec2(4.4, 5.2) + sin(p.yx * 3.6 + t * 0.73);
	float folds = sin(q.x + t * 0.52) + sin(q.y - t * 0.61) + 0.55 * sin(q.x + q.y);
	float caustic = 1.0 - smoothstep(0.0, 0.44, abs(folds));
	body += caustic_tint * caustic * (0.55 + 0.45 * shallow_mix);

	if (bubbles) {
		body += ocean_sparkle(p, t) * vec3(0.62, 0.95, 1.0) * smoothstep(0.03, 0.22, shore_depth);
	}

	// Animated coastal surf foam hugging nearby island beaches.
	float tide = 0.016 * sin(t * 2.0 + p.x * 3.2 - p.y * 2.6) + 0.008 * cos(t * 1.3 - p.x * 5.4 + p.y * 4.1);
	float surf1 = 1.0 - smoothstep(0.0, 0.032, abs(shore_depth - (0.025 + tide)));
	float surf2 = 1.0 - smoothstep(0.0, 0.024, abs(shore_depth - (0.115 - tide * 0.85)));
	body = mix(body, foam_col, surf1 * 0.68 + surf2 * 0.26);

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
	vec3 sand = mix(wet_sand, beach_sand, smoothstep(0.06, 0.145, land_edge));
	sand += vec3(0.032) * fine_sand;

	float elevation = smoothstep(0.22, 0.55, inland) * 0.55 + hill * 0.35 + canopy * 0.22;
	vec3 foliage = mix(flora_low, flora_high, clamp(elevation, 0.0, 1.0));
	// Soft sunlit ridge highlight on elevated inland pockets.
	foliage += vec3(0.03, 0.055, 0.025) * smoothstep(0.62, 0.88, hill) * smoothstep(0.22, 0.42, inland);

	float flora_mask = smoothstep(0.17, 0.23, inland);
	vec3 land = mix(sand, foliage, flora_mask);

	// Soft top-left sunlit coastal bevel + subtle inland contour shadow.
	float shore_highlight = 1.0 - smoothstep(0.0, 0.038, abs(land_edge - 0.085));
	land += vec3(0.065, 0.06, 0.038) * shore_highlight * (neon ? 0.55 : 0.9);
	float ridge = 1.0 - smoothstep(0.0, 0.024, abs(inland - 0.205));
	land *= 1.0 - 0.085 * ridge;
	return land;
}

void fragment() {
	vec2 p = UV * float(side);
	vec2 local = fract(p);
	ivec2 cell = min(ivec2(floor(p)), ivec2(side - 1));
	int idx = cell.y * side + cell.x;
	int region = region_at(cell);
	float pixel = max(fwidth(p.x), 0.002);
	float t = animate_water ? TIME : 0.0;

	bool is_pool = pool_flags[idx] != 0;
	float sea_t = clamp(sea_levels[idx], 0.0, 1.0);
	float coast_inset = 0.065;

	vec3 color;
	float is_water_pixel = 0.0;

	if (region == 1) {
		// Sea square: smooth shore distance to any adjacent Island cell.
		float shore = glass_edge(cell, 1, local, 0.14, 0.08) + coast_inset;
		vec3 water_col = render_ocean(p, shore, t, is_pool);

		// Soft warm drop-shadow cast by adjacent islands into the shallow water.
		float cast_shadow = 1.0 - smoothstep(coast_inset, coast_inset + 0.12, shore);
		water_col *= 1.0 - 0.16 * cast_shadow;

		if (sea_t < 0.995) {
			// Flooding transition: expanding water ripple from edges inward.
			float dist_center = length(local - 0.5) * 1.42;
			float reveal = smoothstep(sea_t * 1.18 - 0.14, sea_t * 1.18 + 0.04, 1.0 - dist_center);
			vec3 old_land = render_island(p, 0.26, t);
			float ring = 1.0 - smoothstep(0.0, 0.11, abs(reveal - 0.5));
			color = mix(old_land, water_col, reveal);
			color = mix(color, vec3(0.82, 0.98, 1.0), ring * (neon ? 0.45 : 0.72));
			is_water_pixel = reveal;
		} else {
			color = water_col;
			is_water_pixel = 1.0;
		}
	} else {
		// Island square: smooth connected land contour with curved coastlines.
		float land_edge = glass_edge(cell, 0, local, 0.28, 0.16);
		float tide = 0.012 * sin(t * 2.0 + p.x * 3.2 - p.y * 2.6);
		float land_mask = smoothstep(coast_inset - pixel, coast_inset + pixel, land_edge + tide * 0.35);

		vec3 land_col = render_island(p, land_edge, t);
		// Shallow turquoise surf around the curved corners outside the beach.
		float outer_shore = max(0.0, coast_inset - land_edge);
		vec3 corner_water = render_ocean(p, outer_shore, t, false);
		corner_water *= 0.88 + 0.12 * smoothstep(0.0, coast_inset, outer_shore);
		// Crisp white surf line right where the wave kisses the beach.
		float beach_foam = 1.0 - smoothstep(0.0, 0.028 + pixel, abs((land_edge + tide * 0.35) - coast_inset));
		vec3 beach_foam_col = neon ? vec3(0.62, 0.94, 0.98) : vec3(0.90, 0.99, 1.0);

		vec3 base_land = mix(corner_water, land_col, land_mask);
		base_land = mix(base_land, beach_foam_col, beach_foam * (neon ? 0.52 : 0.72));

		if (sea_t > 0.005) {
			// Draining transition: island rising smoothly out of the sea.
			float dist_center = length(local - 0.5) * 1.42;
			float reveal = smoothstep((1.0 - sea_t) * 1.18 - 0.14, (1.0 - sea_t) * 1.18 + 0.04, 1.0 - dist_center);
			vec3 old_water = render_ocean(p, 0.25, t, false);
			float ring = 1.0 - smoothstep(0.0, 0.11, abs(reveal - 0.5));
			color = mix(old_water, base_land, reveal);
			color = mix(color, vec3(0.84, 0.98, 1.0), ring * (neon ? 0.45 : 0.72));
			is_water_pixel = 1.0 - reveal * land_mask;
		} else {
			color = base_land;
			is_water_pixel = 1.0 - land_mask;
		}
	}

	// Crisp subtle survey grid lines so players can count exact island sizes at a glance.
	vec2 seam = min(local, 1.0 - local);
	float grid = 1.0 - smoothstep(0.004, 0.004 + pixel * 1.1, min(seam.x, seam.y));
	vec3 water_grid = neon ? vec3(0.42, 0.85, 0.96) : vec3(0.68, 0.93, 1.0);
	vec3 land_grid = custom_palette ? mix(paper.rgb * 0.4, primary.rgb, 0.5) : vec3(0.08, 0.22, 0.24);
	color = mix(color, mix(land_grid, water_grid, is_water_pixel), grid * (is_water_pixel > 0.5 ? 0.28 : 0.22));

	// Subtle glass board edge bevel around the entire chart.
	vec2 board_edge = min(UV, 1.0 - UV) * float(side);
	float outer_vignette = smoothstep(0.0, 0.18, min(board_edge.x, board_edge.y));
	color *= 0.88 + 0.12 * outer_vignette;

	COLOR = vec4(color, 1.0);
}
