import re,os
from PIL import Image
R="/home/user/Documents/Games/OpenStarbound-Re/OpenStarbound-re/assets/re"
frames=[];cur=None
for line in open("frames.txt"):
    p=line.split()
    if p[0]=="FRAME": cur=[p[1],[]]; frames.append(cur)
    else: cur[1].append(p)
S=4; W,H=64*S,34*S   # supersample: 1 world px = S canvas px
sheet=Image.new("RGBA",(W*3,H*3),(0,0,0,255))
for i,(label,ds) in enumerate(frames):
    im=Image.new("RGBA",(W,H),(86,120,84,255))
    for y in range(H//2,H):
        for x in range(W): im.putpixel((x,y),(96,74,54,255))
    def tx(x,y): return (W/2+x*8*S, H*0.02+(-2.9-y)*8*S)
    for d in ds:
        if d[0]=="I":
            path=d[1]; alpha=1.0; tint=(255,255,255)
            base,*dirs=path.split("?")
            for dd in dirs:
                m=re.match(r"multiply=([0-9a-f]{8})",dd)
                if m:
                    v=m.group(1); tint=tuple(tint[k]*int(v[2*k:2*k+2],16)//255 for k in range(3)); alpha*=int(v[6:8],16)/255
            src=Image.open(R+base).convert("RGBA")
            sc=float(d[4])
            src=src.resize((max(1,round(src.size[0]*S*sc)),max(1,round(src.size[1]*S*sc))),Image.NEAREST)
            px=src.load()
            for yy in range(src.size[1]):
                for xx in range(src.size[0]):
                    r,g,b,a=px[xx,yy]; px[xx,yy]=(r*tint[0]//255,g*tint[1]//255,b*tint[2]//255,int(a*alpha))
            cx,cy=tx(float(d[2]),float(d[3]))
            im.alpha_composite(src,(round(cx-src.size[0]/2),round(cy-src.size[1]/2)))
        else:
            x0,y0=tx(float(d[1]),float(d[4])); x1,y1=tx(float(d[3]),float(d[2]))
            if x1>x0 and y1>y0:
                ov=Image.new("RGBA",(max(1,round(x1-x0)),max(1,round(y1-y0))),tuple(int(v) for v in d[5:9]))
                im.alpha_composite(ov,(round(x0),round(y0)))
    sheet.paste(im,((i%3)*W,(i//3)*H))
sheet.save("hud_states.png")
print([f[0] for f in frames])
