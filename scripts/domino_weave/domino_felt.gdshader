shader_type canvas_item;
render_mode unshaded;

uniform vec2 dimensions = vec2(5.0, 4.0);
uniform vec4 tint : source_color = vec4(0.10, 0.16, 0.18, 1.0);
uniform bool neon = false;
uniform bool dark_mode = true;
uniform bool uses_glow = false;
uniform bool custom_palette = false;
uniform bool reduce_motion = false;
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

void fragment() {
	vec2 dims = max(dimensions, vec2(1.0));
	float min_dim = min(dims.x, dims.y);
	vec2 p = UV * dims;
	vec2 half_ext = dims * 0.5;
	vec2 centered = (UV - 0.5) * dims;
	float corner_r = min_dim * 0.036;
	vec2 q = abs(centered) - (half_ext - vec2(corner_r));
	float dist = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - corner_r;
	float pixel = max(fwidth(p.x), 0.002);
	float alpha = 1.0 - smoothstep(-pixel, pixel, dist);
	float inward = max(0.0, -dist);

	// Soft upper-left overhead tabletop lamp pool + natural felt nap mottling.
	float lamp_d = length((UV - vec2(0.30, 0.22)) * vec2(0.92, 1.10));
	float lamp = clamp(1.0 - lamp_d * 0.86, 0.0, 1.0);
	lamp = lamp * lamp * (3.0 - 2.0 * lamp);

	float nap = fbm(p * 1.35 + vec2(3.7, 8.2));
	float linen_h = vnoise(vec2(p.x * 8.0, p.y * 36.0) + vec2(2.1, 7.4)) - 0.5;
	float linen_v = vnoise(vec2(p.x * 36.0, p.y * 8.0) + vec2(9.3, 4.1)) - 0.5;
	float felt_wool = vnoise(p * 26.0 + vec2(5.1, 2.9)) - 0.5;
	float micro_nap = vnoise(p * 64.0 + vec2(11.3, 1.7)) - 0.5;

	// Fine woven wool-twill baize grain (isotropic in cell units, fine enough to avoid coarse checks).
	float warp = sin(p.x * 132.0 + sin(p.y * 18.0) * 0.40);
	float weft = sin(p.y * 132.0 + sin(p.x * 18.0) * 0.40);
	float twill = 0.5 + 0.5 * sin((p.x + p.y) * 92.0);
	float weave = (warp * 0.34 + weft * 0.34) * (0.65 + 0.35 * twill) + (linen_h + linen_v) * 0.52;

	vec3 felt_deep;
	vec3 felt_mid;
	vec3 felt_lit;
	vec3 stitch_col;
	vec3 lip_col;
	float weave_strength;

	if (custom_palette) {
		if (dark_mode) {
			vec3 base = min(paper.rgb, vec3(0.24));
			felt_deep = mix(base * 0.72 + vec3(0.015, 0.022, 0.030), vec3(0.024, 0.044, 0.058), 0.35);
			felt_mid = mix(base * 1.18 + vec3(0.032, 0.048, 0.060), primary.rgb * 0.16, 0.24);
			felt_lit = mix(felt_mid * 1.32 + vec3(0.030, 0.038, 0.042), mix(primary.rgb, secondary.rgb, 0.40) * 0.26, 0.28);
			stitch_col = mix(primary.rgb, secondary.rgb, 0.35) * 0.46;
			lip_col = mix(primary.rgb, vec3(0.75, 0.85, 0.90), 0.35) * 0.34;
			weave_strength = 0.012;
		} else {
			// Heritage mid-slate woven felt harmonizing with custom light primary/paper so ivory dominoes pop cleanly.
			vec3 slate_base = mix(vec3(0.18, 0.25, 0.31), primary.rgb * 0.65 + vec3(0.09, 0.12, 0.15), 0.56);
			felt_deep = slate_base * 0.76;
			felt_mid = mix(slate_base, paper.rgb * 0.44, 0.18);
			felt_lit = mix(felt_mid * 1.24, paper.rgb * 0.64, 0.22);
			stitch_col = mix(paper.rgb, secondary.rgb, 0.30) * 0.72;
			lip_col = mix(paper.rgb, vec3(0.92, 0.95, 0.98), 0.45) * 0.38;
			weave_strength = 0.017;
		}
	} else if (neon) {
		// Nocturnal slate-emerald club felt calibrated well below ACES 0.8 bloom threshold.
		felt_deep = vec3(0.022, 0.056, 0.084);
		felt_mid = vec3(0.042, 0.102, 0.136);
		felt_lit = vec3(0.068, 0.156, 0.194);
		stitch_col = vec3(0.18, 0.46, 0.50);
		lip_col = vec3(0.20, 0.50, 0.55);
		weave_strength = 0.012;
	} else if (dark_mode) {
		// Warm twilight billiard baize with understated brass-sage stitching.
		felt_deep = vec3(0.058, 0.098, 0.094);
		felt_mid = vec3(0.096, 0.158, 0.146);
		felt_lit = vec3(0.148, 0.228, 0.205);
		stitch_col = vec3(0.45, 0.56, 0.48);
		lip_col = vec3(0.42, 0.56, 0.50);
		weave_strength = 0.015;
	} else {
		// Classic sunlit heirloom sage-emerald parlour felt — warm, tactile, high contrast for ivory tiles.
		felt_deep = vec3(0.135, 0.238, 0.206);
		felt_mid = vec3(0.196, 0.332, 0.284);
		felt_lit = vec3(0.278, 0.432, 0.365);
		stitch_col = vec3(0.66, 0.72, 0.56);
		lip_col = vec3(0.68, 0.78, 0.66);
		weave_strength = 0.018;
	}

	vec3 col = mix(felt_deep, felt_mid, clamp(0.28 + 0.56 * nap, 0.0, 1.0));
	col = mix(col, felt_lit, lamp * 0.68);
	col += weave * weave_strength;
	col += felt_wool * (weave_strength * 1.45);
	col += micro_nap * (weave_strength * 0.95);

	// Subtle perimeter stitched piping inlaid inside the tabletop rail.
	float stitch_band = 1.0 - smoothstep(0.0, 1.45 * pixel, abs(inward - 0.068));
	float perim_coord = (abs(centered.x) / half_ext.x > abs(centered.y) / half_ext.y) ? p.y : p.x;
	float stitch_dash = smoothstep(0.28, 0.42, fract(perim_coord * 5.2))
			* (1.0 - smoothstep(0.76, 0.88, fract(perim_coord * 5.2)));
	col = mix(col, stitch_col, stitch_band * stitch_dash * 0.36);

	// Soft recessed vignette shadow beneath the tabletop frame rail + top-left inner catchlight.
	float rail_ao = 0.76 + 0.24 * smoothstep(0.0, 0.26, inward);
	float vignette = 1.0 - 0.20 * smoothstep(0.28, 0.96, length(UV - 0.5) * 1.38);
	col *= rail_ao * vignette;

	float lip = 1.0 - smoothstep(0.0, 2.1 * pixel, abs(inward - 2.0 * pixel));
	float slope = dot(UV, vec2(0.32, 0.68));
	col += lip_col * lip * (0.78 - 0.52 * slope);

	// Keep bloom-enabled modes safely below WorldEnvironment's 0.8 HDR bloom threshold.
	if (uses_glow) {
		col = min(col, vec3(0.54));
	}

	COLOR = vec4(col, alpha);
}
