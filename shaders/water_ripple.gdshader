shader_type canvas_item;

// Water surface ripple — expanding rings from touch/drag points
// Inspired by classic water ripple effects (SM64 portal style)

uniform sampler2D screen_texture : hint_screen_texture, filter_linear;
uniform vec2 ring_centers[3];
uniform float ring_ages[3];    // Fraction of lifetime elapsed
uniform int active_rings;

void fragment() {
    vec2 uv = SCREEN_UV;
    vec2 total_offset = vec2(0.0);

    for (int i = 0; i < 3; i++) {
        if (i >= active_rings) break;
        float age = ring_ages[i];
        vec2 diff = (uv - ring_centers[i]) / SCREEN_PIXEL_SIZE;
        float dist = length(diff);
        // Smoothly cross zero at the crest; limit refraction to about one pixel per ring.
        float x = (dist - age * 90.0) / 18.0;
        float wave = x * exp(-x * x) * (1.0 - smoothstep(0.0, 1.0, age));
        total_offset += diff / max(dist, 1.0) * wave * 2.5;
    }

    COLOR = texture(screen_texture, uv + total_offset * SCREEN_PIXEL_SIZE);
}
