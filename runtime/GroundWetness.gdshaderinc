float hot_ground_hash(vec2 p){
 uvec2 cell=uvec2(ivec2(p));
 uint h=cell.x*1597334677u ^ cell.y*3812015801u;
 h=(h^(h>>16u))*2246822519u;
 h=(h^(h>>13u))*3266489917u;
 return float(h^(h>>16u))*(1.0/4294967296.0);
}
float hot_ground_noise(vec2 p){
 vec2 i=floor(p),f=fract(p);
 f=f*f*(3.0-2.0*f);
 return mix(mix(hot_ground_hash(i),hot_ground_hash(i+vec2(1.,0.)),f.x),
  mix(hot_ground_hash(i+vec2(0.,1.)),hot_ground_hash(i+1.),f.x),f.y);
}
float hot_ground_hollow(vec3 ink){
 return 1.-smoothstep(.045,.29,dot(ink,vec3(.3,.59,.11)));
}
vec2 hot_ground_water(vec2 x,float hollow,float wet){
 float depth=.51*hot_ground_noise(x/68.)+.29*hot_ground_noise(x/22.)+.20*hot_ground_noise(x/6.)+.095*hollow+(wet-.68);
 return vec2(smoothstep(.32,.72,depth),smoothstep(.757,.83,depth));
}
