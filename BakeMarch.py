from pathlib import Path
import json,math
from PIL import Image
root=Path(__file__).resolve().parent
out=root/'march'
b=root/'runtime/baked'
catalog=json.loads((b/'elemental/catalog.json').read_text())
library=json.loads((b/'library/catalog.json').read_text())
def byte(v):return min(255,max(0,round(v)))
def visible(p):return max(p[:3])*p[3]>=32*255
for kind,(key,c) in enumerate(catalog['clips'].items()):
    src=library['clips'][library['resources'][key+'::SpriteFrames_llj6a']['default']]
    atlas=Image.open(b/'library'/src['pages'][0]).convert('RGBA')
    n=c['frames']
    sheet=Image.new('RGBA',(520,40*(n//13)))
    mask=Image.new('RGBA',sheet.size)
    field=(out/f'{kind}.raw').read_bytes()
    assert len(field)==n*1024
    tint=[(.74,.28,1),(.43,.24,1),(.22,.64,1)][kind]
    energy=[]
    for f in range(n):
        k=src['indices'][f*26//n][0]
        x,y=k%25*40+4,k//25*40+4
        source=atlas.crop((x,y,x+32,y+32))
        pixels=[]; light=[]
        for j,p in enumerate(source.get_flattened_data()):
            r,g,blue,a=p
            h=field[f*1024+j]/255
            v=max(r,g,blue)
            # Keep the original projected footprint, including transparent and dark gaps.
            edge=min(1,max(0,(v*a/255-32)/62))
            power=h**1.45
            if kind==2:
                channels=(r*.81+power*139,g*.98+power*156,blue*1.22+power*138)
            elif kind==1:
                channels=(r*.72+power*125,g*.65+power*158,blue*1.12+power*75)
            else:
                channels=(r*.94+power*147,g*.65+power*194,blue*.9+power*96)
            q=tuple(byte(min(v*1.46,col)*edge+base*(1-edge)) for col,base in zip(channels,p))+(a,)
            if visible(q)!=visible(p):q=p
            pixels.append(q)
            e=(max(q[:3])/255)**1.7*a/255*(.26+.74*h)
            light.append(e)
        assert all(visible(p)==visible(q) and p[3]==q[3] for p,q in zip(source.get_flattened_data(),pixels))
        tile=Image.new('RGBA',(32,32));tile.putdata(pixels)
        origin=(f%13*40+4,f//13*40+4)
        sheet.paste(tile,origin)
        energy.append((origin,light))
    previous=Image.open(b/'elemental'/c['emission'])
    target=sum(previous.getchannel('B').get_flattened_data())/255/n
    for origin,light in energy:
        gain=target/max(.001,sum(light))
        tile=Image.new('RGBA',(32,32))
        tile.putdata([tuple(byte(255*e*gain*t) for t in tint)+(byte(255*e),) for e in light])
        mask.paste(tile,origin)
    sheet.save(out/c['color']);mask.save(out/c['emission'])
    print(c['color'],n,'silhouettes verified',round(target,2))
(out/'catalog.json').write_text(json.dumps(catalog))
torch=Image.new('RGBA',(400,26))
for j,v in enumerate((out/'3.raw').read_bytes()):
    f,i=divmod(j,520)
    h=v/255
    torch.putpixel((20*f+i%20,i//20),(255,byte(32+262*h),byte(162*h*h),byte(244*h**.68)))
torch.save(out/'brazier.png')
