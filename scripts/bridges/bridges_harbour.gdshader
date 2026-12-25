shader_type canvas_item;
render_mode unshaded;

uniform vec2 dimensions = vec2(1.0, 1.0);
uniform vec4 tint : source_color = vec4(0.06, 0.33, 0.44, 1.0);
uniform bool neon = false;
uniform bool dark_mode = true;
uniform bool uses_glow = false;
uniform bool custom_palette = false;
uniform bool animate_water = true;
uniform float water_time = 0.0;
uniform int side = 7;
uniform vec4 paper : source_color = vec4(0.06, 0.06, 0.14, 1.0);
uniform vec4 primary : source_color = vec4(0.0, 1.0, 1.0, 1.0);
uniform vec4 secondary : source_color = vec4(1.0, 0.2, 0.9, 1.0);

#include "res://shaders/organic_water.gdshaderinc"

// Broad pools of light keep the dotted routes distinct from the water.
float harbour_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = _water_hash2(i).x;
	float b = _water_hash2(i + vec2(1.0, 0.0)).x;
	float c = _water_hash2(i + vec2(0.0, 1.0)).x;
	float d = _water_hash2(i + vec2(1.0, 1.0)).x;
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float harbour_layer(vec2 p, float t) {
	vec2 n = floor(p);
	vec2 f = fract(p);
	float nearest = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 rnd = _water_hash2(n + g);
			vec2 pt = g + 0.5 + 0.34 * sin(t * 0.55 + 6.28318 * rnd);
			nearest = min(nearest, length(pt - f));
		}
	}
	return pow(clamp(nearest * 1.18, 0.0, 1.0), 3.0);
}

float harbour_caustics(vec2 uv, float t) {
	vec2 drift = vec2(t * 0.045, -t * 0.032);
	vec2 warp = vec2(
		harbour_noise(uv * 2.1 + drift + vec2(3.7, 1.2)) - 0.5,
		harbour_noise(uv * 2.1 - drift * 0.8 + vec2(8.3, 5.9)) - 0.5
	) * 0.55;
	vec2 p1 = uv * 2.9 + warp + drift * 1.4;
	float c1 = harbour_layer(p1, t * 0.85);
	mat2 rot = mat2(vec2(0.737, -0.675), vec2(0.675, 0.737));
	vec2 p2 = rot * (uv * (2.9 * 1.42) - warp * 0.7) + vec2(4.1, 7.3) - drift * 1.1;
	float c2 = harbour_layer(p2, t * 0.72 + 2.1);
	return clamp(c1 * 0.68 + c2 * 0.48, 0.0, 1.0);
}

float harbour_rays(vec2 uv, float t) {
	float x = uv.x - uv.y * 0.34 + 0.08 * sin(uv.y * 3.8 + t * 0.42);
	float slow_a = sin(x * 8.5 + sin(x * 4.2 + t * 0.34) * 1.1);
	float slow_b = sin(x * 15.0 - t * 0.26 + harbour_noise(uv * 3.0) * 1.4);
	return 0.5 + 0.32 * slow_a + 0.18 * slow_b;
}

void fragment() {
	// Concentric rounded harbour basin matching GlassBoard's tray radius.
	float corner_r = 0.028;
	vec2 q_box = abs(UV - 0.5) - (0.5 - corner_r);
	float dist = length(max(q_box, 0.0)) + min(max(q_box.x, q_box.y), 0.0) - corner_r;
	float pixel = max(fwidth(UV.x), 0.0015);
	float alpha = 1.0 - smoothstep(-pixel, pixel, dist);
	float inward = max(0.0, -dist);

	// Frozen at fixed artistic phase under Reduce Motion; driven at 30 Hz otherwise.
	float t = animate_water ? water_time : 0.0;
	float phase = t + 2.35;

	// Sunlit shallow harbour glow from upper-left fading into deeper channel water.
	float radial = length((UV - vec2(0.28, 0.20)) * vec2(0.95, 1.10));
	float sunlit = clamp(1.0 - radial * 0.85, 0.0, 1.0);

	float ray_glow = harbour_rays(UV, phase * 0.7) * (0.30 + 0.70 * sunlit);
	float caustics = harbour_caustics(UV, phase * 0.65);
	float sparkle = organic_water_bubbles(UV, phase * 0.8, 3.8, -0.10);

	vec3 deep_col;
	vec3 shallow_col;
	vec3 caustic_col;
	vec3 glint_col;
	vec3 lip_col;

	if (custom_palette) {
		if (dark_mode) {
			deep_col = mix(paper.rgb * 0.65, vec3(0.020, 0.082, 0.175), 0.52);
			shallow_col = mix(paper.rgb * 1.08, mix(vec3(0.030, 0.225, 0.330), primary.rgb * 0.34, 0.44), 0.58);
			caustic_col = mix(vec3(0.055, 0.145, 0.200), mix(primary.rgb, secondary.rgb, 0.28) * 0.19, 0.60);
			glint_col = mix(vec3(0.30, 0.46, 0.52), primary.rgb * 0.42, 0.52);
			lip_col = mix(primary.rgb, secondary.rgb, 0.35) * 0.36;
		} else {
			deep_col = mix(vec3(0.085, 0.255, 0.395), primary.rgb * 0.85 + vec3(0.04, 0.08, 0.12), 0.52);
			shallow_col = mix(vec3(0.170, 0.435, 0.575), mix(primary.rgb, paper.rgb, 0.34), 0.46);
			caustic_col = mix(vec3(0.13, 0.23, 0.27), mix(secondary.rgb, paper.rgb, 0.55) * 0.22, 0.40);
			glint_col = mix(vec3(0.45, 0.62, 0.68), paper.rgb * 0.55, 0.48);
			lip_col = mix(paper.rgb, vec3(0.85, 0.94, 0.98), 0.40) * 0.32;
		}
	} else if (neon) {
		deep_col = vec3(0.015, 0.072, 0.168);
		shallow_col = vec3(0.024, 0.245, 0.355);
		caustic_col = vec3(0.045, 0.195, 0.245);
		glint_col = vec3(0.260, 0.540, 0.600);
		lip_col = vec3(0.150, 0.460, 0.520);
	} else if (dark_mode) {
		deep_col = vec3(0.024, 0.108, 0.225);
		shallow_col = vec3(0.044, 0.310, 0.430);
		caustic_col = vec3(0.072, 0.230, 0.280);
		glint_col = vec3(0.400, 0.700, 0.760);
		lip_col = vec3(0.240, 0.540, 0.620);
	} else {
		deep_col = vec3(0.045, 0.245, 0.405);
		shallow_col = vec3(0.095, 0.470, 0.610);
		caustic_col = vec3(0.115, 0.255, 0.280);
		glint_col = vec3(0.540, 0.800, 0.850);
		lip_col = vec3(0.540, 0.790, 0.870);
	}

	vec3 col = mix(deep_col, shallow_col, sunlit * 0.76 + 0.10);
	col += caustic_col * (caustics * (0.52 + 0.48 * sunlit) + ray_glow * 0.18);
	col += glint_col * sparkle * 0.28 * (0.40 + 0.60 * sunlit);

	// Soft harbour quay depth shadow around the outer perimeter + upper-left rim sheen.
	float quay_ao = 0.80 + 0.20 * smoothstep(0.0, 0.075, inward);
	col *= quay_ao;
	float lip = 1.0 - smoothstep(0.0, 2.2 * pixel, abs(inward - 2.0 * pixel));
	float slope = dot(UV, vec2(0.32, 0.68));
	col += lip_col * lip * (0.85 - 0.55 * slope);

	// Keep glow-enabled modes safely below WorldEnvironment's 0.8 HDR bloom threshold.
	if (uses_glow) {
		col = min(col, vec3(0.62));
	}

	COLOR = vec4(col, alpha);
}
