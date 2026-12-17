shader_type canvas_item;

uniform float soft_start = 0.2;
uniform float soft_end = 0.1;
uniform float threshold = 1.2;
uniform sampler2D title_field : filter_linear, repeat_disable;
uniform vec4 field_extent;
uniform vec2 art_center;
varying vec2 backdrop_position;

void vertex() {
	// Capture local coordinates before the renderer applies window scaling.
	backdrop_position = VERTEX;
}

void fragment() {
	float transition = smoothstep(threshold - soft_start, threshold + soft_end, COLOR.r);
	vec3 light = vec3(0.0);
	if (field_extent.z > 0.0) {
		vec2 position = (backdrop_position - field_extent.xy) / field_extent.zw;
		float edge = min(min(position.x, position.y), min(1.0 - position.x, 1.0 - position.y));
		vec3 radiance = max(texture(title_field, position).rgb, vec3(0.0));
		float distance_in_frame = length(backdrop_position - art_center) / field_extent.z;
		float local_light = 1.0 - smoothstep(0.08, 0.56, distance_in_frame);
		light = (radiance / (vec3(1.0) + radiance)) * (0.34 * local_light * smoothstep(0.0, 0.13, edge));
	}
	COLOR = vec4(light, transition);
}
