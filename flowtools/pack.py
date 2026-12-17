from pathlib import Path
import json,os
import numpy as np
from PIL import Image,ImageFilter
root=Path(__file__).resolve().parent
dst=root.parent/'runtime'
src=dst.parents[1]/'hot_pixel_double/runtime'
def save(img,p):
 p.parent.mkdir(exist_ok=True)
 tmp=p.with_suffix('.new.png')
 img.save(tmp);os.replace(tmp,p)
def tile(a,i):
 x=i%13*128;y=i//13*128
 return a.crop((x,y,x+128,y+128))
wall,jet,burn=[Image.open(root/f'fx{k}.png') for k in range(3)]
save(jet,dst/'flow/jet.png');save(burn,dst/'flow/burn.png')
for purple,n,cols in [('',26,13),('_purple',28,7)]:
 for phase in range(2):
  p=Path('pixel_assets')/f'firewall{purple}-{phase*2}.png'
  sheet=Image.new('RGBA',Image.open(src/p).size)
  for i in range(n):
   a=tile(wall,round((2*i+phase)*39/n)).resize((144,400),Image.Resampling.LANCZOS)
   data=np.array(a)
   yy,xx=np.mgrid[:400,:144]
   # Roll the lateral ends of the arch into the trailing tongues.
   v=yy/399
   radius=np.hypot((xx/143-.51)/.51,(v-.49)/(.60+.16*v))
   roll=np.clip((.99-radius+.03*np.sin(yy*.095+xx*.04))/ .22,0,1)
   data[:,:,3]=(data[:,:,3]*roll**2*(3-2*roll)).astype('uint8')
   data[:,:,:3]=(data[:,:,:3]*np.array([.88,.65,.50])*(data[:,:,3:]/255)**.56).astype('uint8')
   a=Image.fromarray(data)
   if purple:
    r,g,b,w=a.split();a=Image.merge('RGBA',(Image.blend(r,g,.48),Image.blend(g,b,.66),r,w))
   sheet.paste(a,(i%cols*144,i//cols*400))
  save(sheet,dst/p)
lib=Path('baked/library')
j=json.loads((src/lib/'catalog.json').read_text())
clips=next(v for p,v in j['resources'].items() if 'ExterminatorFire.tscn' in p)
for name,key in clips.items():
 c=j['clips'][key];p=lib/c['pages'][0]
 old=Image.open(src/p)
 out=Image.new('RGBA',tuple(x*2 for x in old.size),(0,0,0,255))
 angle=dict(E=0,NEE=22.5,NE=45,NNE=67.5,N=90,SEE=-22.5,SE=-45,SSE=-67.5,S=-90)[name[5:]]
 for i in range(c['capacity']):
  x=i%15*68+2;y=i//15*68+2
  m=old.crop((x,y,x+64,y+64)).getchannel('R')
  bbox=m.point(lambda v:255*(v>18)).getbbox()
  if not bbox:continue
  # Only geometry and intensity statistics from the source are used.
  l,t,r,b=bbox
  a=tile(jet,i).transpose(Image.Transpose.FLIP_LEFT_RIGHT).resize((160,92)).rotate(angle,Image.Resampling.BICUBIC,expand=True)
  a=a.resize(((r-l)*2,(b-t)*2),Image.Resampling.LANCZOS)
  mask=m.point(lambda v:255*(v>18)).filter(ImageFilter.MaxFilter(5)).filter(ImageFilter.GaussianBlur(1.2)).crop(bbox).resize(a.size)
  rgb=np.asarray(a).astype(float)
  yy,xx=np.mgrid[:a.height,:a.width]
  border=np.minimum.reduce([yy,xx,a.height-1-yy,a.width-1-xx])
  rgb[:,:,3]*=np.clip((border-1)/4,0,1)
  rho=np.hypot((xx+.5)/a.width-.5,(yy+.5)/a.height-.5)*2
  rgb[:,:,3]*=np.clip((1.-rho)/.27,0,1)**1.5
  rgb=rgb[:,:,:3]*(rgb[:,:,3:]/255)**.65*(np.asarray(mask)[:,:,None]/255)*min(1.1,m.getextrema()[1]/215)
  out.paste(Image.fromarray(np.clip(rgb,0,255).astype('uint8')),((x+l)*2,(y+t)*2))
 save(out,dst/p);c.update(upscale=2,inferred=0)
(dst/lib/'catalog.json').write_text(json.dumps(j,separators=(',',':')))
