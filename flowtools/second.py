from pack import *
fields=[Image.open(root/f'fx{k}.png') for k in range(7)]
done=set()
for path,tracks in j['resources'].items():
 if 'EnvironmentalEffects/FirePatch' in path:k=3
 elif 'explosion_1_frames' in path or 'explosion_grenade.tscn' in path:k=4
 elif '/fire/fire_column.tscn' in path:k=5
 else:continue
 for name,key in tracks.items():
  if key in done:continue
  done.add(key)
  c=j['clips'][key];w,h=c['size'];n=c['capacity'];cols=c['columns']
  assert c['upscale']==1 and c['gutter']==2 and len(c['pages'])==1
  p=lib/c['pages'][0];old=Image.open(src/p).convert('RGBA')
  out=Image.new('RGBA',tuple(x*2 for x in old.size))
  em=Image.new('RGBA',out.size)
  for i in range(n):
   x=i%cols*(w+4)+2;y=i//cols*(h+4)+2
   base=old.crop((x,y,x+w,y+h))
   mask=base.getchannel('A')
   box=mask.point(lambda t:255*(t>15)).getbbox()
   if not box:continue
   l,t,r,b=box
   u=i/(n-1)
   f=round(u*77)
   if k==3:f={'start':i-n,'idle':round(i*78/n),'end':i}[name]%78
   a=tile(fields[k],f)
   if k==5:a=a.crop((12,0,116,128))
   if k==4 and u<.14:a=a.crop((20,20,108,108)) if i==0 else a
   # Register the plume to the native key's base and extent, with space for soft edges.
   l=max(0,l-3);t=max(0,t-3);r=min(w,r+3);b=min(h,b+3)
   a=a.resize(((r-l)*2,(b-t)*2),Image.Resampling.LANCZOS)
   v=np.array(a,dtype=float)/255
   yy,xx=np.mgrid[:a.height,:a.width]
   border=np.minimum.reduce([yy,xx,a.height-1-yy,a.width-1-xx])
   v[:,:,3]*=np.clip((border-1)/5,0,1)*mask.getextrema()[1]/255
   if k in (3,5):
    # Soften corners without shifting the bottom contact point.
    rho=np.hypot((xx+.5)/a.width-.5,((yy+.5)/a.height-.55)*.84)*2
    v[:,:,3]*=np.clip((1.-rho)/.21,0,1)
   if k==4:
    v[:,:,3]*=min(1,(1-u)*3.2)
    radius=np.hypot((xx+.5)/a.width-.5,(yy+.5)/a.height-.5)*2
    v[:,:,3]*=np.clip((1.-radius)/.25,0,1)
    v[:,:,:3]**=1.45
    v[:,:,:3]*=1.04 if u<.12 else .86
   if k==5:v[:,:,3]*=min(1.,(1-u)*4)
   if 'Purple' in path:
    r0,g0,b0=v[:,:,:3].copy().transpose(2,0,1)
    v[:,:,:3]=np.stack([r0*.6+g0*.38,g0*.36+b0*.58,r0],-1)
   pos=((x+l)*2,(y+t)*2)
   out.paste(Image.fromarray(np.uint8(np.clip(v,0,1)*255)),pos)
   if k==4:
    v[:,:,:3]*=np.clip((.65-u)*3,0,1)*(.65 if u<.1 else .24)*v[:,:,3:]
    em.paste(Image.fromarray(np.uint8(np.clip(v,0,1)*255)),pos)
  save(out,dst/p)
  if c.get('emission_pages'):save(em,dst/lib/c['emission_pages'][0])
  c.update(upscale=2,inferred=0,flow_replacement=True)
(dst/lib/'catalog.json').write_text(json.dumps(j,separators=(',',':')))
for name,n,sz in [('brazier',20,(60,78))]:
 a=Image.new('RGBA',(n*sz[0],sz[1]))
 for i in range(n):
  c=tile(fields[6],round(i*78/n)).resize(sz,Image.Resampling.LANCZOS)
  a.paste(c,(i*sz[0],0))
 save(a,dst/'flow/torch.png' if name=='torch' else dst/'baked/elemental/brazier.png')
save(fields[6],dst/'flow/torch.png')
print('clips',len(done))
