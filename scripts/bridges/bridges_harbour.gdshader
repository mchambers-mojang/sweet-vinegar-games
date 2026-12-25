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

// Cross two softer, rotated wave patterns in the open water between piers.
float harbour_caustics(vec2 uv, float phase) {
	vec2 p = uv * 5.0;
	vec2 warp = 0.42 * vec2(
		sin(p.y * 1.45 + phase * 0.44) + 0.5 * cos(p.x * 1.15 - phase * 0.31),
		cos(p.x * 1.38 - phase * 0.39) + 0.5 * sin(p.y * 1.22 + phase * 0.35)
	);
	vec2 p1 = p * 1.35 + warp;
	float w1 = abs(sin(p1.x + phase * 0.34) + sin(p1.y - phase * 0.38));
	mat2 rot = mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80));
	vec2 p2 = (rot * p) * 1.75 - warp * 0.75;
	float w2 = abs(sin(p2.x - phase * 0.29) + sin(p2.y + phase * 0.33));
	return 0.62 * pow(1.0 - smoothstep(0.0, 0.85, w1), 2.3)
			+ 0.48 * pow(1.0 - smoothstep(0.0, 0.82, w2), 2.5);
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

	float ray_glow = organic_water_rays(UV, phase * 0.7) * (0.30 + 0.70 * sunlit);
	float caustics = harbour_caustics(UV, phase);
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
