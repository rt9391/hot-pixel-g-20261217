shader_type canvas_item;
render_mode unshaded, blend_disabled;

#include "Trace.gdshaderinc"

uniform sampler2D reflectors : filter_nearest, repeat_disable;
uniform sampler2D reflected_energy : filter_nearest, repeat_disable;
uniform int reflector_count;
uniform int field_band_count;
uniform float actor_height;
uniform bool enable_indirect = true;
const int MAX_REFLECTORS = 20;

vec3 indirect_light(vec3 position, vec3 normal) {
	vec3 sum = vec3(0.0);
	for (int i = 0; i < MAX_REFLECTORS; i++) {
		if (i >= reflector_count) {
			break;
		}
		vec4 emitter = texelFetch(reflectors, ivec2(i, 0), 0);
		vec3 delta = emitter.xyz - position;
		float distance = length(delta);
		if (distance >= emitter.w || distance < 2.0) {
			continue;
		}
		vec3 direction = delta / distance;
		vec3 surface_normal = texelFetch(reflectors, ivec2(i, 2), 0).xyz;
		float weight = max(0.0, dot(-direction, surface_normal)) * max(0.0, dot(direction, normal));
		if (weight < 0.003) {
			continue;
		}
		vec3 radiance = texelFetch(reflected_energy, ivec2(i, 0), 0).rgb;
		if (dot(radiance, radiance) > 0.000004) {
			sum += radiance * weight * light_falloff(distance, emitter.w) * visibility_to(position, emitter.xyz);
		}
	}
	return sum;
}

vec3 surface_transport(vec3 position, int first, bool elevated) {
	vec3 transport = vec3(0.0);
	for (int channel = 0; channel < 3; channel++) {
		int index = first + channel;
		if (index >= emitter_count) {
			break;
		}
		if (!elevated && texelFetch(emitters, ivec2(index, 2), 0).r < 0.5) {
			continue;
		}
		vec3 source = texelFetch(emitters, ivec2(index, 0), 0).xyz;
		float radius = texelFetch(emitters, ivec2(index, 1), 0).a;
		float distance = length(source - position);
		if (distance >= 0.25 && distance < radius) {
			transport[channel] = light_falloff(distance, radius) * light_visibility(position, source, radius, true);
		}
	}
	return transport;
}

void fragment() {
	float row = UV.y * float(field_band_count);
	int band = min(field_band_count - 1, int(row));
	vec2 field_uv = vec2(UV.x, fract(row));
	vec2 world = field_bounds.xy + field_uv * field_bounds.zw;
	vec3 result = vec3(0.0);
	if (band < 4) {
		bool elevated = (band % 2) == 1;
		vec3 position = vec3(world, elevated ? actor_height : 1.0);
		vec3 normal = elevated ? normalize(vec3(-0.1, 0.32, 0.55)) : vec3(0.0, 0.0, 1.0);
		if (band < 2) {
			result = direct_light(position, normal, true);
		} else if (enable_indirect) {
			result = indirect_light(position, normal);
		}
	} else {
		// One RGB band stores shadowed attenuation for three lights.
		int transport_bands = (field_band_count - 4) / 2;
		int group = band - 4;
		bool elevated = group < transport_bands;
		result = surface_transport(vec3(world, elevated ? actor_height : 1.0), (group % transport_bands) * 3, elevated);
	}
	COLOR = vec4(result, 1.0);
}
