shader_type canvas_item;
render_mode unshaded;
uniform sampler2D scene : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D cover : filter_linear, repeat_disable;
uniform sampler2D lit_props : filter_linear, repeat_disable;
uniform bool scenery;
uniform vec2 wall_span;
uniform float lip;
uniform float axis;
uniform float compression;
uniform vec2 world_size;
uniform bool effect;
uniform bool snow;
uniform bool bog;
uniform vec2 origin;
uniform float clock;

vec4 mirror_sample(vec2 uv){
 if(scenery)return textureLod(lit_props,uv,0.);
 return textureLod(scene,uv,0.);
}

void fragment(){
 float foot=axis;
 float coverage=COLOR.a;
 if(wall_span.y>0.){
  // Search upward from the receiver for the front edge in this column.
  float v0=(SCREEN_UV.y-wall_span.x)/wall_span.y;
  float edge=0.;
  float limit=(lip>0. ? lip : 76.)/(world_size.y*wall_span.y);
  float start=min(1.,floor(v0/TEXTURE_PIXEL_SIZE.y)*TEXTURE_PIXEL_SIZE.y);
  for(float y=start;y>0. && y>=v0-limit;y-=TEXTURE_PIXEL_SIZE.y){
   if(textureLod(TEXTURE,vec2(UV.x,y-.5*TEXTURE_PIXEL_SIZE.y),0.).a>=.5){
    edge=y;
    break;
   }
  }
  if(edge<=0.)discard;
  foot=wall_span.x+edge*wall_span.y;
  float v=edge-(SCREEN_UV.y-foot)/wall_span.y;
  if(v<0. || v>1.)discard;
  coverage=textureLod(TEXTURE,vec2(UV.x,v),0.).a;
 }
 float depth=(SCREEN_UV.y-foot)*world_size.y;
 if(lip>0. && depth>lip)discard;
 // Additive effects can have opaque black padding.
 if(effect)coverage*=smoothstep(.015,.32,max(COLOR.r,max(COLOR.g,COLOR.b)));
 if(depth<=0. || depth>=76. || coverage<.005)discard;
 vec3 mask=texture(cover,SCREEN_UV).rgb;
 float clarity=snow ? smoothstep(.04,.78,mask.r) : smoothstep(.015,.28,mask.r);
 float strength=snow ? mix(.045,.29,clarity) : mask.r;
 if(strength<.001)discard;
 float fade=smoothstep(0.,3.,depth)*(1.-smoothstep(23.,76.,depth))*(1.-mask.g);
 vec2 uv=vec2(SCREEN_UV.x,foot-(SCREEN_UV.y-foot)/compression);
 fade*=smoothstep(0.,4.,uv.y*world_size.y);
 if(fade<.001)discard;
 if(bog && mask.b>.001){
  vec2 p=origin+SCREEN_UV*world_size;
  uv.x+=mask.b*(.78*sin(p.y*.61+clock*1.9)+.43*sin(p.x*.11-p.y*.28+clock*1.3))/world_size.x;
 }
 vec2 blur=vec2(mix(2.4,.48,clarity)+depth*.012)/world_size;
 vec4 source=mirror_sample(uv)*.36;
 source+=.16*(mirror_sample(uv+blur)+mirror_sample(uv-blur)
   +mirror_sample(uv+vec2(blur.x,-blur.y))+mirror_sample(uv-vec2(blur.x,-blur.y)));
 vec3 reflected=source.rgb;
 if(scenery){
  reflected=source.rgb/max(source.a,.001);
  coverage=min(coverage,source.a);
 }
 float peak=max(reflected.r,max(reflected.g,reflected.b));
 vec3 tint=snow ? vec3(.77,.9,1.) : (bog ? vec3(.78,.96,.86) : vec3(.96,.94,.92));
 reflected*=tint/(1.+peak*.65);
 // An additive effect must not paint the pre-mirror floor over a dark reflection.
 if(effect)reflected=max(reflected-textureLod(scene,SCREEN_UV,0.).rgb,vec3(0.));
 COLOR=vec4(reflected,coverage*fade*strength*(effect ? 1.25 : 1.));
}
