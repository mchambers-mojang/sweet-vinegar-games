shader_type canvas_item;
render_mode unshaded;

uniform vec4 background : source_color;
uniform bool light_mode = false;
uniform bool custom_palette = false;
uniform bool animate_water = true;

#include "res://shaders/organic_water.gdshaderinc"

void fragment() {
	vec4 scenery = texture(TEXTURE, UV);
	float t = animate_water ? TIME : 0.0;
	float depth = 1.0 - UV.y;
	// Broad aerial sunlight and spacious drifting ocean caustic sheen across the backdrop.
	float beam = (UV.x + 0.65 * UV.y) / (1.0 + 0.45 * UV.y);
	float rays = sin(beam * 10.0 + sin(beam * 17.0 + t * 0.28));
	rays += 0.40 * sin(beam * 28.0 + t * 0.20);
	float sunlight = pow(depth, 2.6) * (0.94 + 0.13 * rays);
	float shimmer = organic_water_caustics(UV, t * 0.55, vec2(7.0, 12.0)) * 0.45;

	vec3 ocean;
	if (custom_palette) {
		ocean = background.rgb;
		float lift = light_mode ? -0.035 : 0.045;
		ocean += vec3(lift * 0.7, lift * 1.0, lift * 1.15) * (0.35 * sunlight + 0.25 * shimmer);
		scenery.a *= 0.32;
		scenery.rgb = mix(scenery.rgb, background.rgb * (light_mode ? 0.72 : 1.35), 0.65);
	} else if (light_mode) {
		ocean = mix(background.rgb, vec3(0.72, 0.91, 0.96), 0.30 + 0.56 * sunlight);
		ocean += vec3(0.03, 0.07, 0.08) * shimmer * depth;
		ocean -= vec3(0.12, 0.05, 0.02) * pow(UV.y, 5.0);
		scenery.rgb = mix(scenery.rgb, vec3(0.42, 0.72, 0.80), 0.68);
		scenery.a *= 0.30;
	} else {
		ocean = mix(background.rgb, vec3(0.014, 0.082, 0.165), 0.80);
		ocean += vec3(0.0, 0.19, 0.22) * sunlight;
		ocean += vec3(0.01, 0.055, 0.07) * shimmer * (0.3 + 0.7 * depth);
		ocean += vec3(0.0, 0.08, 0.10) * smoothstep(0.72, 1.0, UV.y);
	}
	COLOR = vec4(mix(ocean, scenery.rgb, scenery.a), 1.0);
}
