shader_type canvas_item;
render_mode unshaded, blend_add;
varying vec3 data_key;
varying flat vec2 tile;
void vertex(){
 data_key=INSTANCE_CUSTOM.xyz;
 int quadrant=int(round(INSTANCE_CUSTOM.w));
 tile=vec2(float(quadrant%2),float(quadrant/2));
}
void fragment(){
 // Battle stores a second set of quadrants for non-fire floor lighting.
 if(any(notEqual(floor(FRAGCOORD.xy/vec2(224.,192.)),tile)))discard;
 vec2 q=(1.0-2.0*UV)*vec2(1.0,-1.0);
 float r2=dot(q,q);
 float weight=data_key.y*(1.0-smoothstep(0.22,1.0,r2))/(0.13+4.0*r2);
 // Partition across the RC quadrants. Shares sum to one, including on axes.
 // Keep the split soft near the lamp, where an angular band collapses to a point.
 float half_width=max(.36*sqrt(r2),24./data_key.x);
 float row=mod(tile.y,2.);
 vec2 sign_xy=vec2(tile.x==row?1.:-1.,row==0.?1.:-1.);
 vec2 share=smoothstep(vec2(-half_width),vec2(half_width),q*sign_xy);
 weight*=share.x*share.y;
 // Signed offset and weight. No radiance is added to the scene here.
 // blend_add multiplies RGB by alpha. Encode weighted lamp height in alpha.
 float h=clamp(data_key.z,1.,112.)/8192.;
 float a=sqrt(h*weight);
 COLOR=vec4(vec3(q*(data_key.x/128.0),1.)*(a/h),a);
}

