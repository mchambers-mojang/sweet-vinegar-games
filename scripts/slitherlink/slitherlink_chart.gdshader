shader_type canvas_item;
render_mode unshaded;

uniform vec2 dimensions = vec2(1.0, 1.0);
uniform vec4 tint : source_color = vec4(0.10, 0.13, 0.28, 1.0);
uniform bool neon = false;
uniform bool dark_mode = true;
uniform bool uses_glow = false;
uniform bool custom_palette = false;
uniform int grid_size = 5;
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

float star_dust(vec2 uv, float density, float px) {
	vec2 g = uv * density;
	vec2 cell = floor(g);
	vec2 f = fract(g);
	float rnd = hash21(cell + vec2(17.3, 41.7));
	if (rnd < 0.84) {
		return 0.0;
	}
	vec2 offset = vec2(hash21(cell + vec2(3.1, 9.7)), hash21(cell + vec2(27.5, 11.3)));
	vec2 center = 0.20 + offset * 0.60;
	float d = length(f - center);
	float radius = mix(0.045, 0.085, fract(rnd * 19.3));
	float core = 1.0 - smoothstep(radius * 0.35, radius + px * density * 0.8, d);
	return core * mix(0.45, 1.0, fract(rnd * 7.1));
}

void fragment() {
	float px = max(fwidth(UV.x), 0.0015);
	float outer_d = sd_rounded_box(UV - 0.5, vec2(0.5), 0.030);
	float alpha = 1.0 - smoothstep(-px, px, outer_d);
	float inward = max(0.0, -outer_d);

	// Calm astronomical drafting radial light & perimeter vignette (completely static).
	float center_glow = clamp(1.0 - length((UV - vec2(0.36, 0.28)) * vec2(1.02, 1.08)) * 0.86, 0.0, 1.0);
	float vignette = smoothstep(0.88, 0.16, length((UV - 0.5) * vec2(1.12, 1.12)));
	float paper_tooth = (vnoise(UV * 38.0 + vec2(4.3, 8.1)) - 0.5) * 0.012
			+ (vnoise(UV * 11.0 + vec2(2.1, 6.7)) - 0.5) * 0.010;

	vec3 bg_center;
	vec3 bg_edge;
	vec3 draft_line;
	vec3 star_col;
	vec3 lip_col;

	if (custom_palette) {
		if (dark_mode) {
			vec3 base = min(paper.rgb, vec3(0.20));
			bg_center = base * 1.12 + mix(vec3(0.018, 0.024, 0.055), primary.rgb * 0.09, 0.45);
			bg_edge = base * 0.56 + vec3(0.008, 0.010, 0.024);
			draft_line = mix(primary.rgb, secondary.rgb, 0.35) * 0.48;
			star_col = mix(vec3(0.88, 0.92, 1.0), primary.rgb, 0.35);
			lip_col = mix(primary.rgb, secondary.rgb, 0.40) * 0.38;
		} else {
			vec3 base = clamp(paper.rgb, vec3(0.82), vec3(0.99));
			bg_center = mix(base, vec3(0.985, 0.990, 0.998), 0.36);
			bg_edge = mix(base, primary.rgb, 0.085);
			draft_line = mix(primary.rgb, vec3(0.18, 0.32, 0.54), 0.45);
			star_col = mix(primary.rgb, vec3(0.25, 0.40, 0.65), 0.5);
			lip_col = mix(primary.rgb, base, 0.55);
		}
	} else if (neon) {
		bg_center = vec3(0.058, 0.088, 0.205);
		bg_edge = vec3(0.024, 0.036, 0.096);
		draft_line = vec3(0.32, 0.46, 0.78);
		star_col = vec3(0.76, 0.85, 1.00);
		lip_col = vec3(0.22, 0.58, 0.72);
	} else if (dark_mode) {
		bg_center = vec3(0.082, 0.118, 0.242);
		bg_edge = vec3(0.042, 0.060, 0.138);
		draft_line = vec3(0.42, 0.54, 0.82);
		star_col = vec3(0.88, 0.92, 1.00);
		lip_col = vec3(0.48, 0.56, 0.80);
	} else {
		// Sunlit drafting vellum / crisp cyanotype blueprint plate.
		bg_center = vec3(0.962, 0.973, 0.990);
		bg_edge = vec3(0.882, 0.916, 0.960);
		draft_line = vec3(0.25, 0.41, 0.66);
		star_col = vec3(0.32, 0.48, 0.72);
		lip_col = vec3(0.45, 0.59, 0.79);
	}

	vec3 col = mix(bg_edge, bg_center, clamp(vignette * 0.72 + center_glow * 0.28, 0.0, 1.0));
	col += paper_tooth;

	// Whisper-faint concentric celestial astrolabe arcs (keeps 9x9 Expert clean & noise-free).
	vec2 astro_center = vec2(0.50, 0.48);
	float r = length(UV - astro_center);
	float ring1 = 1.0 - smoothstep(0.0, px * 1.45, abs(r - 0.24));
	float ring2 = 1.0 - smoothstep(0.0, px * 1.45, abs(r - 0.42));
	float cross_h = (1.0 - smoothstep(0.0, px * 1.35, abs(UV.y - 0.50)))
			* smoothstep(0.06, 0.14, abs(UV.x - 0.50)) * (1.0 - smoothstep(0.42, 0.47, abs(UV.x - 0.50)));
	float cross_v = (1.0 - smoothstep(0.0, px * 1.35, abs(UV.x - 0.50)))
			* smoothstep(0.06, 0.14, abs(UV.y - 0.50)) * (1.0 - smoothstep(0.42, 0.47, abs(UV.y - 0.50)));
	float astro_lines = clamp((ring1 + ring2) * 0.75 + (cross_h + cross_v) * 0.42, 0.0, 1.0);
	float astro_alpha = dark_mode ? (uses_glow ? 0.075 : 0.090) : 0.065;
	col = mix(col, draft_line, astro_lines * astro_alpha);

	// Faint hairline inset blueprint border frame with tiny corner compass ticks.
	float frame_d = sd_rounded_box(UV - 0.5, vec2(0.472), 0.018);
	float frame_line = 1.0 - smoothstep(0.0, px * 1.45, abs(frame_d));
	col = mix(col, draft_line, frame_line * (dark_mode ? 0.18 : 0.16));

	// Subtle starlight dust on dark skies; faint drafting stipple omitted on bright vellum.
	if (dark_mode) {
		// Suppress stars slightly toward the dense clue interior on larger boards.
		float density_fade = grid_size >= 7 ? 0.65 : 1.0;
		float stars = star_dust(UV, 11.0, px) * 0.85 + star_dust(UV + vec2(0.37, 0.61), 19.0, px) * 0.55;
		col += star_col * stars * (uses_glow ? 0.095 : 0.125) * density_fade;
	}

	// Soft outer tray edge AO + upper-left metallic bevel sheen.
	col *= (dark_mode ? 0.88 : 0.96) + (dark_mode ? 0.12 : 0.04) * smoothstep(0.0, 0.042, inward);
	float lip = 1.0 - smoothstep(0.0, px * 2.2, abs(inward - px * 1.8));
	float slope = dot(UV, vec2(0.34, 0.66));
	col = mix(col, lip_col, lip * (0.62 - 0.36 * slope) * (dark_mode ? 0.44 : 0.40));

	// Keep glow-enabled modes safely below WorldEnvironment's 0.8 HDR bloom threshold.
	if (uses_glow) {
		col = min(col, vec3(0.56));
	}

	COLOR = vec4(col, alpha);
}
