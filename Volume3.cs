using System;
using System.IO;
using System.Threading.Tasks;

class Volume3 {
 const int Z=96;
 static double[] noise=new double[262144];
 static double C(double x){return x<0?0:x>1?1:x;}
 static double L(double a,double b,double t){return a+(b-a)*t;}
 static double S(double x){return x*x*(3-2*x);}
 static double N(double x,double y,double z){
 x+=128;y+=128;z+=128;int i=(int)x,j=(int)y,k=(int)z;
 double u=S(x-i),v=S(y-j),w=S(z-k);
 int a=i&63,b=(i+1)&63,c=(j&63)<<6,d=((j+1)&63)<<6,e=(k&63)<<12,f=((k+1)&63)<<12;
 return L(L(L(noise[a+c+e],noise[b+c+e],u),L(noise[a+d+e],noise[b+d+e],u),v),
 L(L(noise[a+c+f],noise[b+c+f],u),L(noise[a+d+f],noise[b+d+f],u),v),w)-.5;}
 static byte B(double x){return (byte)Math.Round(C(x)*255);}
 static void Render(int kind,int frame,int n,int W,int H,byte[] bytes){
 bool flame=kind==3,ice=kind==2,serpent=kind==1;
 double t=2*Math.PI*frame/n;
 int D=W*H;
 float[] density=new float[D*Z], temp=new float[D*Z],sun=new float[D*Z],bounce=new float[D*Z];
 for(int j=0;j<H;j++)for(int i=0;i<W;i++){
 double x=(i+.5)*2/W-1,y=(j+.5)*2/H-1,r=Math.Sqrt(x*x+y*y),a=Math.Atan2(y,x),h=(1-y)*.5;
 if(!flame&&(r>.968))continue;
 double adv=a+(serpent?1:-1)*t+1.4*r;
 double u=Math.Cos(adv)*r,v=Math.Sin(adv)*r;
 double eddy=Math.Sin(7*a+2*t+6*r)*.023+Math.Sin(4*a-3*t-3*r)*.032;
 double fil=Math.Cos((serpent?3:5)*a+(serpent?4:-3)*t+4*r);
 double edge=.61+eddy+.035*fil;
 double sec=(a-.36*Math.Sin(t)-t/4)*8/Math.PI;
 double facet=Math.Abs(sec-Math.Round(sec)),crystal=r*Math.Cos(facet*Math.PI/8);
 double wave=Math.Sin(8*h-t), wave2=Math.Cos(13*h-2*t+3*x);
 double px=x+.18*h*wave+.09*h*wave2,py=Math.Cos(6*h-t),pz=Math.Sin(6*h-t);
 double ramp=C((.97-r)*12)*C((r-.13)*7);
 double width=.73-.52*h;
 for(int k=0;k<Z;k++){
 double z=(k+.5)*2/Z-1;
 if(!flame&&Math.Abs(z)>.52)continue;
 double rho,heat;
 if(flame){
 double s=px*2.3, q=py*1.15+.25*x, l=z*2.5+pz;
 double warp=N(s,q,l);
 double twist=N(2*s+warp*1.9,2*q+warp,2*l);
 double f=warp+.56*twist+.27*N(4*s+twist*2,4*q,4*l)+.12*N(8*s,8*q+warp,8*l);
 double dx=px+f*.31;
 double fuel=.96-(dx*dx+z*z*1.8)/(width*width)-h*.99+f*1.28;
 double split=.32*Math.Cos(13*x+wave2+z*3.1+h*2);
 fuel+=split*.7;
 rho=C(fuel*2.7)*C(h*12)*C((1-h)*10);
 heat=C(.23+.55*fuel+.37*(1-h)+.35*twist);
 }else if(ice){
 double groove=Math.Abs(crystal-.615)+.64*Math.Abs(z);
 double frost=N(9*u,9*v,8*z);
 double seam=C(1-Math.Abs(facet-.44+frost*.1)*24);
 double crack=C(1-Math.Abs(N(5*u+z,6*v,3*z)+.04*frost)*31);
 double depth=.187+.045*Math.Cos(sec*Math.PI*.5+2*t)+.018*frost;
 rho=C((depth-groove)*72)*ramp;
 heat=C(.15+.4*Math.Pow(.5+.5*Math.Sin(4*sec*Math.PI/8+3*t+z*6),3)+.36*seam+.57*crack+.32*C(1-Math.Abs(crystal-.63)*18)+.17*frost);
 }else{
 double f=N(3.6*u,3.6*v,4*z+kind*7);
 double b=N(8*u+1.7*f,8*v-f,7*z);
 double detail=N(18*u+b,18*v-2*f,16*z);
 double turbulence=f+.52*b+.23*detail+.105*N(32*u,32*v,32*z);
 double radius=r-edge-.175*turbulence;
 double body=1-radius*radius*27-z*z*15;
 double strand=Math.Abs(radius+.095*fil+.055*Math.Sin(7*z+adv*4));
 double ridge=C(1-strand*23);
 rho=C(body*1.7+.55*turbulence)*ramp;
 heat=C(.15+.53*body+.52*turbulence+.32*ridge+.13*fil);
 }
 if(!flame&&r<.635&&Math.Abs(z)<.39){
 double veil=N(u*6+1.8*z,v*6,4*z+kind*9);
 double curls=N(u*11+veil*2,v*11+z*3,7*z);
 double inside=C((.63-r)*6)*C(1-z*z*7);
 double cloud=inside*(.042+.34*C((veil+curls*.45-.06)*3));
 double glow=C(.055+.55*C((veil+.55*curls-.135)*3));
 heat=(heat*rho+glow*cloud)/Math.Max(.00001,rho+cloud);
 rho=C(rho+cloud);
 }
 int p=k*D+j*W+i;density[p]=(float)rho;temp[p]=(float)heat;
 }}
 // Attenuate key light through the actual density. Scatter emitted energy along six axes.
 for(int k=0;k<Z;k++)for(int j=0;j<H;j++)for(int i=0;i<W;i++){
 int p=k*D+j*W+i;
 double key=k>0&&i>0&&j>0?sun[p-D-W-1]:1;
 sun[p]=(float)(key*(1-density[p]*.17));
 }
 for(int axis=0;axis<3;axis++){
 int stride=axis==0?1:axis==1?W:D,len=axis==0?W:axis==1?H:Z;
 for(int start=0;start<D*Z;start+=stride*len)for(int o=0;o<stride;o++){
 double l=0,m=0;
 for(int k=0;k<len;k++){
 int p=start+o+stride*k,q=start+o+stride*(len-1-k);
 bounce[p]+=(float)(l/6);bounce[q]+=(float)(m/6);
 l=l*(.91-.13*density[p])+.22*density[p]*temp[p]*temp[p];
 m=m*(.91-.13*density[q])+.22*density[q]*temp[q]*temp[q];
 }}}
 for(int i=0;i<D;i++){
 double R=0,G=0,A=0,F=0;
 for(int k=0;k<Z&&A<.999;k++){
 int p=k*D+i;
 if(density[p]<=0)continue;
 double heat=C(temp[p]*.83+bounce[p]*.39+sun[p]*.12);
 double alpha=(1-A)*(1-Math.Exp(-density[p]*(ice?.19:.127)));
 double hot=heat*heat,white=hot*hot*hot;
 double cr,cg,cb;
 if(flame){cr=1.52*heat+.28;cg=.028+hot*1.02;cb=.015+.51*white;}
 else if(ice){cr=.055+hot*1.19;cg=.26+heat*.88;cb=.53+heat*.74;}
 else if(serpent){cr=.19+.81*hot+.39*white;cg=.025+.3*hot+.9*white;cb=.46+heat*.85;}
 else{cr=.29+heat*.95;cg=.012+.25*hot+.98*white;cb=.52+.74*heat-.3*hot;}
 if(!flame){
 double dim=.35+.65*C(heat*2.1);
 cr*=dim;cg*=dim;cb*=dim;
 }
 R+=alpha*cr;G+=alpha*cg;F+=alpha*cb;A+=alpha;
 }
 int b0=4*(frame*D+i);
 if(A>.001){bytes[b0]=B(R/A);bytes[b0+1]=B(G/A);bytes[b0+2]=B(F/A);bytes[b0+3]=B(A);}
 }}
 static void Main(string[] args){
 var rng=new Random(412);
 for(int i=0;i<noise.Length;i++)noise[i]=rng.NextDouble();
 for(int k=0;k<4;k++){
 int w=k==3?40:64,h=k==3?52:64,n=new int[]{156,156,78,96}[k];
 var data=new byte[n*w*h*4];
 Parallel.For(0,args.Length>0?1:n,new ParallelOptions{MaxDegreeOfParallelism=5},f=>Render(k,f,n,w,h,data));
 File.WriteAllBytes("volume3/"+k+".raw",data);
 Console.WriteLine(k);
 }}
}
