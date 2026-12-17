from pathlib import Path
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
from PIL import Image,ImageDraw,ImageFont
import json, time, tempfile, os
root=Path(__file__).resolve().parent
b=root/'runtime/baked'
a=root/'march'
lib=json.loads((b/'library/catalog.json').read_text())
new=json.loads((a/'catalog.json').read_text())
folder=Path(tempfile.gettempdir())/'codex-hot-global-light/fire-review'
paths={'base':folder/'hot_pixel_floor_gi/brazier-0.png','brazier':a/'brazier.png'}
data=[]
for i,(key,v) in enumerate(new['clips'].items()):
    old=lib['clips'][lib['resources'][key+'::SpriteFrames_llj6a']['default']]
    name=v['color'].split('-')[0]
    paths[name]=a/v['color']
    paths['old'+str(i)]=b/'library'/old['pages'][0]
    data.append(dict(title=['紫色小火球','蛇怪紫火球','冰球'][i],img=name,old='old'+str(i),keys=[r[0] for r in old['indices']],oldfps=[5,5,10][i],fps=30,n=v['frames']))
data.append(dict(title='地面火盆',img='brazier',fps=32,n=20))
img=Image.new('RGB',(1080,676),'#101115')
draw=ImageDraw.Draw(img)
def label(x,y,s,n,c='#faf2eb'):
    draw.text((x,y),s,font=ImageFont.truetype('C:/Windows/Fonts/msyh.ttc',n),fill=c)
label(34,20,'苦痛殿堂   /   新特效帧序列',28)
label(715,32,'从左到右，每隔 3 帧取样一次',18,'#efbc81')
for i,d in enumerate(data):
    src=Image.open(paths[d['img']]).convert('RGBA')
    y=84+i*144
    draw.rounded_rectangle((26,y,1054,y+132),9,fill='#1c1c24')
    label(46,y+33,d['title'],22)
    label(46,y+73,str(d['fps'])+' FPS · '+str(d['n'])+' 帧',15,'#efbc81')
    for j in range(7):
        k=j*3
        x0,y0,w,h=(20*k,0,20,26) if i==3 else (k%13*40+4,k//13*40+4,32,32)
        tile=src.crop((x0,y0,x0+w,y0+h)).resize((w*3,h*3),Image.Resampling.NEAREST)
        x=245+j*124
        at=(x-tile.width//2,y+56-tile.height//2)
        if i==2:
            from PIL import ImageChops
            img.paste(ImageChops.add(tile.convert("RGB"),Image.new("RGB",tile.size,"#1c1c24")),at)
        else:
            img.paste(tile,at,tile)
        label(x-10,y+105,str(k+1).zfill(2),13,'#a19eab')
paths['frames']=a/'MarchFrames.png'
img.save(paths['frames'])
html=(root/'EffectLab.html').read_text(encoding='utf8').replace('__DATA__',json.dumps(data,ensure_ascii=False))
html=html.replace('FX 01','FX 02 · RAYMARCH').replace('新烘焙','体积烘焙')
html=html.replace('let k=d.keys',"""if(i===2)g.globalCompositeOperation='lighter';let k=d.keys""")
html=html.replace('<label><input type="checkbox" id="halo">','<label><input type="checkbox" id="blink">右侧切回原帧</label><label><input type="checkbox" id="halo">')
html=html.replace("key=[f,w", "key=[$('blink').checked,f,w").replace("paint(d.img,f%13","if($('blink').checked)paint(d.old,k%25*40+4,Math.floor(k/25)*40+4,32,32,w*.75,h/2,z,true);else paint(d.img,f%13")
html=html.replace("网页不运行游戏 GI","冰球按加法混合预览。网页不运行游戏 GI")
assets={'/':('text/html; charset=utf-8',html.encode())}
for name,path in paths.items():
    assets['/'+name+'.png']=('image/png',path.read_bytes())
class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path not in assets:
            self.send_error(404)
            return
        mime,body=assets[self.path]
        self.send_response(200)
        self.send_header('Content-Type',mime)
        self.send_header('Content-Length',str(len(body)))
        self.send_header('Cache-Control','no-store')
        self.end_headers()
        self.wfile.write(body)
    def log_message(self,*args):pass
with ThreadingHTTPServer(('127.0.0.1',49338),Handler) as server:
    server.timeout=1
    end=time.monotonic()+6*3600
    while time.monotonic()<end: server.handle_request()
