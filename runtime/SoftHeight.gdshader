shader_type canvas_item;
render_mode unshaded, blend_add;

varying vec4 footprint;

void vertex() {
	footprint = INSTANCE_CUSTOM;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	if (footprint.g > 0.5 && dot(p, p) > 1.0) {
		discard;
	}
	// The opaque height stays in red. Green and blue add a separate soft blocker.
	COLOR = vec4(0.0, footprint.r, footprint.b, 1.0);
}
