#version 430
layout(binding=0) uniform sampler3D field;
layout(binding=3) uniform sampler3D noiseTex;
uniform float t,size,orbit;
uniform int kind;
layout(location=0)out vec4 color;
layout(location=1)out vec4 diagnostic;
vec3 noise3(vec3 p){return textureLod(noiseTex,p/64.,0.).xyz-.5;}
mat2 rot(float x){return mat2(cos(x),sin(x),-sin(x),cos(x));}
void main(){
 vec2 uv=2.*gl_FragCoord.xy/size-1.;
 float h2=1.;
 color=vec4(0);diagnostic=vec4(0);
 if(h2<=0.)return;
 float halfD=sqrt(h2),stepSize=2.*halfD/192.;
 vec3 L=vec3(0);float T=1.,depth=0.,opacity=0.;

 vec3 edge=vec3(.72,.023,.002);
 vec3 core=vec3(2.4,.32,.016);
 vec3 hot=vec3(3.6,1.74,.35);
 for(int k=0;k<192;k++){
 vec3 p=vec3(uv,halfD-(float(k)+.5)*stepSize);
 p.xz=rot(orbit)*p.xz;
 vec3 q=p;
  q+=.155*vec3(cos(t),sin(t),cos(2.*t));
 vec3 n=noise3(q*4.4);
 vec3 b=noise3(q*10.+1.75*n);
 vec3 c=noise3(q*22.+1.6*b);
 float fine=noise3(q*47.+c*1.6).r;
 vec3 warp=n*.19+b*.084+c*.041;
 vec3 sampleP=p*1.105;
 vec4 v=textureLod(field,(sampleP+warp)*.5+.5,0.);
 float dens=max(0.,v.x*(1.+1.05*b.y+.62*c.z+.35*fine)-.09);
 dens*=1.-smoothstep(.78,.995,max(max(abs(p.x),abs(p.y)),abs(p.z)));
 if(dens<.001)continue;
 float swirl=noise3(q*6.25+2.8*n+1.12*b).x+.48*noise3(q*15.+2.2*b+c).g+.18*fine;
 float fire=clamp(.73*dens+.65*swirl+.17*n.y,0.,1.);
 float fil=exp(-abs(fire-.39)*78.);
 float sheet=exp(-abs(fire-.715)*48.);
 float emb=smoothstep(.38,1.,fire);
 float sigma=(kind==0?10.:7.)*dens;
 float absorb=1.-exp(-sigma*stepSize);
 vec3 scatter=edge*(.012+.17*v.y+.09*v.w)+hot*(.055*pow(v.y,3.)+.02*v.w);
 vec3 glow=mix(core,hot,emb*emb)*emb*(.18+1.65*v.z);
 glow+=core*.62*fil+mix(core,hot,.45)*sheet*1.58;
 float vein=exp(-abs(swirl+.22*(p.z-.4))*63.);
 vec3 rgb=scatter+glow*(.24+2.3*smoothstep(.03,.33,swirl))+vein*edge*(.25+v.y);
 float ribbon=exp(-abs(swirl-.16)*44.)*exp(-abs(dens-.46)*4.);
 rgb+=core*ribbon*1.86;
 rgb+=hot*pow(fire,6.)*.87;
 if(kind==4){
  float u=t/6.283185;
  float cool=smoothstep(.17,.69,u+.15*swirl-.09*dens);
  rgb=mix(rgb*(1.+2.*exp(-u*12.)),vec3(.095,.077,.067)*(.14+v.y*.95),cool);
 }
 L+=T*absorb*rgb;
 depth+=T*absorb*(p.z*.5+.5);
 T*=1.-absorb;
 opacity+=dens*stepSize;
 }
 color=vec4(L,1.-T);
 diagnostic=vec4(depth,1.-exp(-opacity*2.),1.-T,1.);
}
