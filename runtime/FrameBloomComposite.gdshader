shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;

uniform sampler2D bloom_atlas : filter_linear, repeat_disable;
uniform vec2 bloom_origin;
uniform vec2 bloom_x;
uniform vec2 bloom_y;
uniform float bloom_strength = 0.28;

void fragment() {
	vec2 uv = bloom_origin + UV.x * bloom_x + UV.y * bloom_y;
	vec3 halo = vec3(0.0);
	if (all(greaterThanEqual(uv, vec2(0.0))) && all(lessThanEqual(uv, vec2(1.0)))) {
		halo = texture(bloom_atlas, uv).rgb * bloom_strength;
	}
	COLOR = vec4(halo, 0.0);
}
