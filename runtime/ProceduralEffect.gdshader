shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;

#include "EffectNoise.gdshaderinc"

global uniform float ABILITY_ALPHA;
global uniform float hot_procedural_clock;

// Energy kernels selected independently from the texture and the native gameplay controller.
uniform int hot_effect_kind = 1;
uniform vec3 hot_effect_color = vec3(1.0, 0.45, 0.12);
uniform vec4 hot_effect_rect = vec4(0.0, 0.0, 32.0, 32.0);
uniform vec2 hot_effect_motion;
uniform vec2 hot_effect_heading = vec2(1.0, 0.0);
uniform bool hot_effect_burst = false;
uniform bool hot_effect_contour = false;
uniform bool hot_effect_solid_core = true;
uniform float opacity = 1.0;
uniform float phase_progress = 0.0;
uniform float ability_alpha_weight = 0.0;
uniform vec4 modulate_color = vec4(1.0);
uniform float progress = 0.0;
uniform float width = 0.0;
uniform float angle = 20.0;
uniform vec4 fxColor : source_color = vec4(1.0);
uniform float texture_factor = 0.0;

varying vec2 effect_q;
varying vec4 effect_tint;

void vertex() {
	effect_q = (VERTEX - hot_effect_rect.xy) / max(hot_effect_rect.zw, vec2(1.0));
	effect_tint = COLOR;
}

void fragment() {
	float clock = hot_procedural_clock;
	float phase = hot_effect_motion.x;
	float seed = hot_effect_motion.y;
	float detail = 1.0 - smoothstep(0.08, 0.29, max(length(dFdx(effect_q)), length(dFdy(effect_q))));
	vec2 q = effect_q;
	float age = hot_effect_burst ? phase : 0.36;
	float fade = hot_effect_burst ? smoothstep(0.0, 0.072, phase) * (1.0 - smoothstep(0.54, 0.99, phase)) : 1.0;
	float alpha = 0.0;
	float body_coverage = 0.0;
	float heat = 0.0;
	float radius = length(q);
	vec2 flow = q * 3.2 + vec2(seed + clock * 2.8, seed * 0.29 - clock * 2.1);
	float turbulence = fx_field(flow, detail);

	if (hot_effect_kind == 1) {
		// Fireballs pull a turbulent tail behind the travelling core.
		vec2 body = vec2(dot(q, hot_effect_heading), dot(q, vec2(-hot_effect_heading.y, hot_effect_heading.x)));
		body.x += 0.13;
		body.y += (turbulence - 0.5) * 0.21;
		body /= vec2(0.73, mix(0.27, 0.46, smoothstep(-0.45, 0.22, body.x)));
		float density = 1.0 - length(body) + 0.60 * (turbulence - 0.52);
		float centre = 1.0 - length((q - hot_effect_heading * 0.18) / 0.38);
		heat = clamp(0.35 + 0.47 * density + turbulence * 0.27 + max(centre, 0.0) * 0.28, 0.0, 1.0);
		alpha = max(fx_coverage(density) * mix(0.47, 0.92, heat), fx_coverage(centre) * 0.91);
		body_coverage = max(0.88 * fx_coverage(density - 0.08), fx_coverage(centre));
	} else if (hot_effect_kind == 2) {
		// An expanding hot front breaks into scallops and cools around its rim.
		float extent = mix(0.19, 0.89, smoothstep(0.0, 0.64, age));
		float density = extent - radius + (turbulence - 0.5) * 0.32;
		float front = 1.0 - smoothstep(0.025, 0.23, abs(density - 0.075));
		float filaments = fx_noise(q * 9.2 - vec2(seed, clock * 3.1));
		float core = fx_coverage(density) * mix(0.4, 0.94, turbulence);
		alpha = core * (0.55 + front * (0.25 + 0.25 * filaments));
		heat = clamp(0.24 + front * (0.32 + filaments * 0.30) + turbulence * 0.31 - age * 0.22, 0.0, 1.0);
		body_coverage = fx_coverage(density - 0.035) * mix(0.90, 0.99, front);
	} else if (hot_effect_kind == 3 || hot_effect_kind == 4) {
		bool column = hot_effect_kind == 3;
		float rise = clamp(0.5 - q.y * 0.52, 0.0, 1.0);
		float rolling = fx_field(q * vec2(3.0, 3.7) + vec2(seed, clock * 6.4), detail);
		float column_width = mix(0.65, 0.28, rise);
		float bend = (turbulence - 0.5) * mix(0.25, 0.58, rise);
		float shape = column ? 1.0 - length(vec2((q.x + bend) / column_width, (q.y + 0.06) / 0.92)) :
			1.0 - length(q / vec2(0.96, 0.64));
		float tongues = sin((q.x + turbulence * 0.55) * 19.0 + rolling * 2.4 + clock * 3.7);
		float torn = shape + (rolling - 0.49) * (column ? 0.55 : 0.62) + (column ? 0.0 : tongues * 0.18 * rise);
		float filaments = smoothstep(0.24, 0.77, rolling + (column ? 0.0 : tongues * 0.21));
		alpha = fx_coverage(torn) * mix(0.31, 0.94, filaments);
		heat = clamp(0.28 + filaments * 0.42 + max(shape, 0.0) * 0.22 - rise * 0.13, 0.0, 1.0);
		body_coverage = fx_coverage(torn - 0.055) * smoothstep(0.16, 0.60, filaments) * 0.94;
	} else if (hot_effect_kind == 5) {
		float core = fx_coverage(0.53 - radius + (turbulence - 0.5) * 0.22);
		float halo = fx_coverage(0.79 - radius + (turbulence - 0.5) * 0.15) * 0.18;
		heat = 0.43 + core * (0.29 + turbulence * 0.19);
		alpha = core * 0.90 + halo;
		body_coverage = core;
	} else if (hot_effect_kind == 6) {
		vec2 axial = vec2(dot(q, hot_effect_heading), dot(q, vec2(-hot_effect_heading.y, hot_effect_heading.x)));
		float edge = abs(axial.x - 0.10) * 0.93 + abs(axial.y) * 2.13;
		float cut = fx_coverage(0.71 - edge + (turbulence - 0.5) * 0.08);
		float facet = smoothstep(-0.10, 0.09, axial.y - axial.x * 0.23);
		heat = 0.40 + facet * 0.43 + 0.11 * turbulence;
		alpha = cut * 0.86 + fx_coverage(0.86 - edge) * 0.10;
		body_coverage = cut;
	} else if (hot_effect_kind == 7 || hot_effect_kind == 8) {
		bool strike = hot_effect_kind == 7;
		float spine = (fx_field(vec2(q.y * 8.47 + seed, clock * 8.0), detail) - 0.5) * 0.49;
		float fork = (fx_noise(vec2(q.y * 8.0 + seed, clock * 5.0)) - 0.5) * 0.35;
		float bolt = 0.047 - abs(q.x + 0.08 + spine);
		float branch = 0.028 - abs(q.x + spine + fork + q.y * 0.24);
		float a = atan(q.y, q.x) + seed;
		float spokes = (0.055 - abs(sin(a * 5.0 + turbulence))) * 0.45;
		float rays = max(spokes, 0.57 - radius - turbulence * 0.20);
		float path = strike ? max(bolt, branch) : rays;
		float reach = strike ? (0.95 - abs(q.y)) : mix(0.28, 0.90, smoothstep(0.0, 0.55, age)) - radius;
		alpha = fx_coverage(min(path, reach)) * 0.82 + fx_coverage(min(path + 0.085, reach)) * 0.16;
		heat = 0.48 + 0.44 * fx_coverage(path - 0.01);
		body_coverage = fx_coverage(min(path, reach));
	} else if (hot_effect_kind == 9) {
		// Ground liquids and shadows keep their designed coverage through their native footprint.
		float edge = 0.88 - length(q / vec2(1.0, 0.76)) + (turbulence - 0.5) * 0.28;
		float cells = 1.0 - abs(turbulence * 1.8 - 0.88);
		heat = mix(0.11, 0.57, cells);
		alpha = fx_coverage(edge) * mix(0.30, 0.63, cells);
	} else if (hot_effect_kind == 10) {
		float ring_radius = mix(0.14, 0.93, smoothstep(0.0, 0.81, age));
		float ring = 0.064 - abs(radius - ring_radius + (turbulence - 0.52) * 0.15);
		heat = 0.42 + 0.46 * turbulence;
		alpha = fx_coverage(ring) * 0.83 + 0.13 * fx_coverage(ring + 0.08);
		body_coverage = fx_coverage(ring) * 0.92;
	} else if (hot_effect_kind == 11) {
		float polar = atan(q.y, q.x);
		float sweep = sin(polar * 3.0 + radius * 11.0 - clock * 6.0 + seed);
		float spiral = 0.24 - abs(sweep + (turbulence - 0.5) * 1.25);
		float ring = min(0.94 - radius, radius - 0.22);
		alpha = fx_coverage(ring) * mix(0.16, 0.85, fx_coverage(spiral));
		heat = 0.30 + 0.55 * smoothstep(0.06, 0.27, spiral) * (1.0 - radius * 0.46);
	} else if (hot_effect_kind == 12) {
		float diagonal = min(abs(q.x), abs(q.y)) + radius * 0.15;
		float flare = 0.14 - diagonal;
		alpha = fx_coverage(min(flare, 0.87 - radius)) * (1.0 - smoothstep(0.13, 0.87, radius));
		heat = mix(0.56, 0.98, 1.0 - clamp(radius, 0.0, 1.0));
	} else if (hot_effect_kind == 13 || hot_effect_kind == 14) {
		bool blood = hot_effect_kind == 14;
		float bend = (fx_field(vec2(UV.x * 18.0 + seed, clock * 8.0), detail) - 0.5) * (blood ? 0.25 : 0.70);
		float beam_width = blood ? 0.27 : 0.16;
		float line = beam_width - abs((UV.y - 0.5) * 2.0 + bend);
		float retreat = 1.0 - smoothstep(0.60, 1.0, phase_progress);
		alpha = (fx_coverage(line) * 0.92 + fx_coverage(line + 0.34) * 0.24) * retreat;
		heat = 0.42 + 0.51 * fx_coverage(line - 0.04);
		body_coverage = fx_coverage(line) * retreat;
	} else if (hot_effect_kind == 15) {
		float fan = abs(atan(q.y, q.x));
		float arc = min(0.11 - abs(radius - 0.69), 1.25 - fan);
		alpha = fx_coverage(arc + (turbulence - 0.50) * 0.08);
		heat = 0.39 + 0.57 * turbulence;
		body_coverage = alpha;
	} else if (hot_effect_kind == 16) {
		alpha = 0.44 + 0.34 * smoothstep(0.24, 0.71, turbulence);
		heat = 0.20 + 0.41 * turbulence;
	} else if (hot_effect_kind == 17) {
		// The lance texture's forward axis is negative local Y.
		float point = 1.0 - smoothstep(0.53, 0.97, -q.y);
		float taper = mix(1.0, 0.25, smoothstep(-0.40, 0.94, q.y));
		float rib = point * taper * (0.39 + turbulence * 0.17) - abs(q.x + (turbulence - 0.50) * 0.25);
		float length_mask = 0.97 - abs(q.y);
		alpha = fx_coverage(min(rib, length_mask)) * 0.78 + fx_coverage(min(rib + 0.13, length_mask)) * 0.21;
		heat = 0.36 + 0.50 * fx_coverage(rib - 0.045);
		body_coverage = fx_coverage(min(rib, length_mask));
	} else if (hot_effect_kind == 18) {
		// Metal traps retain the exact coverage and timing of their collision cue.
		alpha = 1.0;
		heat = 0.27 + 0.14 * fx_noise(q * 4.7 + seed);
	} else if (hot_effect_kind == 19) {
		// Sap moves through the silhouette without shifting the vine's collision footprint.
		float veins = sin(q.y * 16.0 + q.x * 8.0 + turbulence * 5.0 - clock * 3.0);
		alpha = 1.0;
		heat = 0.20 + 0.39 * smoothstep(0.13, 0.87, veins);
	} else {
		// Match the native controller's angle, radial progress and falloff. Noise animates the interior.
		vec2 from_center = UV - vec2(0.5);
		float distance = length(from_center) * 2.0;
		float direction = abs(atan(from_center.x, from_center.y) * 2.0);
		float blade = fx_coverage(radians(angle) - direction);
		float front = fx_coverage(progress - distance);
		float wave_width = max(0.4 * width, max(0.026, fwidth(distance)));
		float tail = smoothstep(progress - wave_width, progress, distance);
		alpha = blade * front * tail * mix(0.66, 1.0, turbulence) * fxColor.a;
		heat = 0.30 + 0.43 * turbulence;
		body_coverage = blade * front * smoothstep(0.05, 0.48, tail) * fxColor.a;
	}

	vec3 hue = hot_effect_kind == 20 ? mix(fxColor.rgb, texture(TEXTURE, UV).rgb, texture_factor) : hot_effect_color;
	vec3 color = fx_heat(hue, heat);
	if (hot_effect_contour) {
		vec4 authored = texture(TEXTURE, UV);
		alpha *= authored.a;
		body_coverage *= authored.a;
		color *= mix(vec3(1.0), authored.rgb, 0.30);
	}
	// Lance release starts and ends with the native attack sprite's visibility.
	vec4 tint = hot_effect_kind == 17 ? vec4(1.0) : modulate_color;
	vec3 ink = color * effect_tint.rgb * tint.rgb;
	float lifetime = effect_tint.a * tint.a * opacity * mix(1.0, ABILITY_ALPHA, ability_alpha_weight);
	float light_alpha = clamp(alpha * fade, 0.0, 1.0) * lifetime;
	vec3 hot_effect_radiance = max(ink, vec3(0.0)) * clamp(light_alpha, 0.0, 1.0);
	float surface_alpha = hot_effect_solid_core ? clamp(body_coverage * fade * lifetime, 0.0, 1.0) : 0.0;
	float incandescence = smoothstep(0.25, 0.87, heat);
	vec3 surface_color = mix(ink, color, 0.37) * (0.88 + incandescence * 0.20);
	surface_color += mix(hue, vec3(1.06, 0.98, 0.83), 0.30) * (0.075 + incandescence * 0.15);
	vec3 surface = surface_color * surface_alpha;
	vec3 halo = hot_effect_radiance * (1.0 - surface_alpha * 0.75);
	COLOR = vec4(surface + halo, max(surface_alpha, hot_effect_contour ? light_alpha : 0.0));
}
