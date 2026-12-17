from pathlib import Path
p=Path('ServeVolume.py')
s=p.read_text(encoding='utf8').replace("out=root/'volume3'","out=root/'volume4'").replace("root/'march/brazier.png'","root/'volume3/3.png'").replace('49349','49361')
s=s.replace('    keys=[]',"""    paths['prev'+str(i)]=root/'volume3'/f'{i}.png'
    keys=[]""").replace("156,78,96","156,78,192").replace('FX 03 · VOLUME','FX 04 · FLOW').replace('独立体积渲染 · 特效对照','流体与晶体 · 特效对照').replace('上版 · 0.625 秒','第三版 · 3 秒').replace('新版 · 3 秒','第四版 · 6 秒').replace('独立渲染','第四版').replace("旧关键帧 · '+d.oldfps","第三版 · '+d.fps")
s=s.replace('左侧为投射物旧关键帧或上一版火焰，右侧只播放新图集。','左侧默认播放第三版，可切换投射物原关键帧。右侧为第四版独立烘焙。')
s=s.replace("html+=\"\"\"", """html=html.replace('<nav>', '<nav><label><input type="checkbox" id="ref">左侧切换原投射物</label>')
html+=\"\"\"""")
s=s.replace('1e-6)%96','1e-6)%192').replace('1e-6)%20','1e-6)%96').replace('key=[f,k','key=[$("ref").checked,f,k').replace('dir+480)%480','dir+192)%192').replace('(torch+dt)%15','(torch+dt)%6')
s=s.replace('if(fire)paint(d.old,20*k,0,20,26,w/4,z);',"""if(fire)paint('prev3',k%12*40,Math.floor(k/12)*52,40,52,w/4,z/2);
 else if(!$('ref').checked)paint('prev'+i,f%12*64,Math.floor(f/12)*64,64,64,w/4,z/2);""")
s=s.replace("$('grid').onchange", """$('ref').onchange=()=>cards.slice(0,3).forEach((d,i)=>{d.canvas.parentElement.querySelector('small').textContent=$('ref').checked?'原关键帧 · '+d.oldfps+' FPS':'第三版 · 30 FPS'});
$('grid').onchange""").replace('data.flatMap(d=>[d.img,d.old])','data.flatMap((d,i)=>[d.img,d.old,"prev"+i])')
Path('Serve4.py').write_text(s,encoding='utf8')
