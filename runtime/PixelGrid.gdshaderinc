uniform vec4 hot_pixel_layout = vec4(0.0);
uniform float hot_pixel_density = 2.0;
uniform vec4 hot_pixel_space_axes = vec4(1.0, 0.0, 0.0, 1.0);
uniform vec2 hot_pixel_space_origin = vec2(0.0);
uniform bool hot_pixel_light_pass = false;
varying vec2 hot_pixel_world;
varying vec4 hot_pixel_tint;
#ifdef HOT_PIXEL_RIM_ANCHOR
varying vec2 hot_pixel_foot;
#endif

struct HotPixelFootprint {
	vec2 uv;
	vec2 probe;
	vec2 low;
	vec2 high;
	vec2 spread;
	float blend;
};

HotPixelFootprint hot_pixel_footprint(sampler2D image, vec2 raw_uv) {
	HotPixelFootprint result;
	result.uv = raw_uv;
	result.probe = raw_uv;
	result.low = vec2(0.0);
	result.high = vec2(1.0);
	result.spread = vec2(0.0);
	result.blend = 0.0;
	if (hot_pixel_layout.z > 0.0 && hot_pixel_layout.w > 0.0) {
		vec2 texel = 1.0 / vec2(textureSize(image, 0));
		vec2 dx = dFdx(hot_pixel_world);
		vec2 dy = dFdy(hot_pixel_world);
		vec2 du = dFdx(raw_uv);
		vec2 dv = dFdy(raw_uv);
		float det = dx.x * dy.y - dx.y * dy.x;
		vec2 step_world = vec2(1.0 / hot_pixel_density);
		vec2 origin = hot_pixel_layout.xy;
		vec2 span = hot_pixel_layout.zw;
		vec2 cell = origin + floor((raw_uv - origin) / span) * span;
		vec2 low = cell + texel * 0.5;
		vec2 high = cell + span - texel * 0.5;
		vec2 probe = raw_uv;
		vec2 screen_area = sqrt(du * du + dv * dv);
		vec2 world_area = screen_area;
		bool oblique = false;
		if (abs(det) > 0.000001) {
			vec2 delta = (floor(hot_pixel_world / step_world) + 0.5) * step_world - hot_pixel_world;
			vec2 ux = (du * dy.y - dv * dx.y) / det;
			vec2 uy = (dv * dx.x - du * dy.x) / det;
#ifdef HOT_PIXEL_RIM_ANCHOR
			vec2 local = hot_pixel_world - hot_pixel_foot;
			vec2 screen_delta = vec2(local.x * dy.y - local.y * dy.x, dx.x * local.y - dx.y * local.x) / det;
			vec2 correction = vec2(0.5) - fract(screen_delta + vec2(0.0001));
			probe += du * correction.x + dv * correction.y;
#else
			probe += ux * delta.x + uy * delta.y;
#endif
			world_area = sqrt(ux * ux + uy * uy) * step_world;
			vec2 texture_axis = abs(vec2(ux.x, uy.x));
			oblique = min(texture_axis.x, texture_axis.y) > length(texture_axis) * 0.015;
		}

		// One material detail cannot occupy less than a scene pixel or the output pixel.
		vec2 area = max(world_area, screen_area);
		vec2 texels = area / texel;
		result.probe = probe;
		result.low = low;
		result.high = high;
		result.spread = min(area, span) * smoothstep(vec2(1.0), vec2(1.4), texels) / 3.0;
		result.blend = smoothstep(1.0, 1.7, max(texels.x, texels.y));

		vec2 center = clamp((floor(probe / texel) + 0.5) * texel, low, high);
		result.uv = center;
		if (hot_pixel_light_pass) {
			result.uv = clamp(raw_uv, low, high);
			result.blend = 0.0;
		} else if (oblique && result.blend < 1.0) {
			vec2 quadrant = sign(fract(probe / texel) - 0.5);
			vec2 edge_x = clamp(center + vec2(quadrant.x * texel.x, 0.0), low, high);
			vec2 edge_y = clamp(center + vec2(0.0, quadrant.y * texel.y), low, high);
			vec2 opposite_x = clamp(center - vec2(quadrant.x * texel.x, 0.0), low, high);
			vec2 opposite_y = clamp(center - vec2(0.0, quadrant.y * texel.y), low, high);
			vec4 a = textureLod(image, edge_x, 0.0);
			vec4 b = textureLod(image, edge_y, 0.0);
			vec4 c = textureLod(image, opposite_x, 0.0);
			vec4 d = textureLod(image, opposite_y, 0.0);
			bool corner = dot(abs(a - b), vec4(1.0)) < 0.012 && dot(abs(a - c), vec4(1.0)) > 0.05
				&& dot(abs(b - d), vec4(1.0)) > 0.05;
			result.uv = corner ? edge_x : center;
		}
	}
	return result;
}

vec4 hot_pixel_color(sampler2D image, HotPixelFootprint footprint) {
	vec4 base = texture(image, footprint.uv);
	vec4 result = base;
	if (footprint.blend > 0.0) {
		vec4 sum = vec4(0.0);
		ivec2 taps = ivec2(greaterThan(footprint.spread, vec2(0.0)));
		for (int y = -taps.y; y <= taps.y; y++) {
			for (int x = -taps.x; x <= taps.x; x++) {
				vec2 uv = clamp(footprint.probe + vec2(float(x), float(y)) * footprint.spread, footprint.low, footprint.high);
				vec4 value = textureLod(image, uv, 0.0);
				sum += vec4(value.rgb * value.a, value.a);
			}
		}
		float count = float((2 * taps.x + 1) * (2 * taps.y + 1));
		vec4 filtered = mix(vec4(base.rgb * base.a, base.a), sum / count, footprint.blend);
		result = vec4(filtered.rgb / max(filtered.a, 0.00001), filtered.a);
	}
	return result;
}

