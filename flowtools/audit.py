from PIL import Image
import numpy as np,json
from pathlib import Path
def check(p,cols,w,h,g,count,opaque=False):
 a=np.asarray(Image.open(p).convert('RGBA')).astype(float)
 edges=[]
 for i in range(count):
  x=i%cols*(w+2*g)+g;y=i//cols*(h+2*g)+g
  b=a[y:y+h,x:x+w]
  sig=b[:,:,0] if opaque else b[:,:,:3].max(axis=2)*b[:,:,3]/255
  edges.append(max(sig[0].max(),sig[-1].max(),sig[:,0].max(),sig[:,-1].max()))
 return edges
def stat(title,e):print(title,len(e),sum(v>10 for v in e),round(max(e),2))
for k in range(3):stat(k,check(f'flowtools/fx{k}.png',13,128,128,0,78))
stat('wall',sum([check(f'runtime/pixel_assets/firewall-{i}.png',13,144,400,0,26) for i in (0,2)],[]))
d=Path('runtime/baked/library')
j=json.load(open(d/'catalog.json'))
for p,v in j['resources'].items():
 if 'ExterminatorFire' in p:stat('bolt',sum([check(d/j['clips'][h]['pages'][0],15,128,128,4,61,True) for h in v.values()],[]))

for k in range(3,7):stat(k,check(f'flowtools/fx{k}.png',13,128,128,0,78))
for c in j['clips'].values():
 if c.get('flow_replacement'):
  for f in c['pages']+c.get('emission_pages',[]):
   stat(f,check(d/f,c['columns'],2*c['size'][0],2*c['size'][1],4,c['capacity']))

stat('purple',sum([check(f'runtime/pixel_assets/firewall_purple-{i}.png',7,144,400,0,28) for i in (0,2)],[]))
stat('brazier',check('runtime/baked/elemental/brazier.png',20,60,78,0,20))
