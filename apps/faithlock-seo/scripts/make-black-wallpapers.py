"""Draws the black Bible verse wallpapers in public/wallpapers. Run from apps/faithlock-seo.
Verses: Berean Standard Bible (public domain)."""
import math, random
from PIL import Image, ImageDraw, ImageFont
W,H=1320,2868; S=4
INK=(232,232,232); GOLD=(214,178,112); DIM=(120,104,74); GREY=(120,120,120)
SER='/usr/share/fonts/X11/Type1/c0648bt_.pfb'; ITA='/usr/share/fonts/X11/Type1/c0649bt_.pfb'
SAN='/usr/share/fonts/opentype/inter/InterDisplay-Light.otf'
def f(p,s): return ImageFont.truetype(p,int(s*S))
def new():
    im=Image.new('RGB',(W*S,H*S),(0,0,0)); return im,ImageDraw.Draw(im)
def word_runs(w,size,path):
    if 'LORD' in w:
        a,b=w.split('LORD'); return [(a,size),('L',size),('ORD',size*.78),(b,size)]
    return [(w,size)]
def wlen(d,w,size,path): return sum(d.textlength(t,font=f(path,s)) for t,s in word_runs(w,size,path) if t)
def text(d,lines,cy,size,path=ITA,lead=1.36,fill=INK):
    """lines are broken by hand; cy is the vertical centre of the block."""
    lh=size*lead*S; y=cy*S-(len(lines)-1)*lh/2
    sp=d.textlength(' ',font=f(path,size))
    for ln in lines:
        ws=ln.split(' '); tot=sum(wlen(d,w,size,path) for w in ws)+sp*(len(ws)-1)
        assert tot<(W-180)*S,(ln,tot/S)
        x=(W*S-tot)/2
        for w in ws:
            for t,s in word_runs(w,size,path):
                if t: d.text((x,y),t,font=f(path,s),fill=fill,anchor='ls'); x+=d.textlength(t,font=f(path,s))
            x+=sp
        y+=lh
def track(d,s,cy,size,gap,fill=GOLD,path=SAN):
    ft=f(path,size); g=gap*S; tot=sum(d.textlength(c,font=ft)+g for c in s)-g; x=(W*S-tot)/2
    for c in s: d.text((x,cy*S),c,font=ft,fill=fill,anchor='ls'); x+=d.textlength(c,font=ft)+g
def ref(d,s,y): track(d,s.upper(),y,34,9)
def line(d,pts,w,fill): d.line([(x*S,y*S) for x,y in pts],fill=fill,width=max(1,int(w*S)),joint='curve')
def dot(d,x,y,r,fill): d.ellipse([(x-r)*S,(y-r)*S,(x+r)*S,(y+r)*S],fill=fill)
def fade(c,k): return tuple(int(v*k) for v in c)
C=W/2
def light():
    im,d=new(); cy=1190
    for i in range(72):
        a=i*math.pi/36; L=[250,120,175,120][i%4]; r0=46
        n=14
        for j in range(n):
            a0=r0+(L-0)*j/n; a1=r0+L*(j+1)/n
            line(d,[(C+math.cos(a)*a0,cy+math.sin(a)*a0),(C+math.cos(a)*a1,cy+math.sin(a)*a1)],2.6,fade(GOLD,(1-j/n)**1.2))
    dot(d,C,cy,17,(250,240,214))
    text(d,['The Light shines','in the darkness,','and the darkness has','not overcome it.'],1830,96); ref(d,'John 1:5',2190); return im
def flame():
    im,d=new(); cy=1290
    def drop(h,w,fill,yb):
        p=[]
        for k in range(121):
            t=k/120*2*math.pi; x=w*math.sin(t)*math.sin(t/2)**1.6; y=-h*(1+math.cos(t))/2
            p.append(((C+x)*S,(yb+y)*S))
        d.polygon(p,fill=fill)
    drop(300,98,GOLD,cy); drop(284,86,(0,0,0),cy-7); drop(150,46,(250,240,214),cy-16)
    line(d,[(C,cy-4),(C,cy+44)],5,INK)
    line(d,[(C-92,cy+46),(C+92,cy+46)],4,GOLD)
    line(d,[(C-92,cy+46),(C-92,cy+190)],4,GOLD); line(d,[(C+92,cy+46),(C+92,cy+190)],4,GOLD)
    line(d,[(C-170,cy+190),(C+170,cy+190)],4,GOLD)
    text(d,['my God lights up','my darkness.'],1830,112); ref(d,'Psalm 18:28',2090); return im
def path():
    im,d=new(); top,bot=1030,1480
    L=[];R=[]
    for k in range(200):
        t=k/199; y=top+(bot-top)*t; c=C+math.sin(t*6.4)*150*(t**.9); w=3+250*t**2.1
        L.append((c-w,y)); R.append((c+w,y))
    for P in (L,R):
        for k in range(199): line(d,P[k:k+2],3.2,fade(GOLD,.35+.65*min(1,k/120)))
    dot(d,C+math.sin(.5)*0,top-34,9,(250,240,214))
    for i in range(24):
        a=i*math.pi/12; line(d,[(C+math.cos(a)*22,top-34+math.sin(a)*22),(C+math.cos(a)*(44+14*(i%2)),top-34+math.sin(a)*(44+14*(i%2)))],2.4,GOLD)
    text(d,['Your word is a lamp','to my feet and a light','to my path.'],1830,98); ref(d,'Psalm 119:105',2130); return im
def valley():
    im,d=new(); base=1500
    def ridge(pts,fill,w):
        q=[(x*S,y*S) for x,y in pts]+[(W*S,base*S),(0,base*S)]
        d.polygon(q,fill=(0,0,0)); line(d,pts,w,fill)
    ridge([(0,1290),(150,1200),(260,1250),(430,1090),(560,1215),(660,1300),(770,1200),(900,1060),(1060,1210),(1160,1170),(1320,1280)],fade(INK,.38),2.6)
    ridge([(0,1370),(190,1265),(330,1330),(520,1410),(660,1455),(800,1400),(980,1290),(1120,1345),(1320,1240)],fade(INK,.62),3)
    line(d,[(0,1492),(230,1420),(430,1462),(620,1500)],3.4,INK); line(d,[(700,1500),(900,1450),(1090,1405),(1320,1478)],3.4,INK)
    dot(d,C,1010,30,GOLD)
    text(d,['I will fear no evil,','for You are with me'],1830,110); ref(d,'Psalm 23:4',2090); return im
def moon():
    im,d=new(); cy=1230; r=135
    dot(d,C,cy,r,(236,224,196)); dot(d,C+62,cy-34,r*.93,(0,0,0))
    rnd=random.Random(4)
    for x,y,k in [(300,1080,7),(1010,1060,8),(930,1330,5),(410,1380,5),(1110,1260,4),(230,1280,4),(820,1000,4),(520,1010,4)]:
        for dx,dy in ((1,0),(0,1)): line(d,[(x-dx*k*2.3,y-dy*k*2.3),(x+dx*k*2.3,y+dy*k*2.3)],2.2,GOLD)
        dot(d,x,y,k*.5,(250,240,214))
    text(d,['I will lie down and','sleep in peace, for You','alone, O LORD, make me','dwell in safety.'],1830,92); ref(d,'Psalm 4:8',2170); return im
def still():
    im,d=new(); cy=1290
    for i in range(7):
        rx=46+i*78; ry=rx*.26
        d.ellipse([(C-rx)*S,(cy-ry)*S,(C+rx)*S,(cy+ry)*S],outline=fade(INK,1-.13*i),width=int((3.4-.25*i)*S))
    dot(d,C,cy-170,9,GOLD); line(d,[(C,cy-148),(C,cy-26)],2.2,fade(GOLD,.55))
    text(d,['Be still and know','that I am God'],1830,118); ref(d,'Psalm 46:10',2090); return im
def sunrise():
    im,d=new(); hy=1400
    for i,r in enumerate((120,190,260,330,400)):
        d.arc([(C-r)*S,(hy-r)*S,(C+r)*S,(hy+r)*S],180,360,fill=fade(GOLD,1-.18*i),width=int((4-.4*i)*S))
    d.pieslice([(C-62)*S,(hy-62)*S,(C+62)*S,(hy+62)*S],180,360,fill=(250,240,214))
    line(d,[(130,hy),(W-130,hy)],3,INK)
    text(d,['though I sit in darkness,','the LORD will be my light.'],1830,92); ref(d,'Micah 7:8',2050); return im
def type_only():
    im,d=new()
    for t,sz,g,c,y in [('YOU ARE',104,16,INK,1320),('THE LIGHT',150,14,GOLD,1530),('OF THE',104,16,INK,1700),('WORLD.',150,14,INK,1910)]:
        track(d,t,y,sz,g,fill=c)
    ref(d,'Matthew 5:14',2160); return im
ALL={'john-1-5':light,'psalm-18-28':flame,'psalm-119-105':path,'psalm-23-4':valley,'psalm-4-8':moon,'psalm-46-10':still,'micah-7-8':sunrise,'matthew-5-14':type_only}
if __name__=='__main__':
    for n,fn in ALL.items():
        im=fn().resize((W,H),Image.LANCZOS)
        p=f'public/wallpapers/black-bible-verse-wallpaper-{n}.png'; im.save(p,optimize=True)
        im.resize((440,956),Image.LANCZOS).save(p.replace('.png','-preview.webp'),quality=86)
