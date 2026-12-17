// COLOR already includes the authored frame, material tint, and animation opacity.
global uniform vec4 hot_scene_light_settings;
uniform bool hot_elemental_enabled = false;
uniform sampler2D hot_elemental_emission : filter_nearest, repeat_disable;
uniform bool hot_grenade = false;
uniform float hot_frame_gain = 1.0;
uniform float hot_frame_boost = 0.21;
uniform vec3 hot_frame_ink = vec3(1.0);
uniform float hot_frame_mask_gain = 0.0;
uniform bool hot_frame_fine_fire = false;
global uniform float hot_procedural_clock;

vec3 hot_frame_highlights(vec3 color) {
	vec3 positive = max(color, vec3(0.0));
	float peak = max(positive.r, max(positive.g, positive.b));
	float bright = smoothstep(0.22, 0.72, peak);
	return positive * (bright * (0.68 + 0.43 * bright));
}
