shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D walls : filter_nearest, repeat_disable;
uniform vec2 reach_uv;

float open_wall_path(vec2 from_uv, vec2 to_uv) {
	ivec2 extent = textureSize(walls, 0);
	vec2 start = clamp(from_uv * vec2(extent), vec2(0.0), vec2(extent) - vec2(0.0001));
	vec2 finish = clamp(to_uv * vec2(extent), vec2(0.0), vec2(extent) - vec2(0.0001));
	vec2 delta = finish - start;
	ivec2 cell = ivec2(floor(start));
	ivec2 last = ivec2(floor(finish));
	ivec2 step_direction = ivec2(sign(delta));
	vec2 inverse_delta = 1.0 / max(abs(delta), vec2(0.000001));
	vec2 boundary = vec2(cell) + step(vec2(0.0), delta);
	vec2 next_crossing = abs(boundary - start) * inverse_delta;
	if (step_direction.x == 0) { next_crossing.x = 1e20; }
	if (step_direction.y == 0) { next_crossing.y = 1e20; }
	for (int i = 0; i < 64; i++) {
		if (all(equal(cell, last))) {
			return 1.0;
		}
		if (next_crossing.x < next_crossing.y) {
			cell.x += step_direction.x;
			next_crossing.x += inverse_delta.x;
		} else if (next_crossing.y < next_crossing.x) {
			cell.y += step_direction.y;
			next_crossing.y += inverse_delta.y;
		} else {
			cell += step_direction;
			next_crossing += inverse_delta;
		}
		// Endpoints may belong to a receiver or a wall-mounted effect; preserve
		// their existing midpoint treatment and block walls between them.
		if (all(equal(cell, last))) {
			return 1.0;
		}
		if (texelFetch(walls, cell, 0).a >= 0.98) {
			return 0.0;
		}
	}
	return 0.0;
}

vec3 wave_sample(vec3 light, vec2 uv, vec2 offset) {
	vec2 point = uv + offset;
	if (any(lessThan(point, vec2(0.0))) || any(greaterThan(point, vec2(1.0)))) {
		return vec3(0.0);
	}
	if (max(light.r, max(light.g, light.b)) <= 0.00001) {
		return light;
	}
	float wall = texture(walls, uv + offset * 0.55).a;
	return light * (1.0 - smoothstep(0.72, 0.99, wall)) * open_wall_path(uv, point);
}

void fragment() {
	vec3 light = texture(TEXTURE, UV).rgb * 0.35;
	for (int ray = 0; ray < 8; ray++) {
		float angle = float(ray) * TAU / 8.0;
		vec2 direction = vec2(cos(angle), sin(angle)) * reach_uv;
		vec2 near_offset = direction * 0.25;
		vec2 middle_offset = direction * 0.53;
		vec2 far_offset = direction * 0.83;
		light += wave_sample(texture(TEXTURE, UV + near_offset).rgb, UV, near_offset) * 0.11;
		light += wave_sample(texture(TEXTURE, UV + middle_offset).rgb, UV, middle_offset) * 0.068;
		light += wave_sample(texture(TEXTURE, UV + far_offset).rgb, UV, far_offset) * 0.032;
	}
	COLOR = vec4(light * 0.68, 1.0);
}
