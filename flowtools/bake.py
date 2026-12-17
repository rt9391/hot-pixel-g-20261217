from pathlib import Path
import moderngl as gl, numpy as np,sys,time
from PIL import Image
from scipy.ndimage import gaussian_filter
root=Path(__file__).parent
ctx=gl.create_standalone_context(require=430)
print(ctx.info['GL_RENDERER'],flush=True)
N=80
test='--sample' in sys.argv
orbit='--orbit' in sys.argv
code=(root/'flow.comp').read_text()
programs=[ctx.compute_shader(code.replace('#version 430','#version 430\n#define PASS '+str(i))) for i in range(8)]
def tex():
    a=ctx.texture3d((N,)*3,4,bytes(8*N**3),dtype='f2')
    a.repeat_x=a.repeat_y=a.repeat_z=False
    a.filter=(gl.LINEAR,gl.LINEAR)
    return a
noise=ctx.texture3d((64,)*3,3,np.random.default_rng(945).integers(0,256,(64,64,64,3),'u1').tobytes())
noise.filter=(gl.LINEAR,gl.LINEAR)
noise.use(3)
s=192
fbo=ctx.framebuffer([ctx.texture((s,s),4,dtype='f2') for _ in range(2)])
fbo.use()
vs='#version 430\nvoid main(){vec2 p=vec2((gl_VertexID<<1)&2,gl_VertexID&2);gl_Position=vec4(p*2.-1.,0,1);}'
march=ctx.program(vertex_shader=vs,fragment_shader=(root/'march.frag').read_text())
vao=ctx.vertex_array(march,[])
def run(i,dst,*src):
    for idx,a in enumerate(src):a.use(idx)
    dst.bind_to_image(0,read=False,write=True)
    programs[i].run(N//4,N//4,N//4)
    ctx.memory_barrier()
def render(lit,t,k):
    lit.use(0)
    march['kind'].value=k;march['t'].value=t;march['size'].value=s
    vao.render(vertices=3)
    rgb,diag=[np.frombuffer(fbo.read(components=4,attachment=j,dtype='f4'),np.float32).reshape(s,s,4)[::-1] for j in range(2)]
    assert np.isfinite(rgb).all()
    a=rgb[:,:,3:];light=rgb[:,:,:3]
    bright=np.maximum(light-.45,0)
    glow=.42*gaussian_filter(bright,(4,4,0))+.55*gaussian_filter(bright,(12,12,0))
    a=np.maximum(a,np.minimum(1.,glow.max(axis=2,keepdims=True)*2))
    image=(1.-np.exp(-1.14*(light+glow)/np.maximum(a,.001)))**.51
    # Fade the complete composite, including scattering outside the volume.
    y,x=np.mgrid[:s,:s]
    edge=np.clip((np.minimum.reduce([x,y,s-1-x,s-1-y])-5)/20,0,1)
    if k==4:
        radius=np.hypot((x-s*.5)/(s*.5),(y-s*.5)/(s*.5))
        a*=np.clip((.98-radius)/.27,0,1)[:,:,None]
    a*= (edge**2*(3-2*edge))[:,:,None]
    def tile(p):
        return Image.fromarray(np.uint8(np.clip(p,0,1)*255)).resize((128,128),Image.Resampling.LANCZOS)
    return tile(np.concatenate((image,a),axis=2)),tile(diag[:,:,[1,0,2,3]])
def bake(k,n):
    start=time.monotonic()
    a,pred,curl,force,div,pressure,tmp,scalar,lit=[tex() for _ in range(9)]
    programs[2]['kind'].value=k
    overlap=24
    atlas,diagnostics=[Image.new('RGBA',(128*13,128*(n//13))) for _ in range(2)]
    history=[]
    for f in range((-2 if k==4 else -72-overlap), (1 if test or orbit else n)):
        t=(max(f,0) if k==4 else f)*2*np.pi/n
        programs[2]['t'].value=t
        run(0,pred,a);run(1,curl,a);run(2,force,a,pred,curl);run(3,div,force)
        for _ in range(14):
            run(4,tmp,pressure,div);pressure,tmp=tmp,pressure
        run(5,a,force,pressure)
        if f<0:
            if f>=-overlap:history.append(a.read())
            continue
        weight=np.clip((f-n+overlap)/overlap,0,1)
        if k==4:weight=0.
        if k!=4 and f>=n-overlap:pred.write(history[f-n+overlap])
        programs[6]['blend'].value=weight**2*(3-2*weight)
        run(6,scalar,a,pred);run(7,lit,scalar)
        if orbit:
            for angle in range(78):
                march['orbit'].value=angle*2*np.pi/78
                tile,_=render(lit,0,k)
                atlas.paste(tile,(128*(angle%13),128*(angle//13)))
            atlas.crop((0,0,128*13,128*6)).save(root/f'orbit{k}.png',compress_level=2)
            break
        tile,diag=render(lit,t,k)
        origin=(128*(f%13),128*(f//13))
        atlas.paste(tile,origin);diagnostics.paste(diag,origin)
        if f%50==0:print(k,f,time.monotonic()-start,flush=True)
    if orbit:pass
    elif test:tile.save(root/f'probe{k}.png')
    else:
        atlas.save(root/f'fx{k}.png',compress_level=2)
        diagnostics.save(root/f'diag{k}.png',compress_level=2)
    for texture in (a,pred,curl,force,div,pressure,tmp,scalar,lit):texture.release()
for k,n in enumerate([78]*7):
    if len(sys.argv)==1 or str(k) in sys.argv or test or orbit:bake(k,n)
