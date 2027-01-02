# Redraws the drawn effects of the reference as flat shapes: every tone of every colour family becomes an outline with its own colour.
# python3 roto.py <folder of pictures>      -> coeur.bin (heart), feu.bin (fire), souffle.bin (white blast) and souffle.webp (light of the blast: white, gold, red, one small picture per picture)
# file: u16 first picture, u16 count; per picture: u16 shapes; per shape: 3 bytes of colour, u8 outlines; per outline: u16 points, first point i16 x2 (thirds of px, picture 720 wide), then i8 steps (-128: the next two are i16 places)
import sys,json,struct,gzip,numpy as np,cv2; from multiprocessing import Pool; from pathlib import Path
SRC=Path(sys.argv[1]); HERE=Path(__file__).parent; Z=3
SETS=dict(coeur=(184,353),feu=(427,456),souffle=(619,770)); MAP=(619,800)
k=lambda r:cv2.getStructuringElement(cv2.MORPH_ELLIPSE,(2*r+1,)*2)
UI=np.zeros((359,720),np.uint8)
for x0,y0,x1,y1 in ((0,0,118,35),(3,130,24,160),(186,316,274,359),(458,316,534,359)): UI[y0:y1,x0:x1]=1
def clean(a,turn=True):
    """the game's own bars: the top one is filled by turning the picture about the rings' centre, the small ones by spreading, the bottom one is pulled out of the picture"""
    a=a.copy(); m=cv2.medianBlur(a,17); m[m.max(2)<70]=0; a[:22,140:262]=m[:22,140:262]; a[:22,456:600]=m[:22,456:600]   # the thin letters
    a=cv2.inpaint(a,UI,4,cv2.INPAINT_TELEA); H=359   # the small ones first: the turned piece takes from around them
    if turn:
        cx,cy=390.,322.; yy,xx=np.mgrid[0:29,262:466].astype(np.float32); dx,dy=xx-cx,cy-yy; th=np.arctan2(dx,dy); r=np.hypot(dx,dy); el,er=np.arctan2(262-cx,cy-yy),np.arctan2(466-cx,cy-yy)
        get=lambda t:cv2.remap(a,(cx+r*np.sin(t)).astype(np.float32),(cy-r*np.cos(t)).astype(np.float32),cv2.INTER_LINEAR,borderMode=cv2.BORDER_REPLICATE).astype(np.float32)
        w=np.clip((xx-364)/16*.5+.5,0,1)[...,None]; a[0:29,262:466]=(get(2*el-th)*(1-w)+get(2*er-th)*w).astype(np.uint8)
    else: a[0:29,262:466]=a[29:58,262:466][::-1]
    y=np.arange(H,dtype=np.float32); s=np.where(y<200,y,200+(y-200)*(342.-200)/(H-1-200)); mx,my=np.meshgrid(np.arange(720,dtype=np.float32),s.astype(np.float32)); return cv2.remap(a,mx,my,cv2.INTER_LINEAR)
def read(n): return cv2.resize(cv2.imread(str(SRC/f'all_{n:04d}.jpg')),(720,359),interpolation=cv2.INTER_AREA)
def shapes(f,T,cls,LV,small,eps):
    """nested outlines of T >= level, split by family; colour = mean of what is between this level and the next"""
    out=[]
    for i,L in enumerate(LV):
        for c in np.unique(cls[cls>=0]):
            M=((T>=L)&(cls==c)).astype(np.uint8)
            if not M.any(): continue
            M=cv2.morphologyEx(M,cv2.MORPH_OPEN,k(1)); cs,h=cv2.findContours(M,cv2.RETR_CCOMP,cv2.CHAIN_APPROX_NONE)
            if h is None: continue
            h=h[0]; band=(M>0)&(T<(LV[i+1] if i+1<len(LV) else 999))
            for j,q in enumerate(cs):
                if h[j][3]>=0 or cv2.contourArea(q)<small[min(i,len(small)-1)]*Z*Z: continue
                x,y,w,hh=cv2.boundingRect(q); t=np.zeros((hh,w),np.uint8); cv2.drawContours(t,[q-np.array([[x,y]])],-1,1,-1); t=(t>0)&band[y:y+hh,x:x+w]; t=t if t.sum()>9 else (M[y:y+hh,x:x+w]>0); col=f[y:y+hh,x:x+w][t].mean(0); P=[q]; o=h[j][2]
                while o>=0:
                    if cv2.contourArea(cs[o])>8*Z*Z: P.append(cs[o])
                    o=h[o][0]
                out.append((col.clip(0,255).astype(int).tolist(),[cv2.approxPolyDP(p,eps if len(p)>60 else eps*.7,True)[:,0] for p in P]))
    return out
def up(a,s=1.3): a=cv2.resize(a,None,fx=Z,fy=Z,interpolation=cv2.INTER_CUBIC); return cv2.GaussianBlur(a,(0,0),s).astype(np.float32)[...,::-1]
def family(s): r,g,b=s[...,0],s[...,1],s[...,2]; m=s.max(2)+1; return np.where(b>r+14,3,np.where((r-g)/m>.52,1,np.where((g-b)/m>.085,0,2)))   # 0 gold, 1 red, 2 white and violet, 3 blue
def one(a):
    kind,n=a
    if kind=='coeur':
        f=up(cv2.bilateralFilter(clean(read(n)),5,22,2)); return n,shapes(f,f.max(2),family(cv2.GaussianBlur(f,(0,0),2.4)),[20,36,58,84,112,145,180,214,240],[16,12,8,6],1.4)
    a=cv2.bilateralFilter(clean(read(n),False),5,20,2); f=up(a); R,G,B=f[...,0],f[...,1],f[...,2]
    if kind=='feu':
        ok=((R-B>70)&(R>175)&(G-B>8))|((R-G>95)&(R-B>95)&(R>150)); ok&=cv2.GaussianBlur(ok.astype(np.float32),(0,0),3)>.3; cls=np.where(ok,0,-1); return n,shapes(f,.45*R+.55*G+40,cls,[0,130,165,200,232,255],[5,4],1.1)
    mn=f.min(2); D=255-mn; red=((R-G>100)&(R-B>88)&(R>120)); cream=(R-B>78)&(G-B>46)&(R>170)&(R-G<80); med=657<=n<=691 or n<632
    dk=(f.max(2)<92)&(cv2.boxFilter((mn>150).astype(np.float32)+red,-1,(31*Z,31*Z))>.34); dk=cv2.morphologyEx(dk.astype(np.uint8),cv2.MORPH_OPEN,k(1))>0; green=G>np.maximum(R,B)+18; ok=(red|cream|dk)&~green; ok[:29*Z,:112*Z]=False; ok[:18*Z,140*Z:600*Z]&=red[:18*Z,140*Z:600*Z]; ok[354*Z:]=False
    if not med: ok[int(326*Z):]&=red[int(326*Z):]
    cls=np.where(ok,np.where(red,1,np.where(dk,2,0)),-1); near=cv2.dilate((cls==1).astype(np.uint8),k(3))>0; cls=np.where((cls==2)&near,1,cls)
    return n,shapes(f,D,cls,[0,45,90,140,185,218,240],[14,8,5],1.2)
def air(n):
    """light of the blast, 240x120, three soft layers: how white the air is, how gold that white is, how red. the man and the black stars are left out"""
    a=clean(read(n),False).astype(np.float32)[...,::-1]; a[:33,:118]=a[33:66,:118][::-1]; R,G,B=a[...,0],a[...,1],a[...,2]; mn=a.min(2); red=((R-G>50)&(R-B>40)); med=657<=n<=691; bad=red|(G>np.maximum(R,B)+(14 if med else 22))|((a.max(2)<90)&(cv2.boxFilter(mn,-1,(41,41))>110))
    if med: bad|=(mn<196)&(np.abs(np.arange(720)[None,:]-400)<330)&(np.arange(359)[:,None]>70)
    bad=cv2.dilate(bad.astype(np.uint8),k(2))>0; w=mn*0; t=mn*0+1e-4
    for s in (1.6,5.,16.): v=(~bad).astype(np.float32); q=cv2.GaussianBlur(v,(0,0),s); m=(t<.35).astype(np.float32); w=np.where(t<.35,cv2.GaussianBlur(mn*v,(0,0),s)/(q+1e-3),w); t=np.where(t<.35,q,t)
    hot=cv2.GaussianBlur((mn>185).astype(np.float32),(0,0),2); gold=np.clip(R-B-3,0,60)*4.4*hot*(R-G<70)*(G-B>2); rd=np.clip((R-np.maximum(G,B))*1.35,0,255)*np.clip((R-120)/60,0,1); rd*=(R-G>(95 if med else 40))&(G<R*.8); rd[:20,140:600]*=.3
    o=[w,cv2.GaussianBlur(gold.astype(np.float32),(0,0),1.2),rd]; return np.vstack([cv2.resize(cv2.GaussianBlur(v.astype(np.float32),(0,0),1.),(240,120),interpolation=cv2.INTER_AREA) for v in o]).clip(0,255).astype(np.uint8)
def write(D,path):
    o=bytearray(struct.pack('<HH',min(D),len(D)))
    for n in sorted(D):
        o+=struct.pack('<H',len(D[n]))
        for c,P in D[n]:
            P=P[:255]; o+=bytes(c)+bytes([len(P)])
            for p in P:
                o+=struct.pack('<Hhh',len(p),*p[0]); d=np.diff(p,axis=0)
                if len(d) and abs(d).max()<128: o+=d.astype(np.int8).tobytes()
                else:
                    for v,e in zip(p[1:],d): o+=struct.pack('<bb',*e) if abs(e).max()<128 else struct.pack('<bhh',-128,*v)
    path.write_bytes(gzip.compress(bytes(o),9)); print(path.name,len(D),'pictures',path.stat().st_size//1024,'KB',sum(len(v) for v in D.values())//len(D),'shapes each')
def draw(S,bg=(0,0,0),w=1280):
    import skia; s=skia.Surface(w,round(w*359/720)); c=s.getCanvas(); c.clear(skia.Color(*bg)); q=w/720/Z; c.scale(q,q)
    for col,P in S:
        h=skia.Path(); h.setFillType(skia.PathFillType.kEvenOdd)
        for p in P: h.addPoly([skia.Point(float(x),float(y)) for x,y in p],True)
        C=skia.Color(*col); c.drawPath(h,skia.Paint(Color=C,AntiAlias=True)); c.drawPath(h,skia.Paint(Color=C,AntiAlias=True,Style=skia.Paint.kStroke_Style,StrokeWidth=1.2))
    return s.toarray()[...,:3]
if __name__=='__main__':
    cv2.setNumThreads(1)
    with Pool(4) as p:
        only=sys.argv[2] if len(sys.argv)==3 else ''   # third word: redo that file alone
        if len(sys.argv)>3:
            T=[(s,int(v)) for s,v in (x.split(':') for x in sys.argv[3].split(','))]; R=p.map(one,T); C=[np.vstack([cv2.resize(read(n),(800,399)),cv2.resize(draw(S,(0,0,0) if t[0]=='coeur' else (150,150,160)),(800,399),interpolation=cv2.INTER_AREA)]) for t,(n,S) in zip(T,R)]; cv2.imwrite(sys.argv[2],np.vstack([np.hstack(C[i:i+3]) for i in range(0,len(C),3)])); sys.exit()
        for s,(a,b) in SETS.items():
            if only and s!=only: continue
            L=[n for n in range(a,b+1) if not (s=='souffle' and 632<=n<=640)]; D=dict(p.imap_unordered(one,[(s,n) for n in L],3)); D.update({n:[] for n in range(a,b+1) if n not in D}); write(D,HERE/(s+'.bin'))
        if only and only!='lumiere': sys.exit()
        M=p.map(air,range(MAP[0],MAP[1]+1)); w=14; rows=-(-len(M)//w); I=np.zeros((rows*360,w*240),np.uint8)   # each small picture: the three layers one under the other
        for i,m in enumerate(M): I[i//w*360:i//w*360+360,i%w*240:i%w*240+240]=m
        cv2.imwrite(str(HERE/'souffle.webp'),I,[cv2.IMWRITE_WEBP_QUALITY,88]); print('souffle.webp',(HERE/'souffle.webp').stat().st_size//1024,'KB')
