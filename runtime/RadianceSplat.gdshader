shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;

uniform sampler2D walls : filter_nearest, repeat_disable;
uniform bool player_fill = false;
uniform bool fire_glow = false;
varying vec4 splat;
varying vec2 source_center;

void vertex() {
	splat = INSTANCE_CUSTOM;
	source_center = MODEL_MATRIX[3].xy;
}

float wall_at(vec2 cell) {
	// Exact boundary hits must pick the same world cell after an integer scroll.
	ivec2 index = ivec2(floor(cell + vec2(0.0001)));
	return texelFetch(walls, clamp(index, ivec2(0), textureSize(walls, 0) - 1), 0).a;
}

void fragment() {
	if (splat.a < -15.0) {
		// Transmissive burst. Avoid an opaque point core that could block other lights.
		vec2 radial = UV * 2.0 - 1.0;
		float falloff = max(0.0, 1.0 - dot(radial, radial));
		COLOR = vec4(splat.rgb * falloff * falloff, 0.0);
	} else if (splat.a > 0.5) {
		if (splat.a < 0.98 || splat.a > 1.5) {
			// The quad has 30% padding for continuous coverage at the footprint edge.
			// Differentiate the affine coordinates before length. Finite differences
			// of the curved distance change when a quad shifts by one texel.
			vec2 q = (UV * 2.0 - 1.0) * 1.30;
			float radius = length(q);
			float distance = radius - 1.0;
			vec2 axis = q / max(radius, 0.00001);
			float slope = abs(dot(axis, dFdx(q))) + abs(dot(axis, dFdy(q)));
			float feather = max(slope * 0.70, 0.02);
			COLOR = vec4(splat.rgb,min(splat.a,1.0)) * (1.0 - smoothstep(-feather, feather, distance));
		} else {
			COLOR = splat;
		}
	} else {
		vec2 q = UV * 2.0 - 1.0;
		float spread = max(1.0, -splat.a);
		float radius_sq = dot(q, q);
		float core = 1.0 - smoothstep(0.55, 1.0, radius_sq * spread * spread);
		float skirt = 0.0;
		if (spread > 1.01 && radius_sq < 1.0 && core < 1.0) {
			// Keep the bright source footprint. Only the softer area around it expands.
			skirt = 1.0 - smoothstep(0.12, 1.0, radius_sq);
			vec2 to_fragment = FRAGCOORD.xy - source_center;
			int steps = clamp(int(ceil(length(to_fragment) - 0.0001)), 1, 12);

			float origin_wall = wall_at(source_center);
			bool skip_character = origin_wall > 0.5 && origin_wall < 0.98;
			float character_peak = 0.0;
			for (int i = 1; i <= steps; ++i) {
				vec2 sample_at = source_center + to_fragment * (float(i) / float(steps));
				float wall = wall_at(sample_at);
				if (wall >= 0.98) {
					skirt = 0.0;
					break;
				}
				if (wall > 0.02) {
					if (!skip_character && wall > character_peak) {
						skirt *= (1.0 - wall) / max(1.0 - character_peak, 0.02);
						character_peak = wall;
					}
				} else {
					character_peak = 0.0;
					skip_character = false;
				}
			}
		}
		// Alpha is occlusion in both the raster blend and the cascade trace.
		// Only geometry may stop a ray; the lamp itself is additive.
		float profile = (player_fill || fire_glow) ? 0.358 * mix(skirt * 0.40, 1.0, core)
			: mix(skirt, 1.22, core);
		COLOR = vec4(splat.rgb * profile, 0.0);
	}
}
