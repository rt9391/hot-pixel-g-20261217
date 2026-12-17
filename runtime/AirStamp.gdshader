shader_type canvas_item;
render_mode unshaded, blend_add;

varying vec4 air;
uniform float clock_s;

void vertex() {
	air = INSTANCE_CUSTOM;
}

void fragment() {
	vec2 q = UV*2.0-1.0;
	float r2 = dot(q,q);
	vec2 shift = vec2(0.0);
	if (r2 < 1.0) {
		if (air.x > 0.0) {
			// Leading compression and a weaker trailing rarefaction. No painted ring.
			float r = sqrt(r2);
			float u = (r-air.x)/air.z;
			float front = exp2(-1.65*u*u);
			float tail = exp2(-1.22*(u+1.65)*(u+1.65));
			// Inverse sampling moves the visible ground outward before recoil.
			shift = -q/max(air.z*0.84,r) * (front-0.52*tail) * air.y;
		} else {
			// Two rising eddy scales tied to the emitter, not the camera.
			float t = clock_s + air.w;
			float y = q.y*air.z;
			float a = sin(6.4*y + 4.6*t + 1.9*q.x);
			float b = sin(3.9*y + 2.7*t - 3.2*q.x + a*0.86);
			float c = sin(11.0*y + 6.3*t + 3.5*q.x + b*1.35);
			shift = vec2(a*0.53 + b*0.47 + c*0.26, -0.25 + a*b*0.42) * air.y;
		}
		shift *= 1.0-smoothstep(air.x > 0.0 ? 0.86 : 0.56,1.0,r2);
	}
	COLOR = vec4(shift,air.x > 0.0 ? length(shift) : 0.0,1.0);
}
