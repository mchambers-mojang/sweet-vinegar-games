shader_type spatial;
render_mode unshaded;

uniform bool long_side = false;
uniform bool goal = false;
varying vec3 local;
varying float height_on_table;

void vertex() {
	local = VERTEX;
	height_on_table = ((MODEL_MATRIX * vec4(VERTEX, 1.0)).z - 12.0) * -sign(INV_VIEW_MATRIX[1].z);
}

void fragment() {
	float along = long_side ? local.z : local.x;
	float across = long_side ? local.x : local.z;
	float edge = (goal ? 0.2 : 0.25) - abs(across);
	float end = (long_side ? 9.0 : (goal ? 3.0 : 1.75)) - abs(along);
	float bevel = min(edge, end);
	vec3 pink = vec3(1.0, 0.045, 0.16);
	vec3 aqua = vec3(0.015, 0.55, 1.0);
	vec3 team = mix(pink, aqua, smoothstep(-2.0, 2.0, height_on_table));
	vec3 ice = vec3(0.55, 0.68, 0.98);
	float depth = local.y / (goal ? 0.8 : 0.75);
	vec3 rail = vec3(0.012, 0.014, 0.052) + team * 0.075;
	if (depth > 0.999) {
		float shine = fract(0.49 * along + across * 0.7);
		rail += team * (0.1 + 0.15 * shine);
		rail *= 0.23 + 0.77 * smoothstep(0.05, 0.14, bevel);
		rail += team * 0.92 * (1.0 - smoothstep(0.018, 0.059, bevel));
		rail += ice * 0.42 * (1.0 - smoothstep(0.0, 0.035, abs(bevel - 0.045)));
		// Diamond sights set into the cushion at regular bank points.
		float sight = abs(fract(along / 2.0) - 0.5) * 2.0 + abs(across) * 1.6;
		rail += (team + ice) * (1.0 - smoothstep(0.09, 0.15, sight));
	} else {
		rail *= 0.4 + 0.6 * smoothstep(-1.0, 1.0, depth);
		rail += team * 0.26 * smoothstep(0.82, 1.0, depth);
	}
	if (goal) {
		float stripe = abs(fract(along * 2.0 + local.y * 0.8) - 0.5);
		rail = team * (0.15 + 0.35 * stripe + 0.38 * smoothstep(-0.5, 1.0, depth));
		rail += (team * 1.25 + 0.35) * (1.0 - smoothstep(0.025, 0.085, abs(across)));
		rail += ice * (1.0 - smoothstep(0.04, 0.09, abs(end - 0.17)));
	}
	ALBEDO = rail;
}
