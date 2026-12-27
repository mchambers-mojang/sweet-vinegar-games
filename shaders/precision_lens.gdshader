shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform vec2 source_uv;
uniform vec2 source_size;
uniform vec2 lens_size;
uniform vec2 focus_center;
uniform vec2 focus_size;

void fragment() {
	vec2 p = UV * lens_size;
	vec3 ink = vec3(0.025, 0.045, 0.085);
	vec3 paper = COLOR.rgb;
	vec3 board = texture(screen_texture, source_uv + UV * source_size).rgb;

	// Two-tone corner marks stay legible over both clues and blank cells.
	vec2 corner = abs(p - focus_center) - focus_size * 0.5 + 5.0;
	float mark = max(abs(max(corner.x, corner.y)), -min(corner.x, corner.y) - 8.0);
	board = mix(board, ink, 1.0 - smoothstep(1.75, 2.5, mark));
	board = mix(board, paper, 1.0 - smoothstep(0.55, 1.25, mark));

	vec2 edge = abs(p - lens_size * 0.5) - lens_size * 0.5 + 15.0;
	float inset = 15.0 - length(max(edge, vec2(0.0)));
	vec3 rim = mix(ink, paper, 1.0 - smoothstep(0.65, 1.35, abs(inset - 2.5)));
	COLOR = vec4(mix(rim, board, smoothstep(4.0, 5.0, inset)), smoothstep(0.0, 1.0, inset));
}
