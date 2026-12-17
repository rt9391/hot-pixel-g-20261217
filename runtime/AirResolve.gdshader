shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D scene : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D shifts : filter_linear, repeat_disable;
uniform vec2 logical_size;
uniform vec4 field_map;

void fragment() {
	vec2 uv_field = (SCREEN_UV*field_map.xy + field_map.zw) / vec2(textureSize(shifts,0));
	vec3 field = textureLod(shifts,uv_field,0.0).rgb;
	vec2 d = field.rg;
	float m2 = dot(d,d);
	if (m2 < 0.0004) { discard; }
	// Limit the combined vector, including overlapping blasts.
	float limit = min(5.0, 2.0 + field.b);
	d *= inversesqrt(max(1.0,m2/(limit*limit)));
	vec2 margin = min(SCREEN_UV,1.0-SCREEN_UV)*logical_size;
	d *= smoothstep(0.5,limit+1.0,min(margin.x,margin.y));
	vec2 pixels = d / (logical_size*SCREEN_PIXEL_SIZE);
	// Ease through subpixel steps, favoring pixel centers between transitions.
	vec2 offset = floor(pixels)+smoothstep(vec2(0.12),vec2(0.88),fract(pixels));
	vec2 uv = clamp(SCREEN_UV+offset*SCREEN_PIXEL_SIZE,0.5*SCREEN_PIXEL_SIZE,vec2(1.0)-0.5*SCREEN_PIXEL_SIZE);
	COLOR = textureLod(scene,uv,0.0);
}
