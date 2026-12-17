shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;

uniform int sample_pairs = 4;
uniform float energy_scale = 1.0;

void fragment() {
	vec3 result = vec3(0.0);
	for (int y = 0; y < sample_pairs; y++) {
		for (int x = 0; x < sample_pairs; x++) {
			vec2 offset = vec2(float(x), float(y)) * 2.0 + 1.0 - float(sample_pairs);
			result += texture(TEXTURE, UV + offset * TEXTURE_PIXEL_SIZE).rgb;
		}
	}
	COLOR = vec4(result * energy_scale / float(sample_pairs * sample_pairs), 0.0);
}
