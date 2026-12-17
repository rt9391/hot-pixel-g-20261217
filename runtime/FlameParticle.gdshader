shader_type canvas_item;
render_mode blend_add, unshaded;

uniform vec2 frame_grid = vec2(20.0, 1.0);
uniform bool loop_frames = false;
uniform bool burn_indicator = false;
uniform bool fade_dark = false;
varying float phase;
varying float life;
varying vec2 frame_origin;
varying vec2 local_uv;
varying vec4 particle_tint;

uniform sampler2D hot_burn;
void vertex() {
	float count = frame_grid.x * frame_grid.y;
	float frame = floor(INSTANCE_CUSTOM.z * count);
	frame = loop_frames ? mod(frame, count) : clamp(frame, 0.0, count - 1.0);
	frame_origin = vec2(mod(frame, frame_grid.x), floor(frame / frame_grid.x)) / frame_grid;
	local_uv = UV / frame_grid;
	VERTEX /= frame_grid;
	particle_tint = COLOR;
	life = clamp(INSTANCE_CUSTOM.y,0.,1.);
	phase = INSTANCE_CUSTOM.z * 30. + float(INSTANCE_ID)*17. + life*9.;
	if (burn_indicator) { VERTEX *= vec2(.84,1.)*(1.-.42*life); }
}

void fragment() {
	vec2 half_texel = TEXTURE_PIXEL_SIZE * 0.5;
	vec2 uv = frame_origin + clamp(local_uv, half_texel, 1.0 / frame_grid - half_texel);
	
	if (burn_indicator) {
		float cell = floor(mod(phase,78.));
        vec2 at = vec2(mod(cell,13.),floor(cell/13.));
        vec2 burn_uv = (at+clamp(local_uv*frame_grid,vec2(.005),vec2(.995)))/vec2(13.,6.);
        vec4 gas = texture(hot_burn,burn_uv);
        COLOR = vec4(gas.rgb*gas.a*particle_tint.a*vec3(1.22,.96,.76)*(1.-smoothstep(.36,.97,life)),0.);
    } else {
		vec4 frame = texture(TEXTURE, uv);
		frame *= particle_tint;
		if (fade_dark) {
			// The authored gradient fades RGB to black but leaves alpha at one.
			// Move that attenuation into coverage to avoid darkening the scene.
			float gain = clamp(max(particle_tint.r, max(particle_tint.g, particle_tint.b)), 0.0, 1.0);
			frame.rgb /= max(gain, 0.001);
			frame.a *= gain;
		}
		float peak = max(frame.r, max(frame.g, frame.b));
		frame.rgb *= 1.0 + 0.30 * smoothstep(0.25, 0.76, peak);
		COLOR = frame;
	}
}
