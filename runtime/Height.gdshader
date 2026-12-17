shader_type canvas_item;
render_mode unshaded, blend_disabled;

varying vec4 footprint;

void vertex() {
	footprint = INSTANCE_CUSTOM;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	if (footprint.g > 0.5 && dot(p, p) > 1.0) {
		discard;
	}
	COLOR = vec4(footprint.r, 0.0, 0.0, 1.0);
}
