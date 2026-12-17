shader_type canvas_item;
render_mode unshaded;

// 0 = smoke, 1 = flame, 2 = ember.
uniform int parcel_type;
varying vec4 parcel;

uniform sampler2D hot_jet;
void vertex() {
	parcel = INSTANCE_CUSTOM;
	// FLOW_VERTEX
}

float hash2(vec2 p) {
	vec3 f = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	f += dot(f, f.yzx + 33.33);
	return fract((f.x + f.y) * f.z);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 h = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1, 0)), h.x),
		mix(hash2(i + vec2(0, 1)), hash2(i + vec2(1, 1)), h.x), h.y);
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float age = parcel.x;
	float heat = parcel.y;
	float seed = parcel.z * 71.0;
	float strength = parcel.w;
	float fade = (1.0 - smoothstep(0.27, 1.0, age));
	if (parcel_type == 2) {
		float core = 1.0 - smoothstep(0.08, 1.0, dot(q, q));
		COLOR = vec4(mix(vec3(0.98, 0.34, 0.08), vec3(1.0, 0.87, 0.5), fade), core * strength * fade);
	} else {
		vec2 flow = q + vec2(age * 0.93, 0.08 * sin(age * 7.0 + seed));
		float broad = noise2(flow * 2.9 + vec2(seed, -seed * 0.29));
		float fine = noise2(flow * 6.8 + vec2(-seed * 0.9, seed));
		float shape = dot(q, q) + (broad - 0.52) * 0.68 + (fine - 0.5) * 0.22;
		float rim = 1.0 - smoothstep(0.22, 0.96, shape);
		if (parcel_type == 0) {
			float alpha = rim * fade * smoothstep(0.0, 0.19, age) * (0.24 + 0.36 * broad);
			vec3 soot = mix(vec3(0.125, 0.113, 0.111), vec3(0.37, 0.275, 0.207), broad * 0.6 + heat * 0.20);
			COLOR = vec4(soot, alpha * strength * 0.72);
		} else {
			float cell = floor(mod(age*13.0+parcel.z*78.0,78.0));
            vec2 at = vec2(mod(cell,13.0),floor(cell/13.0));
            vec2 jet_uv = (at+clamp(UV,vec2(.005),vec2(.995)))/vec2(13.,6.);
            vec4 gas = texture(hot_jet,jet_uv); // FLOW_JET
            COLOR = vec4(gas.rgb*vec3(1.1,1.-age*.36,.86), gas.a*fade*strength*.62);
        }
    }
}
