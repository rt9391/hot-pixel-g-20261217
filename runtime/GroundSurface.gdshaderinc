#define HOT_GROUND_SURFACE
global uniform sampler2D hot_ground_mask : filter_linear,repeat_disable;
global uniform vec4 hot_ground_bounds;
uniform float hot_ground_wet;
global uniform bool hot_has_floor_fire;
global uniform sampler2D hot_fire_reflection : filter_linear,repeat_disable;

// Remove only the fire RGB, leaving sky and other lamp colours intact.
// Their moments must also exclude fire or a streak will follow an invisible lamp.
vec3 hot_floor_fire(vec2 uv,vec2 tile,inout vec3 other,inout vec4 field){
 if(!hot_has_floor_fire)return vec3(0.);
 vec2 margin=vec2(1.,3.)/vec2(textureSize(hot_fire_reflection,0));
 vec2 p=(tile+clamp(uv,margin,1.-margin))/vec2(2.,6.);
 other=max(other-texture(hot_fire_reflection,p+vec2(0.,1./3.)).rgb,vec3(0.));
 field=texture(hot_fire_reflection,p+vec2(0.,2./3.));
 return texture(hot_fire_reflection,p).rgb;
}

// The source height still defines a light direction directly below a lamp.
// Blend the two specular responses, so their halfway vectors cannot form a third glint.
float hot_floor_specular(vec3 normal, vec2 axis, vec4 field, float exponent) {
	vec3 broad = normalize(vec3(axis, 0.48));
	vec3 eye = vec3(0.0, 0.0, 1.0);
	float nh = clamp(dot(normal, normalize(eye + broad)), 0.0, 1.0);
	float ambient = max(dot(normal, broad), 0.0) * pow(nh, exponent);
	// XY and height are both weighted sums. Normalize in 3D before dividing by weight.
	vec3 offset = vec3(field.xy * 128.0 * vec2(1.0, 1.34), field.a * 8192.0);
	vec3 lamp = offset / max(length(offset), 0.0001);
	nh = clamp(dot(normal, normalize(eye + lamp)), 0.0, 1.0);
	float local = max(dot(normal, lamp), 0.0) * pow(nh, exponent);
	return mix(ambient, local, field.z / (field.z + 0.48));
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
 float hollow=hot_ground_hollow(ink);
 vec2 water=dry_finish ? vec2(0.) : hot_ground_water(x,hollow,hot_ground_wet);
 float film=dry_finish ? (ice ? .76 : (worn ? .22 : .47)) : water.x;
 float pool=water.y;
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
  float drift=6.*tilt.x+1.7*sin(.21*p.y)+5.*(hot_ground_noise(x/6.)-.5);
  for(int i=0;i<4;i++){
   vec2 tile=vec2(float(i%2),float(i/2));
   vec4 s=hot_radiance_sector(local,tile);
   vec2 sector_direction=hot_radiance_direction(s,i);
   vec4 field=hot_key_sector(p,tile);
   vec3 other=s.rgb;
   vec3 fire=hot_floor_fire(local,tile,other,field);
   float match_key;
   vec3 light=hot_sector_light(sector_direction,field,0.,match_key);
   float h=max(0.,dot(normal,normalize(light+view)));
   glint+=other*pow(min(1.,h),mix(19.,44.,pool))+fire;
   if(!dry_finish)streak_energy+=fire;
   if(!dry_finish && match_key>.001){
    vec2 from_key=-field.xy*(128./max(field.z,.0001));
    float lateral=(from_key.x+drift)/(3.+max(from_key.y,0.)*.096);
    float streak=exp(-lateral*lateral-abs(from_key.y-40.)/39.)*smoothstep(4.,29.,from_key.y);
    streak_energy+=other*match_key*streak;
   }
  }
  streak_energy=min(streak_energy,direct_energy)*(.58*film+1.38*pool)*(.60+.55*grit);
 }
 vec3 spec=(glint*.50+energy*(.025+.10*pool))*(.69+.35*grit)*film;
 if(dry_finish){
  vec3 tint=ice ? vec3(.76,.91,1.) : vec3(1.);
  spec=tint*film*(.29*glint+.012*energy)*(.8+.2*grit);
 }
#ifndef HOT_CAMP_GI
 if(!dry_finish && film>.01 && hot_sky.a!=0.){
  vec3 sky_dir=normalize(vec3(cos(hot_sky.a),sin(hot_sky.a),.68));
  float horizon=pow(clamp(dot(normal,normalize(view+sky_dir)),0.,1.),20.);
  float patch=hot_sky_window(p);
  spec+=hot_sky.rgb*patch*(.055*film+.15*pool+.36*film*horizon)*(.42+grit)*(1.-.28*coverage);
 }
#endif
 // Limit reflected light on dark material so the artwork stays legible.
 spec=min(spec,vec3(.024)+lit*(dry_finish ? .48 : 1.15));
 spec/=1.+spec*1.8;
 if(ice){
  // Fade the capped highlight: strong glints otherwise saturate inside the feather.
  vec2 border=min(uv,1.-uv)/pixel;
  float opacity=textureLod(atlas,uv,0.).a;
  spec*=opacity*opacity*smoothstep(.5,12.,min(border.x,border.y));
 }
 // A narrow reflected source needs headroom after the broad material lobe is capped.
 vec3 reflected=vec3(0.);
 if(!dry_finish){
  reflected=.42*streak_energy/(vec3(1.)+streak_energy);
 }
 return tone*ao+(spec+reflected)*(1.-.08*coverage);
}
