shader_type canvas_item;
render_mode unshaded;

uniform vec2 dimensions;
uniform vec4 tint : source_color;
uniform bool neon;
uniform bool custom_palette;
uniform vec4 paper : source_color;
uniform vec4 primary : source_color;
uniform vec4 secondary : source_color;

#include "res://shaders/organic_water.gdshaderinc"

void fragment() {
	// One continuous reflection across the chart, independent of board size.
	float rays = organic_water_rays(UV, 0.0);
	float glint = organic_water_caustics(UV, 0.0, vec2(17.0, 23.0));
	float light = clamp(1.0 - dot(UV, vec2(0.34, 0.76)) + 0.23 * (rays - 0.5), 0.0, 1.0);
	vec3 deep = tint.rgb;
	vec3 shallow = neon ? vec3(0.018, 0.40, 0.47) : vec3(0.035, 0.46, 0.54);
	vec3 ink = vec3(0.53, 0.88, 0.94);
	if (custom_palette) {
		deep = paper.rgb;
		shallow = mix(paper.rgb, primary.rgb, 0.12);
		ink = primary.rgb;
	}
	vec3 water = mix(deep, shallow, light);
	water = mix(water, ink, glint * (0.035 + 0.055 * light));

	vec2 p = UV * dimensions;
	vec2 dist = abs(fract(p + 0.5) - 0.5);
	float px = max(fwidth(p.x), 0.001);
	float seam = 1.0 - smoothstep(0.0, px, min(dist.x, dist.y));
	float cross = 1.0 - smoothstep(0.045, 0.045 + px, max(dist.x, dist.y));
	water = mix(water, ink, seam * (0.34 + 0.34 * cross));

	vec2 q = abs(UV - 0.5) - 0.47;
	float edge = 0.03 - length(max(q, 0.0)) - min(max(q.x, q.y), 0.0);
	water *= 0.78 + 0.22 * smoothstep(0.0, 0.045, edge);
	COLOR = vec4(water, smoothstep(0.0, fwidth(UV.x), edge));
}
