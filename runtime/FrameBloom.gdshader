shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D emitters : filter_linear, repeat_disable;
uniform sampler2D local_emitters : filter_linear, repeat_disable;
global uniform bool hot_rc_has_local_light;

vec3 highlight(vec2 coordinate) {
	vec3 energy = max(texture(emitters, coordinate).rgb, vec3(0.0));
	if (hot_rc_has_local_light) {
		energy += max(texture(local_emitters, coordinate).rgb, vec3(0.0));
	}
	float peak = max(energy.r, max(energy.g, energy.b));
	return energy * smoothstep(0.42, 1.58, peak) / (1.0 + 0.58 * peak);
}

void fragment() {
	vec2 cell = 1.0 / vec2(textureSize(emitters, 0));
	vec3 bloom = highlight(UV) * 0.20;
	bloom += highlight(UV + cell * vec2(2.0, 0.0)) * 0.13;
	bloom += highlight(UV - cell * vec2(2.0, 0.0)) * 0.13;
	bloom += highlight(UV + cell * vec2(0.0, 2.0)) * 0.13;
	bloom += highlight(UV - cell * vec2(0.0, 2.0)) * 0.13;
	bloom += highlight(UV + cell * vec2(3.5, 3.5)) * 0.07;
	bloom += highlight(UV + cell * vec2(-3.5, 3.5)) * 0.07;
	bloom += highlight(UV + cell * vec2(3.5, -3.5)) * 0.07;
	bloom += highlight(UV - cell * vec2(3.5, 3.5)) * 0.07;
	COLOR = vec4(bloom, 1.0);
}
