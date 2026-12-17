from PIL import Image,ImageDraw,ImageFont,ImageChops,ImageStat
from pathlib import Path
from statistics import mean
out=Path('volume3')
sheet=Image.new('RGB',(1140,750),'#101219')
draw=ImageDraw.Draw(sheet)
def label(x,y,s,n,col='#eee8dc'):
    draw.text((x,y),s,font=ImageFont.truetype('C:/Windows/Fonts/msyh.ttc',n),fill=col)
label(30,20,'苦痛殿堂   /   独立体积渲染',28)
label(790,31,'每行展示一个循环的六个时刻',18,'#eac38b')
def diff(frames):
    vs=[]
    for im in frames:
        v=Image.new('RGB',im.size);v.paste(im,(0,0),im);vs.append(v)
    changes=[sum(ImageStat.Stat(ImageChops.difference(vs[i-1],v)).sum)/sum(ImageStat.Stat(v).sum) for i,v in enumerate(vs)]
    return [round(z,4) for z in (mean(changes),changes[0],max(changes))]
for i,n in enumerate([156,156,78,96]):
    w,h=(64,64) if i<3 else (40,52)
    frames=[]
    raw=(out/f'{i}.raw').read_bytes()
    atlas=Image.new('RGBA',(w*12,h*((n+11)//12)))
    y=80+i*166
    draw.rounded_rectangle((24,y,1116,y+155),10,fill='#191c25')
    label(42,y+45,['紫色小火球','蛇怪紫火球','冰球','地面火盆'][i],21)
    label(42,y+84,str(n)+' 帧  /  '+str(32 if i==3 else 30)+' FPS',15,'#eac38b')
    for j in range(n):
        im=Image.frombytes('RGBA',(w,h),raw[4*w*h*j:4*w*h*(j+1)])
        frames.append(im)
        atlas.paste(im,(j%12*w,j//12*h))
        if j%(n//6)==0:
            tile=im.resize((w*2,h*2),Image.Resampling.NEAREST)
            x=264+148*(j//(n//6))
            sheet.paste(tile,(x-w,y+75-h),tile)
    atlas.save(out/f'{i}.png')
    print(i,diff(frames),round(mean(f.getchannel('A').point(lambda p:255 if p>=128 else 0).getbbox()[2]-f.getchannel('A').point(lambda p:255 if p>=128 else 0).getbbox()[0] for f in frames),1))
sheet.save(out/'Frames.png')
old=Image.open('march/brazier.png')
print('old flame',diff([old.crop((j*20,0,j*20+20,26)) for j in range(20)]))
print('new flame same size',diff([im.resize((20,26),Image.Resampling.BOX) for im in frames]))
