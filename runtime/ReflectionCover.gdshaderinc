uniform float finish;
uniform float polished_strength;
varying vec2 world;

void vertex(){
 world=(MODEL_MATRIX*vec4(VERTEX,0.,1.)).xy;
}

void fragment(){
 float a=COLOR.a;
 // Red: reflection strength (ice coverage on snow), green: occlusion, blue: pool.
 vec3 field=vec3(0.);
 if(finish==5.){
  // Native bog pond: use the authored silhouette, without procedural wetness.
  field.r=.43;
 }else if(finish<0.){
  field.g=1.;
 }else if(finish==3.){
  vec2 edge=min(UV,1.-UV)/TEXTURE_PIXEL_SIZE;
  a*=smoothstep(.5,12.,min(edge.x,edge.y));
  field.r=1.;
 }else if(finish==2.){
  field.r=polished_strength;
 }else if(finish>0. && finish<=1.){
  vec3 ink=pow(max(COLOR.rgb,vec3(0.)),vec3(1./2.2));
  vec2 p=floor(world);
  vec2 water=hot_ground_water(p*vec2(1.,1.35),hot_ground_hollow(ink),finish);
  float film=water.x*water.x*mix(.65,1.,hot_ground_hash(p));
  field.r=mix(.105*film,.34,water.y);
  field.b=water.y;
 }
 COLOR=vec4(field,a);
}
