using System;
using System.IO;
using System.Threading.Tasks;
class March {
 static double[] table=new double[64*64*64];
 static double Sat(double v){return v<0?0:v>1?1:v;}
 static double S(double x){return x*x*(3-2*x);}
 static double L(double a,double b,double t){return a+(b-a)*t;}
 static double N(double x,double y,double z){
  x+=128;y+=128;z+=128;
  int i=(int)x,j=(int)y,k=(int)z;
  double u=S(x-i),v=S(y-j),w=S(z-k);
  int a=i&63,b=(i+1)&63,c=(j&63)<<6,d=((j+1)&63)<<6,e=(k&63)<<12,f=((k+1)&63)<<12;
  return L(L(L(table[a+c+e],table[b+c+e],u),L(table[a+d+e],table[b+d+e],u),v),
           L(L(table[a+c+f],table[b+c+f],u),L(table[a+d+f],table[b+d+f],u),v),w);
 }
 static double Trace(double x,double y,double t,int kind){
  bool torch=kind==3, ice=kind==2;
  double r=Math.Sqrt(x*x+y*y), a=Math.Atan2(y,x);
  double turn=t*(kind==1?-4:3),u=Math.Cos(turn)*x-Math.Sin(turn)*y,v=Math.Sin(turn)*x+Math.Cos(turn)*y;
  double ct=Math.Cos(t*2),st=Math.Sin(t*2),drift=Math.Sin(t*5+4*r);
  double ring=ice?Math.Max(Math.Abs(u),Math.Max(Math.Abs(0.5*u+0.866*v),Math.Abs(0.5*u-0.866*v))):r;
  double trans=1,light=0,h=0.5-y*0.5;
  double dx=torch?x+.20*h*Math.Sin(9*h-t*2):u,dy=torch?y:v;
  double sweep=0.5+0.5*Math.Cos(5*a+turn+9*r+drift);
  for(int j=0;j<56;j++){
   double z=(j+.5)/28-1;
   double p=dx*2.8+ct+kind*4,q=dy*2.8+st+0.65*drift,s=z*3+2*ct;
   double warp=N(p,q,s)-.5;
   double n=N(2*p+warp*2,2*q-warp,2*s)+.45*N(4*p,4*q+warp,4*s)+.2*N(8*p,8*q,8*s);
   double heat;
   if(torch){
    double width=.64-.45*h;
    double xx=dx+warp*.45;
    heat=Sat((1-(xx*xx+z*z)/(width*width)-h*.87+(n-.78)*1.65)*1.2)*Sat(h*14)*Sat((1-h)*8);
   }else if(ice){
    double shell=Math.Abs(ring+.36*Math.Abs(z)-.77);
    double vein=Math.Abs(Math.Abs(u*.8+v*.54+z*.3)-.37+.08*warp);
    heat=Sat(1-shell*9+warp*.42)*(0.32+.45*Sat(1-vein*23)+.36*sweep+.22*n);
   }else{
    double d=ring-.655+.135*warp+.06*drift;
    heat=Sat(1-d*d*11-z*z*3.4+(n-.86)*1.48+.35*warp);
    heat*=.55+.45*sweep;
   }
   double alpha=1-Math.Exp(-heat*heat*.24);
   light+=trans*alpha*(.16+.84*heat*heat);
   trans*=1-alpha;
  }
  return Sat(light);
 }
 static void Main(){
  var rng=new Random(17723);
  for(int i=0;i<table.Length;i++)table[i]=rng.NextDouble();
  for(int k=0;k<4;k++){
   int w=k==3?20:32,h=k==3?26:32,n=new int[]{156,156,78,20}[k];
   byte[] data=new byte[w*h*n];
   Parallel.For(0,n,new ParallelOptions{MaxDegreeOfParallelism=5}, frame=>{
    for(int y=0;y<h;y++)for(int x=0;x<w;x++){
     double total=0;
     for(int sample=0;sample<4;sample++)
      total+=Trace((x+.25+.5*(sample%2))*2/w-1,(y+.25+.5*(sample/2))*2/h-1,frame*Math.PI*2/n,k);
     data[(frame*h+y)*w+x]=(byte)Math.Round(total*63.75);
    }
   });
   File.WriteAllBytes("march/"+k+".raw",data);
   Console.WriteLine(k+" "+data.Length);
  }
 }
}
