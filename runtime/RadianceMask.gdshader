shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;

uniform vec3 radiance = vec3(1.0);
uniform bool blocker = false;

void fragment() {
	vec4 texel = texture(TEXTURE, UV);
	if (blocker) {
		float occupied = smoothstep(0.32, 0.64, texel.a);
		COLOR = vec4(radiance * occupied, occupied);
	} else {
		float value = max(texel.r, max(texel.g, texel.b));
		vec3 texel_hue = texel.rgb / max(value, 0.02);
		float coverage = texel.a * smoothstep(0.055, 0.68, value);
		COLOR = vec4(radiance * mix(vec3(1.0), texel_hue, 0.40) * coverage, 0.0);
	}
}
