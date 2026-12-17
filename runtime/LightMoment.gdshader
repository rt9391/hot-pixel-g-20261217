shader_type canvas_item;
render_mode unshaded, blend_add;
varying vec3 data_key;
void vertex(){
 data_key=INSTANCE_CUSTOM.xyz;
}
void fragment(){
 vec2 q=(1.0-2.0*UV)*vec2(1.0,-1.0);
 float r2=dot(q,q);
 float weight=data_key.y*(1.0-smoothstep(0.22,1.0,r2))/(0.13+4.0*r2);
 // Signed offset and weight. No radiance is added to the scene here.
 // blend_add multiplies RGB by alpha. Encode weighted lamp height in alpha.
 float h=clamp(data_key.z,1.,112.)/8192.;
 float a=sqrt(h*weight);
 COLOR=vec4(vec3(q*(data_key.x/128.0),1.)*(a/h),a);
}

