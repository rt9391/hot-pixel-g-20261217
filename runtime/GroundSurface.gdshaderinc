global uniform sampler2D hot_ground_mask : filter_linear,repeat_disable;
global uniform vec4 hot_ground_bounds;
uniform float hot_ground_wet;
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
vec3 hot_ground_finish(vec3 lit,vec3 ink,vec3 n,sampler2D atlas,vec2 uv,vec2 pixel,float hot_indirect_share){
 if(hot_scene_light_settings.x<2.5 || hot_rc_bounds.z<=0.0 || hot_ground_bounds.z<=0.0)return lit;
 vec2 p=hot_world_fragment;
 vec2 m=(p-hot_ground_bounds.xy)/hot_ground_bounds.zw;
 vec2 mask=texture(hot_ground_mask,m).rg;
 // Visibility of the direct beam already comes from RC. Keep a small contact
 // term for unresolved creases; occlude the indirect part in linear light.
 float indirect=clamp(hot_indirect_share,0.,1.);
 float coverage=clamp(mask.x,0.,1.);
 if(hot_ground_wet<0.0){
  // First and second moments separate overlapping footprints from a single object.
  float neighbors=clamp(mask.x*mask.x-mask.y,0.,1.);
  float toe=1.-textureLod(atlas,uv+vec2(0.,pixel.y*4.),0.).a;
  float edge=1.-textureLod(atlas,uv+vec2(0.,pixel.y*10.),0.).a;
  float base=coverage*(.11+.26*toe+.19*edge);
  float crease=min(.76,base+.29*neighbors);
  return lit*pow(1.-crease*mix(.16,1.,indirect),1./2.2);
 }
 float ao=pow(1.-.69*coverage*mix(.18,1.,indirect),1./2.2);
 if(hot_ground_wet==0.)return lit*ao;
 bool dry_finish=hot_ground_wet>1.;
 bool ice=hot_ground_wet==3.;
 bool worn=hot_ground_wet==4.;
 vec2 x=floor(p)*vec2(1.,1.35);
 float grit=hot_ground_hash(floor(p));
 float hollow=1.-smoothstep(.045,.29,dot(ink,vec3(.3,.59,.11)));
 float depth=.51*hot_ground_noise(x/68.)+.29*hot_ground_noise(x/22.)+.20*hot_ground_noise(x/6.)+.095*hollow+(hot_ground_wet-.68);
 float film=dry_finish ? (ice ? .76 : (worn ? .22 : .47)) : smoothstep(.32,.72,depth);
 float pool=dry_finish ? 0. : smoothstep(.757,.83,depth);
 vec2 local=hot_radiance_uv(p);
 vec3 direct_energy=texture(hot_rc_direct,local).rgb;
 vec3 energy=direct_energy;
 if(hot_rc_has_local_light)energy+=texture(hot_rc_local_light,local).rgb;
 vec3 tone=lit*mix(vec3(1.),vec3(.78,.84,.89),film)*(1.-.085*hollow);
 if(dry_finish)tone=lit;
 vec2 tilt=n.xy*mix(.85,.14,pool)+vec2(grit-.5,hot_ground_hash(x+4.)-.5)*.11;
 vec3 normal=normalize(vec3(tilt,1.));
 vec3 view=normalize(vec3(0.,.83,1.));
 vec3 glint=vec3(0.);
 vec3 streak_energy=vec3(0.);
 if(film>.01){
  vec4 key=hot_key_light(p);
  vec2 to_key=key.xy*key.z;
  vec3 key_light=normalize(vec3(to_key*vec2(1.,1.34),hot_key_height(p)));
  for(int i=0;i<4;i++){
   vec4 s=hot_radiance_sector(local,vec2(float(i%2),float(i/2)));
   vec2 sector_direction=hot_radiance_direction(s,i);
   float match_key=key.w*smoothstep(.42,.94,dot(sector_direction,key.xy));
   vec3 light=normalize(mix(normalize(vec3(sector_direction,.48)),key_light,match_key));
   float h=max(0.,dot(normal,normalize(light+view)));
   glint+=s.rgb*pow(min(1.,h),mix(19.,44.,pool));
   streak_energy+=s.rgb*match_key;
  }
  if(!dry_finish && key.w>.001){
   vec2 from_key=-to_key;
   float drift=6.*tilt.x+1.7*sin(.21*p.y)+5.*(hot_ground_noise(x/6.)-.5);
   float lateral=(from_key.x+drift)/(3.+max(from_key.y,0.)*.096);
   float streak=exp(-lateral*lateral-abs(from_key.y-40.)/39.)*smoothstep(4.,29.,from_key.y);
   // Bound the reflected lobe by the direct energy at this pixel so walls interrupt it.
   streak_energy=min(streak_energy,direct_energy)*streak*(.58*film+1.38*pool)*(.60+.55*grit);
  }else{
   streak_energy=vec3(0.);
  }
 }
 vec3 spec=(glint*.50+energy*(.025+.10*pool))*(.69+.35*grit)*film;
 if(dry_finish){
  vec3 tint=ice ? vec3(.76,.91,1.) : vec3(1.);
  spec=tint*film*(.29*glint+.012*energy)*(.8+.2*grit);
 }
 if(!dry_finish && film>.01 && hot_sky.a!=0.){
  vec3 sky_dir=normalize(vec3(cos(hot_sky.a),sin(hot_sky.a),.68));
  float horizon=pow(clamp(dot(normal,normalize(view+sky_dir)),0.,1.),20.);
  float patch=hot_sky_window(p);
  spec+=hot_sky.rgb*patch*(.055*film+.15*pool+.36*film*horizon)*(.42+grit)*(1.-.28*coverage);
 }
 // Limit reflected light on dark material so the artwork stays legible.
 spec=min(spec,vec3(.024)+lit*(dry_finish ? .48 : 1.15));
 // A narrow reflected source needs headroom after the broad material lobe is capped.
 vec3 reflected=vec3(0.);
 if(!dry_finish){
  reflected=.42*streak_energy/(vec3(1.)+streak_energy);
 }
 return tone*ao+(spec/(1.+spec*1.8)+reflected)*(1.-.08*coverage);
}
