from PIL import Image,ImageDraw,ImageFont
from pathlib import Path
import os
root=Path(__file__).resolve().parent
os.chdir(root)
p=Path(os.environ['TEMP'])/'codex-hot-global-light/fire-review/hot_pixel_flow_b'
a=Image.new('RGB',(900,437),'#141417')
d=ImageDraw.Draw(a)
def title(x,y,s,size=17):
 d.text((x,y),s,font=ImageFont.truetype('C:/Windows/Fonts/msyh.ttc',size),fill='#f6dbaf')
title(20,12,'洞穴离屏测试    左侧为普通龙息，右侧为持续喷流，下方为喷火者弹体')
a.paste(Image.open(p/'field.png').crop((408,347,930,593)).resize((783,345)),(18,54))
for i,kind in enumerate(['native-material','mod']):
 title(814,47+174*i,['原材质','体积火'][i],15)
 a.paste(Image.open(p/('burn-'+kind+'.png')).resize((79,119)),(812,78+174*i))
title(18,404,'右侧两张为同一只骷髅，冻结粒子后切换材质，保留场景光照。',15)
a.save('Review.png')
src=Path('../runtime')
pages=[Image.open(src/f'pixel_assets/firewall-{i}.png') for i in [0,2]]
bolt=Image.open(src/'baked/library/67b5d481bdfa7ce853df-0.png')
jet,burn=[Image.open(f'fx{i}.png') for i in [1,2]]
frames=[]
a=Image.new('RGB',(900,306),'#100e11')
d=ImageDraw.Draw(a)
for x,s in [(26,'普通龙息'),(198,'喷流粒子'),(445,'喷火者 · 向右'),(707,'附着燃烧粒子')]:title(x,12,s)
title(26,273,'烘焙帧慢放，便于检查轮廓。游戏内尺寸、速度和粒子叠加见上图及实际游戏。',15)
for i in range(156):
 f=a.copy()
 def put(im,x,y,w,h):
  im=im.resize((w,h),Image.Resampling.LANCZOS)
  f.paste(im,(x,y),im)
 j=i%52//2;x=j%13*144;y=j//13*400
 put(pages[i%2].crop((x,y,x+144,y+400)),(28),46,90,216)
 x=i%13*128;y=i%78//13*128
 for b,left in [(jet,141),(burn,665)]:put(b.crop((x,y,x+128,y+128)),left,47,211,211)
 j=i%78;x=j%15*136+4;y=j//15*136+4
 if j<=60:
  b=bolt.crop((x,y,x+128,y+128));b.putalpha(b.getchannel('R').point(lambda v:min(255,v*6)))
  put(b,392,5,272,264)
 frames.append(f)
frames[26].save('Sheet.png')
frames[0].save('Flow.webp',save_all=True,append_images=frames[1:],duration=50,loop=0,quality=88,method=2)
