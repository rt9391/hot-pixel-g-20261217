uniform sampler2D height_map : filter_nearest, repeat_disable;
uniform sampler2D emitters : filter_nearest, repeat_disable;
uniform vec4 field_bounds;
uniform float cell_size;
uniform int emitter_count;
const int MAX_EMITTERS = 16;
const int MAX_RAY_CELLS = 112;

float visibility_to(vec3 start, vec3 end) {
	vec2 p = (start.xy - field_bounds.xy) / cell_size;
	vec2 q = (end.xy - field_bounds.xy) / cell_size;
	vec2 travel = q - p;
	ivec2 cell = ivec2(floor(p));
	ivec2 final_cell = ivec2(floor(q));
	ivec2 stride = ivec2(sign(travel));
	vec2 next_edge = vec2(cell) + max(sign(travel), vec2(0.0));
	vec2 gap = abs(next_edge - p);
	vec2 stride_time = 1.0 / max(abs(travel), vec2(0.00001));
	vec2 next_time = mix(vec2(10000.0), gap * stride_time, step(vec2(0.00001), abs(travel)));
	ivec2 extent = textureSize(height_map, 0);
	float entry = 0.0;
	float visible = 1.0;
	for (int i = 0; i < MAX_RAY_CELLS; i++) {
		float exit_time = min(next_time.x, next_time.y);
		if (all(equal(cell, final_cell)) || entry >= 1.0) {
			break;
		}
		if (i > 0 && all(greaterThanEqual(cell, ivec2(0))) && all(lessThan(cell, extent))) {
			vec3 blockers = texelFetch(height_map, cell, 0).rgb;
			float z = min(mix(start.z, end.z, entry), mix(start.z, end.z, min(exit_time, 1.0)));
			if (blockers.r > z + 0.7) {
				return 0.0;
			}
			if (blockers.g > z + 0.7) {
				// Crossing several cells of a single footprint should only attenuate once.
				visible = min(visible, 1.0 - clamp(blockers.b, 0.0, 1.0));
			}
		}
		bvec2 cross_edge = lessThanEqual(next_time, vec2(exit_time + 0.000001));
		cell += ivec2(cross_edge) * stride;
		next_time += vec2(cross_edge) * stride_time;
		entry = exit_time;
	}
	return visible;
}

float light_falloff(float distance, float radius) {
	float edge = max(0.0, 1.0 - distance / radius);
	return edge * edge;
}

float light_visibility(vec3 position, vec3 source, float radius, bool soft) {
	float visible = visibility_to(position, source);
	if (soft) {
		vec2 delta = source.xy - position.xy;
		vec2 across = vec2(-delta.y, delta.x) / max(length(delta), 1.0);
		vec3 spread = vec3(across * clamp(radius * 0.034, 2.0, 7.5), 0.0);
		visible = visible * 0.46 + 0.27 * visibility_to(position, source - spread)
			+ 0.27 * visibility_to(position, source + spread);
	}
	return visible;
}

vec3 direct_light(vec3 position, vec3 normal, bool soft) {
	vec3 sum = vec3(0.0);
	for (int i = 0; i < MAX_EMITTERS; i++) {
		if (i >= emitter_count) {
			break;
		}
		if (texelFetch(emitters, ivec2(i, 2), 0).r < 0.5) {
			continue;
		}
		vec4 light = texelFetch(emitters, ivec2(i, 0), 0);
		vec4 tint_radius = texelFetch(emitters, ivec2(i, 1), 0);
		vec3 delta = light.xyz - position;
		float distance = length(delta);
		if (distance < 0.25 || distance >= tint_radius.a) {
			continue;
		}
		float facing = max(0.0, dot(normal, delta / distance));
		if (facing <= 0.001) {
			continue;
		}
		float visible = light_visibility(position, light.xyz, tint_radius.a, soft);
		sum += tint_radius.rgb * light.w * facing * visible * light_falloff(distance, tint_radius.a);
	}
	return sum;
}
