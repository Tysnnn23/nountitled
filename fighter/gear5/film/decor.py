# Scenery: turns the traced outlines (decor_formes.py) into world-space shapes with colours, ground heights, ground light and sky. Writes decor.json + ciel.png
# python3 decor.py <work dir with ref2/ and sfm/loc.json>      World: studs, character at 0, +z towards the first camera.
import sys,json,numpy as np,cv2; from pathlib import Path; from decor_formes import FORMES
W=Path(sys.argv[1]); HERE=Path(__file__).parent; F=256.35; S=4.4
L={int(k):v for k,v in json.load(open(W/'sfm/loc.json')).items()}; FR=dict(A=2,B=450,C=800,D=382)
im=lambda n:cv2.resize(cv2.imread(str(W/f"ref2/all_{n:04d}.jpg")),(720,359))[:,:,::-1].astype(np.float32)
Q=np.load(W/'Q.npy'); R0=lambda n:Q@np.array(L[n][0]).T; C0=lambda n:-S*R0(n)@np.array(L[n][1])   # camera-to-world, before the shift of the origin
def ray(u,v): return np.array([(u-360)/F,(v-179)/F,1.])
ORG=C0(2)+R0(2)@(ray(360,302)*15.4)                                 # his feet in the first shot
cam=lambda n:(R0(n),C0(n)-ORG)
# the last shot is solved again from trees seen in the first one: (place in the first picture, depth, place in the last picture)
from scipy.optimize import least_squares
from scipy.spatial.transform import Rotation as Ro
MATCH=[((438,168),14.5,(552,178),3),((234,133),33,(362,150),2),((288,168),36,(408,180),2),((338,186),38,(459,195),2),((369,163),37,(493,170),2),((177,188),29,(322,201),2)]
Ra,Ca=cam(2); W3=[Ca+Ra@(ray(*a)*d*S) for a,d,*_ in MATCH]; GLx=np.diag([1.,-1.,-1.])
def cC(x): return Ro.from_euler('YXZ',[x[0],x[1],x[2]],degrees=True).as_matrix()@GLx,np.array([x[3],x[4],x[5]])
def err(x):
    R,c=cC(x); e=[]
    for P,(_,_,o,sg) in zip(W3,MATCH): q=R.T@(P-c); e+=[(q[0]/q[2]*F+360-o[0])/sg,(q[1]/q[2]*F+179-o[1])/sg]
    return np.r_[e,(x[3]-0)/6,(x[4]-5.3)/.7,(x[5]-15.4)/4,x[2]/2]
sol=least_squares(err,[25,8,0,0,5.3,15.4]); print('last shot camera',sol.x.round(1),'error',np.abs(err(sol.x)[:12]).round(1)); CAMC=cC(sol.x); cam0=cam; cam=lambda n:CAMC if n==800 else cam0(n)
json.dump(dict(S=S,Q=Q.tolist(),org=ORG.tolist(),c800=dict(ypr=sol.x[:3].tolist(),c=sol.x[3:].tolist())),open(W/'monde.json','w'))
PL=dict(A=np.median([im(n) for n in range(2,27,3)],0),B=im(450),C=np.median([im(n) for n in range(780,866,4)],0),D=im(382))
def outline(k,p):
    if k!='T': return np.array([(x/2.5,y/2.5+20) for x,y in p],np.float32)
    l=[];r=[]; p=np.array(p,float); p=np.c_[p[:,0]/2.5,p[:,1]/2.5+20,p[:,2]/2.5]
    for i in range(len(p)): d=p[min(i+1,len(p)-1),:2]-p[max(i-1,0),:2]; d/=np.hypot(*d); n=np.array([-d[1],d[0]])*p[i,2]; l.append(p[i,:2]+n); r.append(p[i,:2]-n)
    return np.array(l+r[::-1],np.float32)
ID={v:np.full((359,720),-1,int) for v in PL}; Z={v:np.full((359,720),1e9) for v in PL}
for i,(v,d,k,p,*_) in enumerate(FORMES): m=np.zeros((359,720),np.uint8); cv2.fillPoly(m,[np.round(outline(k,p)*16).astype(int)],1,shift=4); q=(m>0)&(d<Z[v]); ID[v][q]=i; Z[v][q]=d
body={v:np.zeros((359,720),bool) for v in PL}; body['A'][205:315,312:412]=1; body['A'][205:260,505:545]=1; body['B'][150:359,190:560]=1; body['C'][195:315,295:430]=1; body['D'][40:340,300:520]=1
for v in PL: body[v][:22]=1; body[v][341:]=1; body[v][:,:60]|=(np.arange(359)<30)[:,None]
out=[]; base=[]
for i,(v,d,k,p,th) in enumerate(FORMES):
    R,c=cam(FR[v]); O=outline(k,p); m=(ID[v]==i)&~body[v]; m=cv2.erode(m.astype(np.uint8),np.ones((3,3),np.uint8))>0; Y,X=np.nonzero(m); u0,v0=O.mean(0)
    if len(X)>12:
        col=PL[v][Y,X]; x=(X-u0)/40; y=(Y-v0)/40; A=np.c_[np.ones_like(x),x,y]; lam=np.diag([.01,len(X)*.15,len(X)*.05]); w=np.ones(len(X))
        for _ in range(4): co=np.linalg.solve(A.T@(A*w[:,None])+lam,A.T@(col*w[:,None])); w=1/(1+(np.abs(col-A@co).max(1)/18)**2)
    else: co=None
    rt=R[:,0];dn=R[:,1];fw=R[:,2]; loc=lambda u,w:((u-u0)/F*d*S,(v0-w)/F*d*S); o=c+R@(ray(u0,v0)*d*S); s=dict(k=k,o=o.round(3).tolist(),r=rt.round(5).tolist(),u=(-dn).round(5).tolist(),f=fw.round(5).tolist(),c=None if co is None else (np.r_[co[0]/255,co[1]/255*F/(d*S*40),-co[2]/255*F/(d*S*40)]).round(5).tolist(),v=v,d=d)
    if k=='T':
        P=np.array(p,float); s['p']=[[*np.round(loc(a/2.5,b/2.5+20),3).tolist(),round(h/2.5/F*d*S,3)] for a,b,h in P]
        if P[-1,1]>P[0,1]+150 and v!='D': base.append((c+R@(ray(P[-1,0]/2.5,P[-1,1]/2.5+20)*d*S)))
    else: s['p']=[np.round(loc(a,b),3).tolist() for a,b in O]; s['t']=th*S
    out.append(s)
# shapes without visible pixels take the colour of the nearest same kind
for s in out:
    if s['c'] is None: q=min((a for a in out if a['c'] and a['k']==s['k']),key=lambda a:abs(a['d']-s['d'])+(a['v']!=s['v'])*5); s['c']=q['c'][:3]+[0]*6
# ground heights: passes through the tree bases and his feet
R,c=cam(800); feet=c+R@(ray(360,302)*15.4); base=np.array(base+[feet,[0,0,0]]); print('feet in the last shot',feet.round(2)); print('bases',base.round(1).tolist())
G=np.c_[np.ones(len(base)),base[:,0],base[:,2]]; pl=np.linalg.solve(G.T@G+np.diag([1e-6,400,400]),G.T@base[:,1]); res=base[:,1]-G@pl
def gh(x,z): w=np.exp(-((x[...,None]-base[:,0])**2+(z[...,None]-base[:,2])**2)/(2*13**2))+1e-9; ww=np.r_[np.full(len(base)-2,1.),1.6,1.6]; near=(w*ww*res).sum(-1)/(w.sum(-1)+.25); return pl[0]+pl[1]*x+pl[2]*z+near
k0=float(gh(np.zeros(1),np.zeros(1))[0]); print('plane',pl.round(4),'height at his feet',round(k0,2),'last shot',gh(feet[:1],feet[2:]).round(2),feet[1].round(2))
# ground grid: same warp as the mesh, colours read on the pictures
N=161; u=np.linspace(-1,1,N); g=np.sign(u)*np.abs(u)**1.9*420; X,Zz=np.meshgrid(g,g); H=gh(X,Zz)-k0*np.exp(-(X**2+Zz**2)/200); acc=np.zeros((N,N,3)); ww=np.zeros((N,N))
for v,we in (('A',1.),('C',1.),('B',.7)):
    R,c=cam(FR[v]); q=(np.stack([X,H,Zz],-1)-c)@R; z=q[...,2]; a=q[...,0]/np.maximum(z,.1)*F+360; b=q[...,1]/np.maximum(z,.1)*F+179; ok=(z>3)&(a>2)&(a<717)&(b>24)&(b<338); ai=np.clip(a,0,719).astype(int); bi=np.clip(b,0,358).astype(int); ok&=(ID[v][bi,ai]<0)&~body[v][bi,ai]; bl=cv2.GaussianBlur(PL[v],(0,0),1.2); px=bl[bi,ai]; gr=(px[...,1]>px[...,2]*.92)&(px[...,1]>=px[...,0]*.95); ok&=gr; w=ok*we; acc+=px*w[...,None]; ww+=w
col=acc/np.maximum(ww,1e-6)[...,None]; has=ww>0; print('ground seen',has.mean().round(3))
b=col*has[...,None]; w=has.astype(np.float32); f=b.copy(); fw=w.copy(); cur=b.astype(np.float32); cw=w.copy(); fill=np.where(has[...,None],col,0).astype(np.float32); done=has.copy()
for s_ in (1,2,4,8,16,32): bb=cv2.GaussianBlur(b.astype(np.float32),(0,0),s_); bw=cv2.GaussianBlur(w,(0,0),s_); q=(~done)&(bw>.02); fill[q]=(bb/np.maximum(bw,1e-6)[...,None])[q]; done|=q
fill[~done]=np.array([20,40,16]); fill=cv2.GaussianBlur(fill,(0,0),.6)
# sky: picture on azimuth (-75..75 deg) x elevation (-6..60 deg)
SW,SH=300,132; az=np.radians(np.linspace(-75,75,SW)); el=np.radians(np.linspace(60,-6,SH)); Az,El=np.meshgrid(az,el); D=np.stack([np.sin(Az)*np.cos(El),np.sin(El),-np.cos(Az)*np.cos(El)],-1); sa=np.zeros((SH,SW,3),np.float32); sw=np.zeros((SH,SW),np.float32)
for v in 'ABCD':
    R,c=cam(FR[v]); q=D@R; z=q[...,2]; a=q[...,0]/np.maximum(z,.05)*F+360; b=q[...,1]/np.maximum(z,.05)*F+179; ok=(z>.1)&(a>3)&(a<716)&(b>26)&(b<330); ai=np.clip(a,0,719).astype(int); bi=np.clip(b,0,358).astype(int); free=cv2.erode(((ID[v]<0)&~body[v]).astype(np.uint8),np.ones((5,5),np.uint8))>0; px=cv2.GaussianBlur(PL[v],(0,0),1.5)[bi,ai]; hi=El>np.radians(13); skyc=(px[...,1]>np.where(hi,112,100))&(px[...,2]>np.where(hi,196,150))&(px[...,0]<215)&(px[...,0]<px[...,1]*1.32)&(px[...,2]>px[...,1]*1.05); skyc=cv2.erode(skyc.astype(np.uint8),np.ones((3,3),np.uint8))>0; ok&=free[bi,ai]&skyc&(El>np.radians(3)); edge=np.minimum(np.minimum(a,720-a),120)/120*(.3 if v in 'BD' else 1); w=(ok*np.maximum(edge,.02)).astype(np.float32); sa+=px*w[...,None]; sw+=w
fill2=sa/np.maximum(sw,1e-6)[...,None]; done=sw>0; print('sky seen',done.mean().round(3)); m=done.astype(np.float32); b=fill2*m[...,None]
for s_ in (2,4,8,16,32,64): bb=cv2.GaussianBlur(b,(0,0),s_); bw=cv2.GaussianBlur(m,(0,0),s_); q=(~done)&(bw>.06); fill2[q]=(bb/np.maximum(bw,1e-6)[...,None])[q]; done|=q
fill2[~done]=(125,140,215); fill2=cv2.GaussianBlur(fill2,(0,0),1.6); cv2.imwrite(str(HERE/'ciel.png'),np.clip(fill2,0,255).astype(np.uint8)[:,:,::-1])
json.dump(dict(formes=out,n=N,ext=420,pw=1.9,h=np.round(H,2).ravel().tolist(),sol=np.clip(np.round(fill),0,255).astype(int).ravel().tolist()),open(HERE/'decor.json','w'),separators=(',',':')); print((HERE/'decor.json').stat().st_size//1024,'KB',len(out),'shapes')
