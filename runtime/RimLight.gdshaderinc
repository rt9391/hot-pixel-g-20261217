uniform float hot_rim_strength : hint_range(0.0, 1.0);
uniform vec2 hot_rim_foot = vec2(0.0);

float hot_rim_texel(sampler2D atlas, ivec2 coord, ivec2 low, ivec2 high) {
	if (any(lessThan(coord, low)) || any(greaterThan(coord, high))) {
		return 0.0;
	}
	return texelFetch(atlas, coord, 0).a;
}

float hot_rim_alpha(sampler2D atlas, vec2 pixel, ivec2 low, ivec2 high) {
	ivec2 base = ivec2(floor(pixel));
	vec2 blend = fract(pixel);
	float a = hot_rim_texel(atlas, base, low, high);
	float b = hot_rim_texel(atlas, base + ivec2(1, 0), low, high);
	float c = hot_rim_texel(atlas, base + ivec2(0, 1), low, high);
	float d = hot_rim_texel(atlas, base + ivec2(1, 1), low, high);
	return mix(mix(a, b, blend.x), mix(c, d, blend.x), blend.y);
}

vec3 hot_apply_rim(vec3 body, float final_alpha, sampler2D atlas, vec2 raw_uv, vec2 low, vec2 high) {
	if (hot_scene_light_settings.x < 2.5 || hot_rc_bounds.z <= 0.0 || hot_rim_strength <= 0.0) {
		return body;
	}
	ivec2 size = textureSize(atlas, 0);
	// Differentiate before applying the pivot correction.
	vec2 atlas_pixel = raw_uv * vec2(size);
	vec2 atlas_dx = dFdx(atlas_pixel);
	vec2 atlas_dy = dFdy(atlas_pixel);
	atlas_pixel -= vec2(0.5);
	vec2 world_dx = dFdx(hot_world_fragment);
	vec2 world_dy = dFdy(hot_world_fragment);
	// Register the edge kernel to the nearest output pixel of the sprite pivot.
	// Only the UV sample moves; the world position, geometry and lighting stay continuous.
	float world_det = world_dx.x * world_dy.y - world_dx.y * world_dy.x;
	if (abs(world_det) > 0.000001) {
		vec2 local = hot_world_fragment - hot_world_foot;
		vec2 screen_delta = vec2(local.x * world_dy.y - local.y * world_dy.x,
			world_dx.x * local.y - world_dx.y * local.x) / world_det;
		vec2 correction = vec2(0.5) - fract(screen_delta + vec2(0.0001));
		atlas_pixel += atlas_dx * correction.x + atlas_dy * correction.y;
	}
	if (final_alpha <= 0.05) {
		return body;
	}
	ivec2 first = clamp(ivec2(floor(low * vec2(size) + vec2(0.01))), ivec2(0), size - 1);
	ivec2 last = clamp(ivec2(floor(high * vec2(size) - vec2(0.01))), first, size - 1);
	float center = hot_rim_alpha(atlas, atlas_pixel, first, last);
	float left = hot_rim_alpha(atlas, atlas_pixel - vec2(1.2, 0.0), first, last);
	float right = hot_rim_alpha(atlas, atlas_pixel + vec2(1.2, 0.0), first, last);
	float top = hot_rim_alpha(atlas, atlas_pixel - vec2(0.0, 1.2), first, last);
	float bottom = hot_rim_alpha(atlas, atlas_pixel + vec2(0.0, 1.2), first, last);
	vec2 outward = vec2(left - right, top - bottom);
	float edge = smoothstep(0.12, 0.76, center - min(min(left, right), min(top, bottom))) * smoothstep(0.05, 0.42, final_alpha);
	float det = atlas_dx.x * atlas_dy.y - atlas_dx.y * atlas_dy.x;
	if (abs(det) <= 0.000001) {
		return body;
	}
	vec2 screen_edge = vec2(atlas_dy.y * outward.x - atlas_dy.x * outward.y,
		atlas_dx.x * outward.y - atlas_dx.y * outward.x) / det;
	vec2 world_edge = world_dx * screen_edge.x + world_dy * screen_edge.y;
	if (edge <= 0.0 || dot(world_edge, world_edge) <= 0.000001) {
		return body;
	}
	vec2 normal = normalize(world_edge);
	vec2 sample_position = hot_rc_receiver_position();
	if (hot_upright_scenery) {
		sample_position += normal * 8.0;
	}
	vec2 light_uv = hot_radiance_uv(sample_position);
	float border = min(min(light_uv.x, light_uv.y), min(1.0 - light_uv.x, 1.0 - light_uv.y));
	vec3 incoming = vec3(0.0);
	vec2 directional_energy = vec2(0.0);
	float total_energy = 0.0;
	for (int quadrant = 0; quadrant < 4; quadrant++) {
		vec2 quadrant_uv = vec2(float(quadrant % 2), float(quadrant / 2));
		vec4 sector = hot_radiance_sector(light_uv, quadrant_uv);
		vec2 direction = hot_radiance_direction(sector, quadrant);
		float facing = max(dot(normal, direction), 0.0);
		vec3 radiance = sector.rgb * 0.25;
		float energy = dot(radiance, HOT_RC_DIRECTION_LUMA);
		directional_energy += energy * direction;
		total_energy += energy;
		incoming += radiance * facing * facing;
	}
	float power = max(incoming.r, max(incoming.g, incoming.b));
	if (power <= 0.02) {
		return body;
	}
	float coherence = length(directional_energy);
	float toward_key = dot(normal, directional_energy) / max(0.001, coherence);
	float direction_mask = smoothstep(0.08, 0.37, coherence / max(0.001, total_energy)) *
		smoothstep(0.06, 0.76, toward_key);
	float mask = edge * direction_mask * smoothstep(0.02, 0.18, power) * smoothstep(0.0, 0.055, border);
	float ground_mask = 1.0;
	if (hot_front_edge.y > 0.0 || hot_rim_foot.y > 0.0) {
		// Convert one atlas texel to world distance, independent of camera zoom.
		float world_per_texel = sqrt(abs(world_det / det));
		// The RC footprint extends past the painted base. Use its inner front band.
		float contact_y = hot_world_foot.y + (hot_rim_foot.y > 0.0 ? hot_rim_foot.x : hot_front_edge.x + 0.4 * hot_front_edge.y);
		float height_pixels = (contact_y - hot_world_fragment.y) / max(world_per_texel, 0.0001);
		ground_mask = smoothstep(2.0, 6.0, height_pixels);
	}
	vec3 highlight = incoming * (hot_rim_strength * mask * ground_mask / (1.0 + 2.0 * power));
	return pow(pow(max(body, vec3(0.0)), vec3(2.2)) + highlight, vec3(1.0 / 2.2));
}
