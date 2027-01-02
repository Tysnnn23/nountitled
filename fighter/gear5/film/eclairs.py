# Reads the lightning on the reference pictures and keeps its outlines: film/eclairs.json   {picture: [[kind, x,y,x,y...], ...]}   kind 0 yellow, 1 red, 2 dark bolt, 3 the same half transparent; places in tenths of px of a 720x359 picture
# python3 eclairs.py <folder of pictures all_0001.jpg ...>
import sys,json,numpy as np,cv2; from multiprocessing import Pool; from pathlib import Path
SRC=Path(sys.argv[1]); HERE=Path(__file__).parent; Z=3
RANGES=[(355,427),(446,447),(468,620),(771,956)]
UI=[(0,0,720,26),(205,336,522,359),(0,0,105,26),(140,0,570,30)]
def outlines(m,least,eps=1.3):
    cs,_=cv2.findContours(m,cv2.RETR_EXTERNAL,cv2.CHAIN_APPROX_NONE); out=[]
    for c in cs:
        if cv2.contourArea(c)<least*Z*Z: continue
        c=cv2.approxPolyDP(c,eps,True)[:,0]; out.append(np.round(c*10/Z).astype(int).ravel().tolist())
    return out
def one(n):
    a=cv2.imread(str(SRC/f'all_{n:04d}.jpg')); a=cv2.resize(a,(720,359),interpolation=cv2.INTER_AREA); a=cv2.resize(a,None,fx=Z,fy=Z,interpolation=cv2.INTER_CUBIC); a=cv2.GaussianBlur(a,(0,0),1.5); f=a.astype(np.float32)[...,::-1]; R,G,B=f[...,0],f[...,1],f[...,2]; mx,mn=f.max(2),f.min(2)
    k=lambda r:cv2.getStructuringElement(cv2.MORPH_ELLIPSE,(2*r+1,)*2); w=642<=n<=771; u=np.uint8
    ui=np.ones(R.shape,u)
    for x0,y0,x1,y1 in UI: ui[y0*Z:y1*Z,x0*Z:x1*Z]=0
    if w: yel=(R-B>70)&(G-B>35)&(R>150)&(R-G<120); red=(R-G>115)&(R-B>95)&(R>140)
    else:
        yel=(G-B>12)&(R-B>34)&(R>128)&(R-G<118)&(R>G-6); red=((R-G>62)&(R-B>44)&(R>206))|((R-G>112)&(R-B>96)&(R>138))   # the scenery is blue and violet: anything this warm is an effect
    if not w: yel|=(R>200)&(R-B>15)&(G-B>-6)&(R-G<70); red|=(R>212)&(R-G>58)&(R-B>26)   # the same light over the bright sky
    yel,red=[cv2.morphologyEx(m.astype(u)*ui,cv2.MORPH_OPEN,k(1)) for m in (yel,red)]; both=yel|red
    # the bolt is a dark thorny line between two bright edges: what the edges enclose and is clearly darker than they are
    far=n>=771 or 399<=n<=427; Lu=.5*R+.4*G+.1*B; r=4 if far else 10; b8=both.astype(np.float32); q=cv2.resize(Lu*b8,None,fx=1/Z,fy=1/Z,interpolation=cv2.INTER_AREA); peak=cv2.resize(cv2.GaussianBlur(cv2.dilate(q,k(r)),(0,0),2),(R.shape[1],R.shape[0]))
    shut=cv2.resize(cv2.morphologyEx(cv2.resize(both,None,fx=1/Z,fy=1/Z,interpolation=cv2.INTER_AREA),cv2.MORPH_CLOSE,k(r)),(R.shape[1],R.shape[0]),interpolation=cv2.INTER_LINEAR)>0; shut=cv2.erode(shut.astype(u),k(2 if far else 4))>0   # not the rim of the light
    core=shut&(peak>70)&(Lu<peak*(.72 if far else .66))&(Lu<138)&(ui>0); core=core.astype(u); core=cv2.morphologyEx(core,cv2.MORPH_OPEN,k(1)) if far else cv2.dilate(cv2.morphologyEx(core,cv2.MORPH_OPEN,k(4)),k(7))&core; near=cv2.dilate(both,k(3 if far else 5)); nc,lab,st,_=cv2.connectedComponentsWithStats(core); ok=np.zeros(nc,bool)
    edge=cv2.morphologyEx(core,cv2.MORPH_GRADIENT,k(1)); 
    for i in range(1,nc):
        m=(lab==i)&(edge>0); ok[i]=st[i,4]>(3 if far else 7)*Z*Z and near[m].mean()>.62
    core=ok[lab]; core=(cv2.GaussianBlur(core.astype(np.float32),(0,0),1.1)>.5).astype(u)
    U=cv2.morphologyEx(both|core,cv2.MORPH_CLOSE,k(Z)); U=(cv2.GaussianBlur(U.astype(np.float32),(0,0),2.)>.5).astype(u)
    nc,lab,st,_=cv2.connectedComponentsWithStats(U); keep=np.zeros(nc,bool)
    for i in range(1,nc): keep[i]=st[i,4]>20*Z*Z and (far or w or st[i,4]>150*Z*Z or core[lab==i].mean()>.06)
    U=keep[lab].astype(u); core&=U
    # which colour: the nearest coloured point decides
    dy,dr=[cv2.distanceTransform(1-m,cv2.DIST_L2,3) for m in (yel,red)]; isy=cv2.GaussianBlur((dy<dr).astype(np.float32),(0,0),2*Z)>.5; out=[]
    for t,m in ((1,U&~isy),(0,U&isy)): out+=[[t]+c for c in outlines(cv2.dilate(m.astype(u),k(2))&U,14)]
    clear=cv2.blur(Lu,(5*Z,5*Z))>82   # over the bright sky the line is half transparent
    return n,out+[[2]+c for c in outlines(core&~clear,2.5,.9)]+[[3]+c for c in outlines(core&clear,2.5,.9)]
if __name__=='__main__':
    cv2.setNumThreads(1); L=[n for a,b in RANGES for n in range(a,b+1)]
    with Pool(4) as p: D=dict(p.imap_unordered(one,L,8))
    json.dump({str(k):D[k] for k in sorted(D) if D[k]},open(HERE/'eclairs.json','w'),separators=(',',':')); print(len(D),'pictures',(HERE/'eclairs.json').stat().st_size//1024,'KB')
