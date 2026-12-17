shader_type canvas_item;
render_mode unshaded, blend_add;
varying vec3 shape;
void vertex(){
 shape = INSTANCE_CUSTOM.xyz;
}
void fragment(){
 vec2 q = abs((UV - 0.5) * (shape.xy + 40.0));
 vec2 r = shape.xy * 0.5;
 float corner = 0.48*min(r.x,r.y);
 vec2 v = max(q-r+corner, vec2(0.0));
 float d = shape.z > 0.5 ? max(0.0,length(q/r)-1.0)*min(r.x,r.y) : max(0.,length(v)-corner);
 float w = exp(-d*0.19)*(1.0-smoothstep(12.0,20.0,d));
 COLOR=vec4(w,w*w,0.0,1.0);
}
