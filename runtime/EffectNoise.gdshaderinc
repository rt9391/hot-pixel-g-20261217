float fx_hash(vec2 p) {
	vec3 h = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yzx + 33.33);
	return fract((h.x + h.y) * h.z);
}

float fx_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 q = fract(p);
	q *= q * (3.0 - 2.0 * q);
	return mix(mix(fx_hash(i), fx_hash(i + vec2(1.0, 0.0)), q.x),
		mix(fx_hash(i + vec2(0.0, 1.0)), fx_hash(i + vec2(1.0)), q.x), q.y);
}

float fx_field(vec2 p, float details) {
	float low = fx_noise(p);
	float high = fx_noise(p * 2.31 + vec2(4.3, -1.8));
	return low * 0.72 + mix(0.5, high, details) * 0.28;
}

float fx_coverage(float depth) {
	float aa = max(0.014, fwidth(depth) * 0.58);
	return smoothstep(-aa, aa, depth);
}

vec3 fx_heat(vec3 hue, float heat) {
	vec3 shell = hue * smoothstep(0.0, 0.55, heat) + hue * 0.35;
	return mix(shell, mix(hue, vec3(1.06, 0.98, 0.83), 0.84), smoothstep(0.50, 1.0, heat));
}
