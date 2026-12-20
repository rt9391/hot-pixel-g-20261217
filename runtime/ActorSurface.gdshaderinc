global uniform sampler2D hot_scene_emitters : filter_nearest, repeat_disable;
global uniform int hot_scene_emitter_count;
global uniform float hot_actor_height;
uniform bool hot_swordsman_receiver = false;
uniform bool hot_scenery_receiver = false;
uniform bool hot_height_debug = false;
varying vec4 hot_actor_axes;
varying float hot_actor_pixel_y;

#ifdef HOT_ACTOR_MATERIAL
uniform sampler2D hot_material_mask : filter_nearest, repeat_disable;
uniform float hot_material_highlight : hint_range(0.0, 1.0) = 1.0;
#endif

float hot_surface_height(sampler2D art, vec2 sprite_uv, vec2 pixel, vec2 low, vec2 high, vec3 normal) {
	float contact_y = hot_world_foot.y + (hot_front_edge.y > 0.0 ? hot_front_edge.x : 0.0);
	float rise = max(contact_y - hot_world_fragment.y, 0.0);
	float relief = 0.0;
	if (hot_receiver_height > 0.5 || hot_upright_scenery || hot_front_edge.y > 0.0) {
		float silhouette = 0.0;
		vec2 down = vec2(0.0, sign(hot_actor_pixel_y) * pixel.y);
		for (int tap = 1; tap <= 4; tap++) {
			float distance_px = float(tap * tap * 2);
			vec2 probe = sprite_uv + down * distance_px;
			if (probe.y < low.y || probe.y > high.y || textureLod(art, probe, 0.0).a < 0.32) {
				break;
			}
			silhouette = distance_px * abs(hot_actor_pixel_y);
		}
		// Sprite columns and normals estimate volume around the object's contact plane.
		relief = min(silhouette, 28.0) * 0.24;
		rise = hot_swordsman_receiver ? max(rise, 0.24 * hot_actor_height) : rise;
	} else {
		rise = 0.0;
	}
#ifdef HOT_WALL_FACE
	rise = max(rise, hot_wall_drop * abs(hot_actor_pixel_y) * 0.62);
#endif
	float bevel = 4.0 * (clamp(normal.z, 0.0, 1.0) - 0.75);
	return clamp(rise + relief + bevel, 0.0, 64.0);
}

vec3 hot_actor_color(vec3 original, vec3 albedo, vec3 sprite_normal, vec3 properties,
		sampler2D art, vec2 sprite_uv, vec2 pixel, vec2 low, vec2 high, inout float indirect_share) {
	bool radiance_mode = hot_scene_light_settings.x > 2.5;
	float height = 0.0;
	if (radiance_mode || hot_height_debug) {
		height = hot_surface_height(art, sprite_uv, pixel, low, high, sprite_normal);
	}
	if (hot_height_debug) {
		return vec3(height / 64.0);
	}
	if (hot_scene_light_settings.x < 0.5) {
		return original;
	}
	mat2 axes = mat2(hot_actor_axes.xy, hot_actor_axes.zw);
	float normal_strength = hot_swordsman_receiver ? 1.40 : 1.0;
	if (!hot_swordsman_receiver && hot_scene_light_settings.x > 2.5) {
		normal_strength = hot_scenery_receiver ? 1.35 : 1.23;
	}
	vec3 normal = normalize(vec3(axes * (sprite_normal.xy * normal_strength), sprite_normal.z));
	bool elevated = hot_receiver_height > 0.5;
	vec2 uv = hot_light_uv(elevated ? hot_world_foot : hot_world_fragment);
	vec3 position = vec3(hot_world_fragment, elevated ? hot_actor_height : 1.0);
	vec3 direct = vec3(0.0);
	vec3 specular = vec3(0.0);
#ifdef HOT_ACTOR_MATERIAL
	float roughness = properties.g;
	// Pixel filtering and interpolated frames can mix metal into neighboring cloth.
	float metal_mask = smoothstep(0.40, 0.90, properties.b);
	float dielectric = 0.009 * (1.0 - smoothstep(0.60, 0.86, roughness));
	float gloss = mix(dielectric, 0.24, metal_mask) * hot_material_highlight * properties.r;
	float exponent = mix(30.0, 88.0, metal_mask) * (1.0 - 0.65 * roughness);
	float value = max(albedo.r, max(albedo.g, albedo.b));
	vec3 paint_tint = clamp(albedo / max(value, 0.15), vec3(0.0), vec3(1.0));
	vec3 highlight_tint = mix(vec3(1.0), paint_tint, 0.65 * metal_mask);
#else
	float gloss = hot_scenery_receiver ? 0.055 : 0.004;
	float exponent = 17.0;
	vec3 highlight_tint = vec3(1.0);
#endif
	vec3 eye = vec3(0.0, 0.0, 1.0);
	if (radiance_mode) {
		if (hot_rc_bounds.z <= 0.0) {
			return original;
		}
		vec2 receiver = hot_rc_receiver_position();
		vec2 rc_uv = hot_radiance_uv(receiver);
		vec4 moments[4];
		vec4 total = vec4(0.0);
		for (int i=0;i<4;i++) {
			moments[i] = hot_key_sector(receiver,vec2(float(i%2),float(i/2)));
			total += moments[i];
		}
		vec4 key = hot_key_light(total);
		vec2 to_key = key.xy * key.z;
		vec3 key_vector = vec3(to_key * vec2(1.0, 1.34), hot_key_height(total) - height);
		vec3 key_direction = key_vector / max(length(key_vector), 0.01);
		vec3 diffuse_rc = vec3(0.0);
		vec3 specular_rc = vec3(0.0);
		vec2 sky_axis = vec2(cos(hot_sky.a),sin(hot_sky.a));
		float directional_contrast = hot_swordsman_receiver ? 1.75 : 2.15;
		for (int quadrant = 0; quadrant < 4; quadrant++) {
			vec2 tile = vec2(float(quadrant % 2), float(quadrant / 2));
			vec4 sector = hot_radiance_sector(rc_uv, tile);
			vec2 sector_direction = hot_radiance_direction(sector, quadrant);
			float match_key = key.w * smoothstep(0.42, 0.94, dot(sector_direction, key.xy));
			vec3 direction = normalize(mix(normalize(vec3(sector_direction, 0.48)), key_direction, match_key));
			vec3 radiance = sector.rgb * 0.25;
			float facing = max(dot(normal, direction), 0.0);
			// Hold the flat response steady while giving tilted surfaces more contrast.
			float flat_response = mix(max(direction.z, 0.0), 0.43, match_key * 0.35);
			float response = clamp(0.90 + (facing - flat_response) * directional_contrast, 0.19, 1.85);
			if (elevated && !hot_scenery_receiver) {
				// A broad sky illuminates more of a curved body than a point source.
				float skylit = max(0.,dot(sector_direction,sky_axis));
				response += max(0.,.72-response)*skylit*(1.-match_key);
				// A raised surface can see past its own shadow on the contact plane.
				float share = smoothstep(.40,.83,skylit)*smoothstep(1.,15.,height)
					*(1.-smoothstep(.02,.2,match_key));
				if (share > 0.) {
					vec2 reach = sky_axis * clamp(height*.64,12.,32.) / hot_rc_bounds.zw;
					vec3 front = hot_radiance_sector(rc_uv+reach,tile).rgb*.25;
					radiance += clamp(front-radiance,vec3(0.),hot_sky.rgb*.6)*share;
				}
			}
			diffuse_rc += radiance * response;
#ifdef HOT_GROUND_SURFACE
			if (hot_ground_wet >= 0.0) {
				vec4 field = moments[quadrant];
				vec3 other = sector.rgb;
				vec3 fire = hot_floor_fire(rc_uv,tile,other,field);
				float floor_spec = hot_floor_specular(normal, sector_direction, field, exponent);
				vec3 spec = .25*(other*floor_spec + fire);
				specular_rc += spec * highlight_tint * (2.0 * gloss);
				continue;
			}
#endif
			float spec_weight;
			vec3 light = hot_sector_light(sector_direction,moments[quadrant],height,spec_weight);
			float nh = clamp(dot(normal, normalize(eye + light)), 0.0, 1.0);
			float spec_facing = max(dot(normal,light),0.0);
#ifdef HOT_ACTOR_MATERIAL
			// Broad sky sectors contribute less glint than a localized source.
			spec_facing *= mix(0.32, 1.0, spec_weight);
#endif
			specular_rc += radiance * highlight_tint * (2.0 * spec_facing * gloss * pow(nh, exponent));
		}
		vec3 incident = texture(hot_rc_direct, rc_uv).rgb;
		vec3 bounced = max(texture(hot_rc_texture, rc_uv).rgb - incident, vec3(0.0));
		if (hot_rc_has_local_light) {
			vec2 light_step = vec2(3.0) / hot_rc_bounds.zw;
			vec3 nearby = texture(hot_rc_local_light, rc_uv).rgb;
			float center = dot(nearby, HOT_RC_DIRECTION_LUMA);
			vec2 gradient = vec2(
				dot(texture(hot_rc_local_light, rc_uv + vec2(light_step.x, 0.0)).rgb, HOT_RC_DIRECTION_LUMA) - center,
				dot(texture(hot_rc_local_light, rc_uv + vec2(0.0, light_step.y)).rgb, HOT_RC_DIRECTION_LUMA) - center);
			vec3 wave_direction = normalize(vec3(gradient, max(center * 0.22, 0.02)));
			diffuse_rc += nearby * clamp(0.90 + (dot(normal, wave_direction) - wave_direction.z) * directional_contrast, 0.19, 1.85);
		}
#ifdef HOT_PALACE_FLOOR
		// The stone already receives the polished floor lobe. Its authored
		// tilt otherwise adds a second, displaced highlight from player fill.
		specular_rc = vec3(0.0);
#endif
		return hot_radiance_color(original, albedo, rc_uv, diffuse_rc, bounced,
			specular_rc / (1.0 + length(specular_rc)), normal, hot_scenery_receiver ? 0.72 : 0.0, height, indirect_share);
	}
	float first_band = elevated ? 4.0 : 4.0 + (hot_scene_light_settings.w - 4.0) * 0.5;
	for (int first = 0; first < hot_scene_emitter_count; first += 3) {
		vec3 transport = hot_light_band(uv, first_band + float(first / 3));
		for (int channel = 0; channel < 3; channel++) {
			int index = first + channel;
			if (index < hot_scene_emitter_count && transport[channel] > 0.0001) {
				vec2 receivers = texelFetch(hot_scene_emitters, ivec2(index, 2), 0).rg;
				float receiver = hot_swordsman_receiver ? receivers.g : receivers.r;
				if (receiver < 0.5) {
					continue;
				}
				vec4 light = texelFetch(hot_scene_emitters, ivec2(index, 0), 0);
				vec3 delta = light.xyz - position;
				vec3 direction = delta / max(length(delta), 0.25);
				float facing = max(0.0, dot(normal, direction));
				vec3 tint = texelFetch(hot_scene_emitters, ivec2(index, 1), 0).rgb;
				vec3 irradiance = tint * light.w * facing * transport[channel];
#ifdef HOT_ACTOR_MATERIAL
				if (facing > 0.001 && normal.z > 0.0 && gloss > 0.0) {
					vec3 halfway = normalize(eye + direction);
					float nh = clamp(dot(normal, halfway), 0.0, 1.0);
					specular += irradiance * highlight_tint * (gloss * pow(nh, exponent));
				}
#endif
				direct += irradiance;
			}
		}
	}
#ifdef HOT_ACTOR_MATERIAL
	float peak = max(specular.r, max(specular.g, specular.b));
	specular /= 1.0 + 0.75 * peak;
#endif
	vec3 base_light = hot_scenery_receiver ? hot_light_band(uv, hot_receiver_height) : direct;
	return hot_shade_surface(original, albedo, uv, base_light, specular);
}
