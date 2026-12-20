global uniform sampler2D hot_scene_light : filter_linear, repeat_disable;
global uniform vec4 hot_scene_light_bounds;
global uniform vec4 hot_scene_light_settings;
global uniform sampler2D hot_rc_texture : filter_linear, repeat_disable;
global uniform sampler2D hot_rc_direct : filter_linear, repeat_disable;
global uniform sampler2D hot_rc_directions : filter_linear, repeat_disable;
global uniform sampler2D hot_rc_local_light : filter_linear, repeat_disable;
global uniform bool hot_rc_has_local_light;
global uniform vec4 hot_rc_bounds;
global uniform vec2 hot_rc_probe_phase;
global uniform vec2 hot_rc_surface_detail;
global uniform sampler2D hot_floor_bounce : filter_linear, repeat_disable;
global uniform float hot_rc_shadow_contrast;
global uniform vec4 hot_cavern_key;
global uniform vec4 hot_sky;
global uniform bool hot_world_hdr;
vec3 hot_display_rgb(vec3 c) {
 c=max(c,vec3(0.));
 return mix(c*12.92,1.055*pow(c,vec3(1./2.4))-.055,step(vec3(.0031308),c));
}
vec3 hot_linear_rgb(vec3 c) {
 c=max(c,vec3(0.));
 return mix(c/12.92,pow((c+.055)/1.055,vec3(2.4)),step(vec3(.04045),c));
}
global uniform vec4 hot_key_bounds;
global uniform sampler2D hot_key_map : filter_linear, repeat_disable;

varying vec2 hot_world_fragment;
vec4 hot_key_sector(vec2 world,vec2 tile) {
	if (hot_rc_bounds.z<=0.0 || hot_sky.a==0.0) return vec4(0.0);
	vec2 uv=(world-hot_rc_bounds.xy)/hot_rc_bounds.zw;
	vec2 margin=1.0/vec2(textureSize(hot_key_map,0));
	return texture(hot_key_map,(tile+clamp(uv,margin,1.0-margin))*0.5);
}
float hot_key_height(vec4 field) {
	return mix(53.0,clamp(8192.0*field.a/max(field.b,.0001),1.0,112.0),smoothstep(.015,.48,field.b));
}
vec4 hot_key_light(vec4 field) {
	vec2 delta=field.xy*(128.0/max(field.z,0.0001));
	float d=length(delta);
	float confidence=smoothstep(0.015,0.48,field.z)*smoothstep(2.0,12.0,d);
	return vec4(delta/max(d,0.001),d,confidence);
}

vec3 hot_sector_light(vec2 axis,vec4 field,float height,out float weight) {
	vec4 key=hot_key_light(field);
	weight=key.w*smoothstep(.42,.94,dot(axis,key.xy));
	vec3 v=vec3(key.xy*key.z*vec2(1.,1.34),hot_key_height(field)-height);
	return normalize(mix(normalize(vec3(axis,.48)),v/max(length(v),.01),weight));
}

float hot_sky_window(vec2 p) {
	// Broad, world-anchored openings. Never track camera or player motion.
	float bands = sin(dot(p,vec2(.012,.007))) + .62*cos(dot(p,vec2(.005,-.019)));
	return smoothstep(-.85,1.25,bands);
}

vec3 hot_sky_light(vec3 n,float shadow,float direct) {
	vec3 axis=normalize(vec3(cos(hot_sky.a),sin(hot_sky.a),0.68));
	float facing=max(0.0,dot(axis,n));
	float opening=hot_sky_window(hot_world_fragment);
	float lift=(.22+1.95*facing*facing)*(.54+1.38*opening);
	return hot_sky.rgb*lift*(1.0-0.26*shadow)/(1.0+0.65*direct);
}
uniform vec2 hot_front_edge = vec2(0.0);
uniform float hot_receiver_height = 0.0;
uniform bool hot_upright_scenery = false;
uniform vec3 hot_torch_source;
uniform vec3 hot_torch_ink;
varying vec2 hot_world_foot;
#ifdef HOT_WALL_FACE
varying float hot_wall_drop;
#endif

vec3 hot_light_band(vec2 uv, float band) {
	vec2 size = vec2(textureSize(hot_scene_light, 0));
	float bands = hot_scene_light_settings.w;
	float margin = 0.5 * bands / max(size.y, bands);
	return texture(hot_scene_light, vec2(uv.x, (band + clamp(uv.y, margin, 1.0 - margin)) / bands)).rgb;
}

vec2 hot_light_uv(vec2 position) {
	return (position - hot_scene_light_bounds.xy) / hot_scene_light_bounds.zw;
}

vec2 hot_radiance_uv(vec2 position) {
	return (position - hot_rc_bounds.xy) / max(hot_rc_bounds.zw, vec2(1.0));
}

vec2 hot_rc_receiver_position() {
#ifdef HOT_WALL_FACE
	return hot_world_fragment + vec2(0.0, hot_wall_drop + 7.0);
#else
	if (hot_front_edge.y > 0.0) {
		// Keep the visible face outside its own opaque RC footprint.
		float base_y = hot_world_foot.y + hot_front_edge.x;
		float edge_y = base_y + hot_front_edge.y + 4.0;
		float rise = clamp((base_y - hot_world_fragment.y) * 0.08, 0.0, 2.5);
		return vec2(hot_world_fragment.x, edge_y - rise);
	}
	if (hot_receiver_height < 0.5) {
		return hot_world_fragment;
	}
	vec2 offset = hot_world_fragment - hot_world_foot;
	vec2 cap = hot_upright_scenery ? vec2(48.0, 33.0) : vec2(22.0, 17.0);
	vec2 drift = clamp(offset * vec2(1.0, hot_upright_scenery ? 0.38 : 0.32), -cap, vec2(cap.x, 0.0));
	float above_contact = smoothstep(1.0, 10.0, -offset.y);
	return hot_world_foot + drift * (hot_rc_surface_detail.x * above_contact);
#endif
}

const vec3 HOT_RC_DIRECTION_LUMA = vec3(0.45, 0.47, 0.08);

vec4 hot_radiance_sector(vec2 uv, vec2 tile) {
	vec2 margin = 1.0 / vec2(textureSize(hot_rc_directions, 0));
	vec2 phase_uv = uv + hot_rc_probe_phase;
	vec4 sector = texture(hot_rc_directions, (tile + clamp(phase_uv, margin, 1.0 - margin)) * 0.5);
	return vec4(max(sector.rgb, vec3(0.0)), sector.a);
}

vec2 hot_radiance_direction(vec4 sector, int quadrant) {
	float offset = clamp(sector.a / max(dot(sector.rgb, HOT_RC_DIRECTION_LUMA), 0.0005), -0.589049, 0.589049);
	float rotation = offset * hot_rc_surface_detail.y;
	float r2 = rotation * rotation;
	// The packed offset stays within 34 degrees. Rotate the quadrant diagonal with a bounded approximation.
	float sine = rotation * (1.0 - r2 * (0.16666667 - r2 * 0.00833333));
	float cosine = 1.0 - r2 * (0.5 - r2 * 0.04166667);
	vec2 diagonal = vec2(quadrant == 0 || quadrant == 3 ? 1.0 : -1.0, quadrant < 2 ? 1.0 : -1.0);
	return (cosine * diagonal + sine * vec2(-diagonal.y, diagonal.x)) * 0.70710678;
}

vec3 hot_cavern_ambient(float receives_shadow_contrast) {
	vec2 axis = hot_cavern_key.zw;
	if (dot(axis, axis) < 0.5) {
		return vec3(0.0);
	}
	vec2 delta = hot_world_fragment - hot_cavern_key.xy;
	float along = dot(delta, axis);
	float across = dot(delta, vec2(-axis.y, axis.x));
	vec2 zone = vec2((along - 215.0) / 248.0, across / 130.0);
	float pooled_light = 1.0 - smoothstep(0.38, 1.10, length(zone));
	float torch_side = 1.0 - smoothstep(25.0, 115.0, length(delta));
	pooled_light = max(pooled_light, torch_side * 0.74);
	float room = 1.0 - smoothstep(350.0, 590.0, length(delta));
	// Put the playable stone in a shared midtone and expose the actors to a softer lift.
	float fill = pooled_light * 0.72 * mix(0.31, 1.0, receives_shadow_contrast);
	float shade = room * (1.0 - pooled_light) * 0.085 * receives_shadow_contrast;
	return vec3(0.87, 0.99, 0.94) * fill - vec3(shade);
}

vec3 hot_mounted_torch_light(vec3 normal) {
	if (hot_torch_source.z <= 0.0) {
		return vec3(0.0);
	}
	// The flame sits slightly in front of the stone and can illuminate it inside a GI cell.
	float reach = hot_torch_source.z;
	vec3 delta = vec3(hot_torch_source.xy - hot_world_fragment, reach * 0.24);
	float distance_to_flame = length(delta);
	float falloff = 1.0 - smoothstep(0.16, 0.82, distance_to_flame / reach);
	float facing = max(dot(normal, delta / distance_to_flame), 0.0);
	return hot_torch_ink * (2.25 * falloff * falloff * mix(0.43, 1.0, facing));
}

vec3 hot_radiance_color(vec3 original, vec3 albedo, vec2 uv, vec3 direct, vec3 bounced,
		vec3 specular, vec3 normal, float receives_shadow_contrast, float height, inout float indirect_share) {
	float inside = min(min(uv.x, uv.y), min(1.0 - uv.x, 1.0 - uv.y));
	float edge = smoothstep(0.0, 0.055, inside);
	vec3 diffuse = max(mix(albedo, original, 0.32), vec3(0.0));
	vec3 base = pow(diffuse, vec3(2.2)) + diffuse * 0.18;
	float contrast = hot_rc_shadow_contrast * receives_shadow_contrast;
	// A vertical receiver sees more of the floor than the floor itself.
	vec3 ground = texture(hot_floor_bounce, uv).rgb;
	float vertical = (hot_upright_scenery || height > 0.0) ? 1.0 : hot_receiver_height;
	float response = mix(0.20, 1.0, vertical) * clamp(1.0 + 0.35 * normal.y, 0.55, 1.35);
	vec3 fill = bounced * (1.0 - contrast * 0.14) + ground * response / (1.0 + height * 0.023);
	vec3 light = direct * (1.0 + contrast * 0.12) + fill;
	float peak = max(light.r, max(light.g, light.b));
	float gain = 1.472 * edge / (1.0 + 0.23 * max(0.0, peak - 0.6));
	vec3 sky = vec3(0.0);
#ifndef HOT_CAMP_GI
	float key = dot(direct, vec3(0.38, 0.53, 0.09)) * edge;
	sky = hot_cavern_ambient(receives_shadow_contrast) + hot_sky_light(normal,contrast,key);
#endif
	vec3 rgb = base * (sky + light * gain + hot_mounted_torch_light(normal)) + specular * edge;
	vec3 luma = vec3(0.2126,0.7152,0.0722);
	indirect_share = dot(base * (sky + fill * gain), luma) / max(dot(rgb,luma), 0.00001);
	return pow(max(rgb, vec3(0.0)), vec3(1.0 / 2.2));
}

vec3 hot_shade_surface(vec3 original, vec3 albedo, vec2 uv, vec3 direct, vec3 specular) {
	float inside = min(min(uv.x, uv.y), min(1.0 - uv.x, 1.0 - uv.y));
	float edge = smoothstep(0.0, 0.035, inside);
	vec3 indirect = vec3(0.0);
	if (hot_scene_light_settings.x > 1.5) {
		indirect = hot_light_band(uv, 2.0 + hot_receiver_height) * hot_scene_light_settings.z;
	}
	vec3 illumination = (direct * 3.2 + indirect) * edge;
	vec3 diffuse = max(mix(albedo, original, 0.32), vec3(0.0));
	vec3 base = pow(diffuse, vec3(2.2)) + diffuse * 0.18;
	vec3 rgb = base * illumination + specular * (3.2 * edge);
	return pow(max(rgb, vec3(0.0)), vec3(1.0 / 2.2));
}

vec3 hot_surface_color(vec3 original, vec3 albedo, inout float indirect_share) {
	if (hot_scene_light_settings.x < 0.5) {
		return original;
	}
	if (hot_scene_light_settings.x > 2.5) {
		if (hot_rc_bounds.z <= 0.0) {
			return original;
		}
		vec2 rc_uv = hot_radiance_uv(hot_rc_receiver_position());
		vec3 direct = texture(hot_rc_direct, rc_uv).rgb;
		vec3 bounced = max(texture(hot_rc_texture, rc_uv).rgb - direct, vec3(0.0));
		if (hot_rc_has_local_light) {
			direct += texture(hot_rc_local_light, rc_uv).rgb;
		}
		float receives_contrast = hot_upright_scenery ? 0.72 : 1.0 - hot_receiver_height;
		return hot_radiance_color(original, albedo, rc_uv, direct, bounced, vec3(0.0), vec3(0.0, 0.0, 1.0), receives_contrast, 0.0, indirect_share);
	}
	vec2 uv = hot_light_uv(mix(hot_world_fragment, hot_world_foot, hot_receiver_height));
	return hot_shade_surface(original, albedo, uv, hot_light_band(uv, hot_receiver_height), vec3(0.0));
}
