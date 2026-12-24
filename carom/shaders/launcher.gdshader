shader_type spatial;
render_mode unshaded;

instance uniform vec4 team : source_color = vec4(0.2, 0.6, 1.0, 1.0);
uniform bool barrel = false;
uniform bool shot = false;
varying vec3 local;

void vertex() {
	local = VERTEX;
}

void fragment() {
	vec3 enamel = team.rgb;
	vec3 light = mix(enamel, vec3(1.0), 0.36);
	if (barrel) {
		float edge = abs(local.x) / 0.11;
		ALBEDO = enamel * (0.21 + 1.2 * (1.0 - edge));
		ALBEDO += light * (1.0 - smoothstep(0.01, 0.06, abs(local.z + 0.46)));
	} else {
		// A lens in a dark metal socket, echoed in the rounds it fires.
		vec2 p = shot ? NORMAL.xy : local.xz / 0.45;
		float r = length(p);
		vec2 shine = shot ? vec2(-0.33, 0.36) : vec2(-0.16, -0.19);
		float glint = length(p - shine);
		vec3 lens = enamel * (0.38 + 1.3 * (1.0 - smoothstep(0.0, 0.82, glint)));
		lens += light * (1.0 - smoothstep(0.0, shot ? 0.65 : 0.29, glint));
		lens += vec3(1.3) * (1.0 - smoothstep(0.06, shot ? 0.32 : 0.14, glint));
		if (shot) {
			ALBEDO = lens + enamel * smoothstep(0.65, 1.0, r);
		} else {
			vec3 metal = vec3(0.009, 0.012, 0.038) + enamel * 0.07;
			metal += enamel * 0.9 * (1.0 - smoothstep(0.04, 0.13, abs(r - 0.86)));
			metal += light * 0.48 * smoothstep(1.17, 1.29, r);
			ALBEDO = mix(lens, metal, smoothstep(0.52, 0.6, r));
		}
	}
}
