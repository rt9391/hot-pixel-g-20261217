	if (hot_scene_light_settings.x > 2.5) {
		vec3 shape = texture(TEXTURE, UV).rgb;
		float level = max(shape.r, max(shape.g, shape.b));
		float filament = smoothstep(0.60, 0.94, level);
		float fringe = smoothstep(0.035, 0.61, level);
		vec3 tint = LIGHTNING_TINT;
		tint /= max(0.01, max(tint.r, max(tint.g, tint.b)));
		bool blue = tint.b > 0.9 && tint.r < 0.15;
		vec3 edge = blue ? vec3(0.015, 0.47, 1.0) : mix(vec3(0.05), tint, 0.96);
		vec3 hot = mix(vec3(1.0), tint, 0.08);
		vec3 glow = edge * (0.34 * fringe + 0.12 * level);
		vec3 glow_core = mix(glow, hot * 1.14, filament) * LIGHTNING_FADE;
		COLOR.rgb = max(COLOR.rgb, glow_core) + edge * (0.22 * fringe * (1.0 - filament) * LIGHTNING_FADE);
	}
