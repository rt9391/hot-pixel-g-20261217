uniform vec2 hot_contact = vec2(1.0, 0.0);

float hot_contact_alpha(sampler2D atlas, vec2 uv, vec2 pixel, float alpha) {
	if (hot_scene_light_settings.x < 0.5) {
		return alpha;
	}
#ifdef HOT_CAMP_GI
	return 0.0;
#else
	float feather = hot_contact.y;
	if (feather > 0.0 && alpha > 0.0) {
		float center = texture(atlas, uv).a;
		vec2 offset = pixel * feather;
		float average = center * 0.28 + 0.18 * (
			texture(atlas, uv + vec2(offset.x, 0.0)).a +
			texture(atlas, uv - vec2(offset.x, 0.0)).a +
			texture(atlas, uv + vec2(0.0, offset.y)).a +
			texture(atlas, uv - vec2(0.0, offset.y)).a);
		// Feather inward so a neighboring animation frame cannot add opacity.
		alpha *= min(average / max(center, 0.001), 1.0);
	}
	float strength = hot_contact.x;
	if (hot_scene_light_settings.x > 2.5) {
		strength = min(strength * 1.65, 1.0);
	}
	return alpha * strength;
#endif
}
