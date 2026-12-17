from pathlib import Path
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
import json,time
root=Path(__file__).resolve().parent
out=root/'volume4'
b=root/'runtime/baked'
lib=json.loads((b/'library/catalog.json').read_text())
catalog=json.loads((b/'elemental/catalog.json').read_text())
paths={'frames':out/'Frames.png','old3':root/'volume3/3.png'}
data=[]
for i,name in enumerate(['紫色小火球','蛇怪紫火球','冰球','地面火盆']):
    paths['new'+str(i)]=out/f'{i}.png'
    paths['prev'+str(i)]=root/'volume3'/f'{i}.png'
    keys=[]
    if i!=3:
        key=list(catalog['clips'])[i]
        clip=lib['clips'][lib['resources'][key+'::SpriteFrames_llj6a']['default']]
        paths['old'+str(i)]=b/'library'/clip['pages'][0]
        keys=[idx[0] for idx in clip['indices']]
    data.append(dict(title=name,img='new'+str(i),old='old'+str(i),oldfps=[5,5,10,32][i],n=[156,156,78,192][i],fps=32 if i==3 else 30,keys=keys))
src=(root/'EffectLab.html').read_text(encoding='utf8')
html=src[:src.index('let t=0') if 'let t=0' in src else src.index('let flameTime=0')]
html=html.replace('__DATA__',json.dumps(data,ensure_ascii=False)).replace('FX 01','FX 04 · FLOW').replace('离线烘焙 · 特效对照','流体与晶体 · 特效对照').replace('火焰单层','第三版 · 3 秒').replace('场景示意','第四版 · 6 秒').replace('新烘焙','第四版').replace('贴图原尺寸','1× 对照').replace('5199','5199')
html=html[:html.index('<p>')]+"""<p>左侧默认播放第三版，可切换投射物原关键帧。右侧为第四版独立烘焙。两侧按相同画面尺度显示。光晕为网页模拟，默认关闭。<br>空格暂停，方向键逐帧。计时条跟随紫火球，火盆独立循环。</p></main>
"""+html[html.index('<script>'):]
html=html.replace('<nav>', '<nav><label><input type="checkbox" id="ref">左侧切换原投射物</label>')
html+="""
let t=0,last=0,running=true,torch=0;
function draw(){
 $('clock').textContent=t.toFixed(3)+' s / 5.200 s';$('time').value=Math.floor(t*1000);
 cards.forEach((d,i)=>{
 const c=d.canvas,w=c.clientWidth,h=c.clientHeight,r=devicePixelRatio||1,z=Math.min(+$('zoom').value,(w/2-16)/32,(h-6)/32);
 const fire=i===3,f=fire?Math.floor(torch*32+1e-6)%192:Math.floor(t*d.fps+1e-6)%d.n;
 const k=fire?Math.floor(torch*32+1e-6)%96:d.keys[Math.floor(f*26/d.n)];
 let key=[$("ref").checked,f,k,w,h,r,z,$('halo').checked].join();if(c.dataset.key===key)return;c.dataset.key=key;
 c.width=Math.round(w*r);c.height=Math.round(h*r);let g=c.getContext('2d');g.scale(r,r);g.imageSmoothingEnabled=false;
 g.fillStyle='#87839940';g.fillRect(w/2,16,1,h-32);
 d.out.textContent=String(f+1).padStart(3,'0')+' / '+d.n+'　'+(d.n/d.fps).toFixed(3)+' s';
 function paint(img,sx,sy,sw,sh,x,scale){
 const a=[pics[img],sx,sy,sw,sh,Math.round(x-sw*scale/2),Math.round(h/2-sh*scale/2),Math.round(sw*scale),Math.round(sh*scale)];
 if($('halo').checked){g.save();g.filter='blur('+Math.round(z*2*r)+'px)';g.globalCompositeOperation='lighter';g.drawImage(...a);g.restore()}g.drawImage(...a)}
 if(fire)paint('prev3',k%12*40,Math.floor(k/12)*52,40,52,w/4,z/2);
 else if(!$('ref').checked)paint('prev'+i,f%12*64,Math.floor(f/12)*64,64,64,w/4,z/2);
 else{if(i===2)g.globalCompositeOperation='lighter';paint(d.old,k%25*40+4,Math.floor(k/25)*40+4,32,32,w/4,z)}
 g.globalCompositeOperation='source-over';
 const sw=fire?40:64,sh=fire?52:64;
 paint(d.img,f%12*sw,Math.floor(f/12)*sh,sw,sh,w*.75,z/2);
 })}
function toggle(v){running=v;$('play').textContent=v?'暂停':'播放';last=0}
function advance(dir){toggle(false);torch=((Math.round(torch*32)+dir+192)%192)/32;t=((Math.round(t*30)+dir+156)%156)/30;draw()}
$('play').onclick=()=>toggle(!running);$('back').onclick=()=>advance(-1);$('next').onclick=()=>advance(1);
$('time').oninput=e=>{toggle(false);torch=t=+e.target.value/1000;draw()};
$('ref').onchange=()=>cards.slice(0,3).forEach((d,i)=>{d.canvas.parentElement.querySelector('small').textContent=$('ref').checked?'原关键帧 · '+d.oldfps+' FPS':'第三版 · 30 FPS'});
$('grid').onchange=e=>$('cards').classList.toggle('grid',e.target.checked);
onkeydown=e=>{if(['SELECT','INPUT'].includes(e.target.tagName))return;if([' ','ArrowLeft','ArrowRight'].includes(e.key)){e.preventDefault();if(e.key===' ')$('play').click();else advance(e.key==='ArrowLeft'?-1:1)}};
function loop(now){if(running&&last){let dt=(now-last)*.001*+$('speed').value;t=(t+dt)%5.2;torch=(torch+dt)%6;}last=now;draw();requestAnimationFrame(loop)}
Promise.all(data.flatMap((d,i)=>[d.img,d.old,"prev"+i]).map(async id=>{let im=pics[id]=new Image();im.src='/'+id+'.png';await im.decode()})).then(()=>requestAnimationFrame(loop)).catch(()=>{$('clock').textContent='图集加载失败，请刷新'});
</script></html>"""
assets={'/':('text/html; charset=utf-8',html.encode())}
for name,path in paths.items():assets['/'+name+'.png']=('image/png',path.read_bytes())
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
with ThreadingHTTPServer(('127.0.0.1',49361),Handler) as server:
    server.timeout=1
    end=time.monotonic()+6*3600
    while time.monotonic()<end: server.handle_request()
