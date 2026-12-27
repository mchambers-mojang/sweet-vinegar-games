shader_type canvas_item;
render_mode unshaded;

uniform vec2 dimensions;
uniform vec4 tint : source_color;
uniform bool neon;
uniform bool custom_palette;
uniform vec4 paper : source_color;
uniform vec4 primary : source_color;
uniform vec4 secondary : source_color;

void fragment() {
	vec2 cell = UV * dimensions;
	vec2 p = fract(cell) - 0.5;
	float px = fwidth(cell.x);
	vec2 d = abs(p) - 0.355;
	float edge = 0.127 - length(max(d, 0.0)) - min(max(d.x, d.y), 0.0);
	float slope = dot(p, vec2(0.4, 0.72));
	vec3 glass = custom_palette ? paper.rgb : tint.rgb;
	vec3 rim = custom_palette ? mix(primary.rgb, secondary.rgb, UV.y) : vec3(0.46, 0.73, 1.0);
	vec3 surface = glass * (0.93 - 0.48 * slope - 0.26 * UV.y);
	float reflection = fract(dot(cell, vec2(0.41, 0.21)));
	float shine = smoothstep(0.05, 0.41, reflection) * (1.0 - smoothstep(0.41, 0.43, reflection));
	float bevel = 1.0 - smoothstep(0.0, px * 1.35, abs(edge - px * 1.4));
	float glint = (1.0 - smoothstep(0.0, px, abs(p.y + 0.406))) * (1.0 - smoothstep(0.16, 0.33, abs(p.x + 0.09)));
	surface += rim * (0.04 * shine + (0.31 - 0.32 * slope) * bevel + glint * 0.27) * (neon ? 0.68 : 1.0);
	COLOR = vec4(surface, smoothstep(0.0, px, edge));
}
