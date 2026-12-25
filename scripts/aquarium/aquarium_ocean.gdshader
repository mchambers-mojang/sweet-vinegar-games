shader_type canvas_item;
render_mode unshaded;

uniform vec4 background : source_color;
uniform bool light_mode;

void fragment() {
	vec4 reef = texture(TEXTURE, UV);
	float depth = 1.0 - UV.y;
	float beam = (UV.x + 0.8 * UV.y) / (1.0 + 0.55 * UV.y);
	float rays = sin(beam * 11.0 + sin(beam * 19.0 + TIME * 0.30));
	rays += 0.45 * sin(beam * 31.0 + TIME * 0.22);
	float sunlight = pow(depth, 3.2) * (0.95 + 0.14 * rays);
	vec3 ocean;
	if (light_mode) {
		ocean = mix(background.rgb, vec3(0.72, 0.91, 0.96), 0.3 + 0.65 * sunlight);
		ocean -= vec3(0.37, 0.15, 0.07) * pow(UV.y, 5.0);
		reef.rgb = mix(reef.rgb, vec3(0.02, 0.31, 0.44), 0.45);
		reef.a *= 0.6;
	} else {
		ocean = mix(background.rgb, vec3(0.012, 0.085, 0.17), 0.80);
		ocean += vec3(0.0, 0.22, 0.24) * sunlight;
		ocean += vec3(0.0, 0.09, 0.11) * smoothstep(0.73, 1.0, UV.y);
	}
	COLOR = vec4(mix(ocean, reef.rgb, reef.a), 1.0);
}
