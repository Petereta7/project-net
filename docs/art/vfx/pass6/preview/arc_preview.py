import numpy as np, math
from PIL import Image
tex=np.asarray(Image.open('receive_stroke_net_strip.png')).astype(float)/255  # 256x1024x4
H,W=tex.shape[:2]
def sample(u,v):
    x=np.clip((u*(W-1)).astype(int),0,W-1); y=np.clip((v*(H-1)).astype(int),0,H-1)
    return tex[y,x]
S=360; bg=np.array([0.80,0.72,0.58])  # court wood
tint=np.array([1.0,0.60,0.24])
yy,xx=np.mgrid[0:S,0:S]; cx=cy=S/2
arcs=[dict(r=70,w=34,span=150,spd=1.0,ph=0),dict(r=105,w=40,span=170,spd=0.75,ph=120),dict(r=135,w=30,span=130,spd=0.55,ph=235)]
frames=[]
N=20
for f in range(N):
    t=f/(N-1)  # life 0..1 over ~0.33 s
    img=np.ones((S,S,3))*bg
    for a in arcs:
        dx=xx-cx; dy=(yy-cy)*1.6  # tilt: ellipse (seen at an angle)
        rr=np.hypot(dx,dy); th=np.degrees(np.arctan2(dy,dx))
        head=a['ph']+a['spd']*300*t      # head angle moves (swirl)
        d=(head-th)%360                  # degrees behind the head
        u=1-d/a['span']                  # head at u=1
        grow=min(1,t/0.25)
        rad=a['r']*(0.75+0.25*grow)
        v=(rr-rad)/a['w']+0.5
        erode=max(0,(t-0.55)/0.45)       # erode head->tail at the end: drop u > 1-erode
        m=(u>=0)&(u<=1)&(v>=0)&(v<=1)&(u<=1-erode*1.0+1e-9)
        s=sample(np.where(m,u,0),np.where(m,v,0))
        al=s[...,3]*m*(1 if t<0.85 else (1-t)/0.15)
        col=s[...,:3]*tint
        img=img*(1-al[...,None])+col*al[...,None]
    frames.append(Image.fromarray((np.clip(img,0,1)*255).astype(np.uint8)))
frames[0].save('receive_stroke_arc_preview.gif',save_all=True,append_images=frames[1:],duration=50,loop=0)
w=Image.new('RGB',(S*5,S)); 
for i,k in enumerate([2,6,10,14,18]): w.paste(frames[k],(i*S,0))
w.save('receive_stroke_arc_strip.png')
