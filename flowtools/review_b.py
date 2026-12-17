from pathlib import Path
from PIL import Image,ImageDraw,ImageFont
import os,json
os.chdir(Path(__file__).resolve().parent)
p=Path(os.environ['TEMP'])/'codex-hot-global-light/fire-review/hot_pixel_flow_b'
font=ImageFont.truetype('C:/Windows/Fonts/msyh.ttc',17)
a=Image.new('RGB',(900,385),'#151414')
d=ImageDraw.Draw(a)
d.text((16,12),'游戏内离屏测试    普通地火 · 紫色地火 · 火盆 · 爆炸 · 火柱',font=font,fill='#fcdea3')
d.text((747,12),'柱上火把',font=font,fill='#fcdea3')
a.paste(Image.open(p/'second.png').crop((255,274,945,605)),(14,42))
a.paste(Image.open(p/'torch.png').crop((512,308,684,639)),(714,42))
a.save('Second.png')
lib=Path('../runtime/baked/library')
j=json.load(open(lib/'catalog.json'))
layers=[]
for key in ['7127b117e6fa9bdd2fde','3f99a3f445d39f9a6ead','1de56b3c21b7866dc71d','f9e42057218b75ec2414']:
 c=j['clips'][key];layers.append((c,Image.open(lib/c['pages'][0])))
frames=[]
a=Image.new('RGB',(900,300),'#161315')
d=ImageDraw.Draw(a)
for i,t in enumerate(['地火','紫色地火','爆炸与余烟','火柱','火把']):
 d.text((i*180+32,14),t,font=font,fill='#ffdda9')
torch=Image.open('../runtime/flow/torch.png')
for tick in range(92):
 f=a.copy()
 for i,(c,b) in enumerate(layers):
  n=c['capacity'];idx=tick%n if i<2 else tick
  if idx>=n:continue
  w,h=[2*x for x in c['size']];x=idx%c['columns']*(w+8)+4;y=idx//c['columns']*(h+8)+4
  v=b.crop((x,y,x+w,y+h));v.thumbnail((178,228))
  f.paste(v,(i*180+90-v.width//2,265-v.height),v)
 j=round(tick*78/92)%78;x=j%13*128;y=j//13*128
 v=torch.crop((x,y,x+128,y+128)).resize((150,210))
 f.paste(v,(735,56),v)
 frames.append(f)
frames[20].save('NewFrame.png')
frames[0].save('New.webp',save_all=True,append_images=frames[1:],duration=43,loop=0,quality=90,method=1)
