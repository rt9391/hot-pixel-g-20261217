shader_type canvas_item;
render_mode unshaded, blend_disabled;

#include "Trace.gdshaderinc"

uniform sampler2D reflectors : filter_nearest, repeat_disable;
uniform int reflector_count;

void fragment() {
	int index = int(FRAGCOORD.x);
	vec3 radiosity = vec3(0.0);
	if (index < reflector_count) {
		vec4 sample_position = texelFetch(reflectors, ivec2(index, 0), 0);
		vec4 reflectance = texelFetch(reflectors, ivec2(index, 1), 0);
		vec3 normal = texelFetch(reflectors, ivec2(index, 2), 0).xyz;
		radiosity = direct_light(sample_position.xyz, normal, false) * reflectance.rgb * reflectance.a;
	}
	COLOR = vec4(radiosity, 1.0);
}
