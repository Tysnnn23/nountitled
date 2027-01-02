# Motion of the film: merges the captured shots (camera + body), puts them in the world, smooths, fills the gaps. Writes mouvement.json
# python3 mouvement.py <work dir>      Row per picture (29 per second): camera place 3 + turn 4, torso place 3 + turn 4, head, left arm, right arm, left leg, right leg turns 4 each.
import sys,json,numpy as np; from pathlib import Path; from scipy.spatial.transform import Rotation as Ro
W=Path(sys.argv[1]); HERE=Path(__file__).parent; N=956; F=256.35
from scipy.interpolate import PchipInterpolator as Pch
from scipy.ndimage import median_filter
M=json.load(open(W/'monde.json')); S,Q,ORG=M['S'],np.array(M['Q']),np.array(M['org']); L={int(k):v for k,v in json.load(open(W/'sfm/loc.json')).items()}
D=json.load(open(HERE/'decor.json')); gn=D['n']; gh=np.array(D['h']).reshape(gn,gn)
def ground(x,z):
    a,b=[np.clip((np.sign(v)*(min(1,abs(v)/D['ext']))**(1/D['pw'])+1)/2*(gn-1),0,gn-1.001) for v in (x,z)]; i,j=int(a),int(b); f,g=a-i,b-j; return (gh[j,i]*(1-f)+gh[j,i+1]*f)*(1-g)+(gh[j+1,i]*(1-f)+gh[j+1,i+1]*f)*g
GL=np.diag([1.,-1.,-1.])
camR={n:Q@np.array(v[0]).T for n,v in L.items()}; camC={n:-S*camR[n]@np.array(v[1])-ORG for n,v in L.items()}
PIV=np.array([(0,0,0),(0,1,0),(1,.5,0),(-1,.5,0),(1,-1,0),(-1,-1,0)],float); BOX=[((0,0,0),(1,1,.5)),((0,.55,0),(.6,.6,.6)),((.5,-.5,0),(.5,1,.5)),((-.5,-.5,0),(.5,1,.5)),((-.5,-1,0),(.5,1,.5)),((.5,-1,0),(.5,1,.5))]
def low(P,R,which=range(6)):
    m=1e9
    for b in which:
        c,h=BOX[b]; X=np.array([[c[0]+h[0]*i,c[1]+h[1]*j,c[2]+h[2]*k] for i in(-1,1) for j in(-1,1) for k in(-1,1)])
        if b: X=X@R[b].T+PIV[b]
        m=min(m,(X@R[0].T)[:,1].min())
    return P[1]+m
T={}
def shot(name,a,b):
    z=np.load(W/f'tr_{name}.npz')
    for n,p,R,e in zip(z['n'],z['p'],z['R'],z['e']):
        if a<=n<=b: T[int(n)]=(p,R,float(e))
def smooth_rot(Rs,s,w=None):
    n=len(Rs); out=[]; w=np.ones(n) if w is None else w
    for i in range(n): d=np.arange(n)-i; k=np.exp(-.5*(d/s)**2)*w; j=np.where(k>1e-3)[0]; U,_,V=np.linalg.svd(np.einsum('i,ijk->jk',k[j],Rs[j])); out.append(U@np.diag([1,1,np.linalg.det(U@V)])@V)
    return np.array(out)
def smooth(x,s,w=None):
    n=len(x); w=np.ones(n) if w is None else w; d=np.arange(n)[:,None]-np.arange(n); k=np.exp(-.5*(d/s)**2)*w; return (k@x)/k.sum(1,keepdims=True)
eu=lambda p,y,r:Ro.from_euler('YXZ',[y,p,r],degrees=True).as_matrix()   # pitch, yaw, roll in the order of the engine
cw=lambda n:camR[n]@GL                                                     # camera turn with OpenGL axes
OUT=np.zeros((N+1,34)); SEEN=np.zeros(N+1,bool)
def put(n,C,Rc,P,R): q=lambda m:Ro.from_matrix(m).as_quat(); OUT[n]=np.r_[C,q(Rc),P,q(R[0]),*[q(R[b]) for b in range(1,6)]]; SEEN[n]=True
# where the face looks, read on the pictures: turn to the right of the picture, down, tilt to the right (degrees, seen from the camera)
TETE={28:(-15,-8,0),30:(-10,5,5),32:(-5,20,12),34:(30,15,0),36:(45,5,-5),38:(40,0,-8),40:(25,10,-5),42:(10,25,5),44:(5,30,8),46:(10,32,8),48:(8,38,5),50:(8,42,3),54:(8,50,3),58:(10,48,8),60:(12,50,12),64:(18,62,20),68:(5,72,15),72:(2,75,5),78:(0,82,5),82:(5,86,5),84:(0,76,3),86:(0,54,3),88:(5,28,2),90:(5,25,2),92:(10,36,5),94:(5,62,10),96:(10,80,22),98:(5,80,15),100:(25,28,5),102:(75,8,0),104:(75,8,-10),106:(30,55,15),108:(25,50,25),110:(20,60,42),112:(22,68,55),114:(0,72,0),116:(0,22,0),118:(5,35,5),120:(0,52,10),122:(-5,58,-5),124:(-18,58,-25),126:(25,58,-48),128:(18,58,-35),130:(0,62,-5),132:(5,30,10),134:(10,15,5),136:(5,35,10),138:(15,66,38),140:(0,62,-5),142:(0,58,-5),144:(3,42,-5),146:(10,16,-8),148:(-5,52,10),149:(0,62,-10),150:(0,70,-32),151:(5,74,-58),152:(8,76,-62),153:(3,76,0),154:(4,46,2),156:(0,15,5),160:(0,5,0),162:(0,20,0),164:(0,38,-10),166:(0,46,-18),168:(0,40,-12),170:(0,20,10),172:(5,10,12),173:(5,5,20),
 473:(0,82,5),475:(0,80,0),477:(0,58,0),479:(8,45,8),481:(0,50,0),483:(0,50,0),485:(0,58,28),487:(0,60,24),489:(0,52,5),491:(40,25,0),493:(30,20,-10),495:(0,45,0),497:(0,74,0),503:(0,64,0),511:(0,76,0),517:(2,76,4),519:(5,78,20),521:(5,80,55),523:(10,70,34),525:(0,58,5),527:(0,50,5),529:(0,57,0),531:(0,66,0),541:(0,68,0),547:(0,64,0),557:(5,70,5),561:(0,56,0),565:(0,56,0),571:(0,60,-3),575:(5,68,5),577:(12,62,14),579:(28,52,12),581:(60,38,5),583:(108,14,0),585:(132,0,0),587:(126,-4,0),589:(85,2,0),591:(45,8,0),593:(12,12,0),595:(-24,16,4),597:(-38,16,8),599:(-46,16,10),601:(-50,16,10),603:(-44,15,6),605:(-34,14,5),607:(-8,15,5),609:(4,15,5),611:(0,10,3),613:(4,12,3),615:(5,12,5),617:(5,6,9)}
_tk=sorted(TETE); _tf={}
def head_cam(n):
    for a,b in ((28,173),(473,617)):
        if a<=n<=b: k=[i for i in _tk if a<=i<=b]; _tf.setdefault(a,Pch(k,np.array([TETE[i] for i in k],float))); y,p,r=_tf[a](n); return Ro.from_euler('ZYX',[-r,y,p],degrees=True).as_matrix()
    return None
def capture(a,b,rot,X=(0,0),sr=.9,sc=3.,sb=1.):
    """captured frames a..b: rot(n) = camera turn (OpenGL); the body stays over X, feet on the ground; the camera follows from it"""
    F_=np.arange(a,b+1); p=np.array([T[n][0] for n in F_]); R=np.array([T[n][1] for n in F_]); e=np.array([T[n][2] for n in F_]); w=1/(.15+e)**2
    Rc=smooth_rot(np.array([rot(n) for n in F_]),sr); uv=smooth(p[:,:2]/p[:,2:],.6); d=np.exp(smooth(np.log(median_filter(p[:,2:],size=(3,1),mode='nearest')),1.1,w)); p=np.c_[uv*d,d]*[1,-1,-1]
    R=R.copy(); R[:,0]=np.einsum('ij,njk->nik',GL,R[:,0]); W_=np.einsum('nij,njk->nik',Rc,R[:,0]); q_=np.array([any(i<=n<=j for i,j in MAIN) for n in F_]); W_=np.where(q_[:,None,None],smooth_rot(W_,.55,w),smooth_rot(W_,sb,w)); L_=[W_]+[np.where(q_[:,None,None],smooth_rot(R[:,k],.6,w),smooth_rot(R[:,k],sb*1.1,w)) for k in range(1,6)]; R=np.stack(L_,1)
    for i,n in enumerate(F_):
        h=head_cam(n)
        if h is not None: R[i,1]=R[i,0].T@Rc[i]@h
    off=np.einsum('nij,nj->ni',Rc,p); lo=np.array([low(np.zeros(3),r) for r in R]); C=np.c_[np.full(len(F_),X[0]),-lo,np.full(len(F_),X[1])]-off
    C=median_filter(C,size=(7,1),mode='nearest'); C=smooth(C,sc); P=C+off; g=np.array([ground(q[0],q[2]) for q in P]); pen=np.maximum(0,g-(P[:,1]+lo)); pen=smooth(median_filter(pen,5,mode='nearest')[:,None],2.)[:,0]; C[:,1]+=pen; P[:,1]+=pen
    for i,n in enumerate(F_): put(n,C[i],Rc[i],P[i],R[i])
    return C,P
# ---- who was captured where
for s in (('B1a',28,71),('B1b',72,112),('K1',113,125),('K2',126,133),('B2b',134,148),('K3',149,161),('K4',162,173),('L1',355,361),('L2',362,370),('C',371,399),('E1a',471,495),('E1b',496,545),('E2a',546,583),('E2b',598,617),('K5',579,586),('K6',587,597)): shot(*s)
# passages posed by hand from the pictures: torso centre (px), distance, torso up / front, left arm, right arm, left leg, right leg (picture frame: x right, y up, z to the camera)
MAIN={(72,99):{72:((390,228),5.6,(.1,.65,.75),(0,-.75,.65),(-.2,-.9,.4),(.35,-.65,.65),(.1,-1,-.05),(-.1,-1,-.05)),74:((392,232),5.5,(.05,.6,.8),(0,-.8,.6),(-.2,-.9,.4),(.4,-.7,.6),(.1,-1,-.05),(-.1,-1,-.05)),76:((415,205),5.3,(.15,.45,.88),(0,-.88,.45),(.1,-.95,.3),(.15,-.9,.4),(.1,-1,-.05),(-.1,-1,-.05)),78:((440,190),5.2,(.35,.35,.87),(0,-.9,.35),(.1,-.95,.3),(-.12,-.85,.5),(.1,-1,-.05),(-.1,-1,-.05)),80:((430,225),5.2,(.3,.2,.93),(0,-.95,.2),(.1,-.95,.3),(-.25,-.8,.55),(.1,-1,-.05),(-.1,-1,-.05)),82:((410,225),5.2,(.3,.2,.93),(0,-.95,.2),(.1,-.95,.3),(-.1,-.85,.5),(.1,-1,-.05),(-.1,-1,-.05)),84:((420,200),5.2,(.25,.4,.88),(0,-.88,.4),(.05,-.9,.4),(-.05,-.9,.45),(.1,-1,-.05),(-.1,-1,-.05)),86:((425,215),5.0,(.2,.65,.73),(0,-.73,.65),(-.1,-.85,.5),(.35,-.7,.6),(.1,-1,-.05),(-.1,-1,-.05)),88:((440,245),4.7,(0,.85,.5),(0,-.5,.85),(-.35,-.6,.7),(.5,-.6,.6),(.1,-1,-.05),(-.1,-1,-.05)),90:((455,258),4.6,(0,.85,.5),(.05,-.5,.85),(-.45,-.35,.8),(.5,-.6,.6),(.1,-1,-.05),(-.1,-1,-.05)),92:((450,245),4.7,(.15,.8,.57),(0,-.57,.8),(-.2,-.7,.7),(.3,-.75,.6),(.1,-1,-.05),(-.1,-1,-.05)),94:((435,225),5,(.35,.5,.8),(0,-.8,.5),(0,-.9,.4),(0,-.9,.4),(.1,-1,-.05),(-.1,-1,-.05)),96:((435,225),5.1,(.45,.35,.82),(0,-.9,.35),(.1,-.9,.4),(-.05,-.9,.4),(.1,-1,-.05),(-.1,-1,-.05)),98:((440,222),5.2,(.5,.3,.8),(0,-.9,.35),(.1,-.9,.4),(-.1,-.9,.4),(.1,-1,-.05),(-.1,-1,-.05))},
 (108,133):{108:((430,235),5.5,(.5,.6,.6),(0,-.6,.8),(-.5,.3,-.5),(-.4,-.8,.4),(.1,-1,-.05),(-.1,-1,-.05)),110:((440,235),5.5,(.72,.3,.62),(.1,-.85,.5),(.2,-.9,.2),(-.85,-.4,.3),(.1,-1,-.05),(-.1,-1,-.05)),112:((430,238),5.5,(.8,.15,.58),(.1,-.9,.45),(.2,-.9,.2),(-.97,-.1,.25),(.1,-1,-.05),(-.1,-1,-.05)),114:((410,205),5.5,(0,.95,.3),(0,-.3,.95),(.75,-.35,.6),(-.7,-.5,.55),(.1,-1,-.05),(-.1,-1,-.05)),
 116:((428,222),5.5,(.05,.97,.2),(0,0,1),(-.6,.6,.55),(-.3,.15,1),(.15,-1,.1),(-.2,-1,.1)),119:((412,242),5.5,(.05,1,-.05),(-.55,0,.8),(-.55,.5,.5),(-.8,.35,.4),(.15,-1,0),(-.15,-1,.2)),
 121:((418,252),5.5,(-.5,.83,.1),(-.1,0,1),(.3,-1,-.3),(-1,0,.35),(.1,-1,-.1),(-.15,-1,.25)),123:((420,246),5.4,(-.66,.72,.15),(-.1,0,1),(.4,-.6,-.7),(-1,-.1,.35),(.12,-1,0),(-.1,-1,.1)),124:((424,246),5.3,(-.8,.6,.15),(0,.1,1),(.5,-.3,-.8),(-.55,-.5,.7),(.12,-1,0),(-.05,-1,0)),
 125:((412,246),5.3,(-.93,.3,.15),(0,.1,1),(.3,-.3,-.9),(-.05,-1,.3),(.15,-1,-.1),(0,-1,0)),127:((408,250),5.2,(-.96,.2,.15),(0,.1,1),(.3,-.3,-.9),(.3,-.95,.3),(.15,-1,-.1),(0,-1,-.1)),129:((420,226),5.2,(-.75,.66,.1),(.1,.05,1),(.3,-.3,-.9),(-.05,-1,.25),(.1,-1,0),(-.15,-1,0)),
 130:((445,224),5.2,(-.03,1,0),(.15,0,1),(-.8,-.2,-.6),(-1,.02,.35),(0,-1,0),(-.25,-1,.05)),131:((444,226),5.2,(.05,1,.05),(-.45,0,.9),(-.95,.12,.35),(-.9,-.3,.4),(.02,-1,0),(-.3,-1,-.1)),133:((430,212),5.2,(.22,.95,.1),(-.3,0,.95),(-.72,.35,.6),(-.45,-.35,.8),(.12,-1,.1),(-.35,-.85,-.3))},
 (148,156):{148:((416,276),5.1,(-.35,.75,.55),(0,-.5,.85),(.7,-.4,.65),(-.5,-.8,.2),(.25,-1,-.2),(0,-1,-.2)),149:((470,283),4.9,(-.75,.55,.4),(0,-.3,.95),(.2,-.2,-.95),(.3,-.85,.45),(.25,-.95,-.2),(.05,-1,-.1)),150:((494,275),4.6,(-.93,.25,.3),(0,-.1,1),(.2,-.2,-.95),(-.1,-.95,.35),(.2,-.95,-.2),(.05,-1,-.1)),
 151:((545,243),4.3,(-.97,0,.25),(0,-.1,1),(.1,-.3,-.95),(.05,-1,.2),(.2,-.95,-.2),(.05,-1,-.1)),152:((612,240),4.2,(-.9,.1,.42),(0,-.2,1),(.1,-.3,-.95),(.02,-1,.15),(.2,-.95,-.2),(.05,-1,-.1)),153:((508,252),4.6,(.02,.8,.6),(0,-.6,.8),(.25,-.95,.25),(-.15,-1,.2),(.1,-1,-.1),(-.1,-1,-.1)),
 154:((466,214),5.3,(.06,.95,.22),(.05,-.2,1),(.75,-.05,.65),(-.1,-1,.25),(.1,-.75,.65),(-.15,-1,-.05)),155:((440,226),6.7,(.1,.97,.12),(.1,0,1),(.45,.45,.75),(-.12,-.75,.65),(.1,-.5,.85),(-.15,-1,-.1)),157:((380,244),8,(.15,.95,.1),(.1,0,1),(.3,.5,.8),(-.1,.45,.85),(.15,-.5,.85),(-.1,-1,-.1))},
 (576,606):{576:((400,262),5.3,(.2,.72,.65),(-.1,-.65,.75),(.1,-1,.2),(-.75,.05,.6),None,None),578:((400,258),5.3,(.18,.78,.55),(.1,-.5,.85),(.15,-1,.1),(-.35,.05,.9),None,None),579:((392,258),5.3,(.15,.85,.45),(.35,-.35,.85),(.4,-.85,-.1),(.05,-.1,1),None,None),581:((366,252),5.3,(.2,.93,.28),(.8,-.2,.55),(.5,-.8,-.3),(.72,-.28,.62),None,None),
 583:((364,250),5.3,(.18,.97,.1),(.98,-.1,-.15),(.3,-.9,-.4),(.85,-.5,.25),None,None),585:((366,242),5.3,(.07,1,0),(.8,0,-.6),(-.2,-.95,-.3),(.62,-.75,.2),None,None),587:((372,240),5.3,(.05,1,0),(.85,0,-.5),(-.2,-.95,-.3),(.45,-.85,.25),None,None),589:((376,238),5.3,(.05,1,0),(1,0,.05),(0,-.95,-.3),(.22,-.95,.25),None,None),
 591:((400,236),5.3,(.02,1,.03),(.97,0,.22),(.3,-.95,-.2),(.25,-.85,.45),None,None),593:((406,238),5.3,(0,1,.06),(.45,0,.9),(.45,-.85,.2),(.25,-.9,.4),None,None),595:((410,232),5.3,(-.03,.99,.1),(-.1,0,1),(.68,-.7,.25),(-.05,-.95,.35),None,None),597:((414,230),5.3,(-.05,.99,.12),(-.5,0,.86),(.7,-.62,.4),(-.65,-.72,.2),None,None),
 600:((420,230),5.2,(-.05,.99,.14),(-.85,.1,.5),(.5,-.75,.42),(-.35,-.9,-.2),None,None),603:((424,228),5.2,(-.03,.99,.12),(-.88,.1,.46),(.28,-.86,.42),(-.2,-.95,-.2),None,None),606:((424,226),5.3,(0,1,.1),(-.85,.1,.5),(0,-.94,.35),(-.1,-1,-.2),None,None)},
 (614,631):{615:((404,244),5.1,(-.03,1,.1),(.3,0,.95),(-.6,-.5,.45),(.72,-.45,.45),None,None),616:((404,250),5.1,(-.03,.99,.12),(.25,0,.97),(-.85,-.25,.35),(.95,-.02,.25),None,None),617:((402,255),5.1,(-.03,.99,.12),(.2,0,.98),(-.9,.05,.3),(.93,.28,.2),None,None),
 618:((402,258),5.1,(-.03,.99,.12),(.15,0,.99),(-.85,.34,.28),(.84,.48,.18),None,None),620:((400,262),5.1,(-.02,.99,.12),(.1,0,.99),(-.78,.55,.22),(.76,.62,.16),None,None),623:((402,264),5.1,(0,.99,.12),(.06,0,1),(-.74,.66,.16),(.72,.68,.14),None,None),625:((416,284),5.1,(0,.99,.12),(0,0,1),(-.74,.66,.14),(.68,.72,.14),None,None),
 627:((416,290),5.1,(0,1,.08),(0,0,1),(-.64,.76,.14),(.56,.82,.14),None,None),629:((418,268),5.7,(0,1,.04),(0,0,1),(-.44,.88,.14),(.44,.88,.14),None,None),630:((412,262),6.6,(0,1,.04),(0,0,1),(-.1,.98,.14),(.1,.98,.14),None,None),631:((404,262),7.4,(0,1,.02),(0,0,1),(-.5,.85,.14),(.5,.85,.14),None,None)}}
nz=lambda v:np.array(v,float)/np.linalg.norm(v)
# on the ground, springing up, crouched again: place of the hair (px), distance of the torso, torso up / front, left hand, right hand (px), legs
SOL={473:((412,174),4.1,(.05,-.12,.99),(0,-1,-.1),(550,205),(312,240),(.25,.5,-.8),(-.25,.5,-.8),'ff'),474:((410,200),6.6,(0,-.25,.97),(0,-1,-.25),(502,198),(306,220),(.25,.9,-.35),(-.25,.9,-.35),'ff'),476:((388,258),6.6,(0,-.25,.97),(0,-1,-.25),(456,266),(302,252),(.3,.75,-.6),(-.35,.75,-.6),'ff'),
 479:((446,234),6.2,(.55,-.02,.83),(.3,-.9,-.2),(500,262),(376,320),(-.5,-.4,-.75),(-.3,-.6,-.75),'ff'),482:((423,186),6.2,(.18,.62,.76),(.05,-.76,.65),(478,282),(350,200),(.15,-1,-.2),(-.1,-1,-.2),'nf'),485:((446,190),6.0,(.35,.5,.8),(0,-.85,.5),(500,250),(318,216),(.1,-1,-.35),(-.1,-1,-.35),'ff'),
 488:((432,152),6.0,(0,.72,.7),(0,-.7,.72),(462,290),(352,152),(.2,-.95,-.3),(-.1,-.95,-.3),'nf'),491:((378,114),6.1,(-.2,.95,.25),(.3,-.1,.95),(486,126),(342,222),(.2,-1,0),(-.1,-1,-.1),'fn'),494:((432,128),7.2,(0,-.12,.99),(0,-1,-.12),(520,136),(318,136),(.2,-.05,-.97),(-.2,-.05,-.97),'ff'),
 497:((423,204),6.9,(0,-.1,1),(0,-1,-.1),(490,220),(338,220),(.2,-.1,-.95),(-.2,-.1,-.95),'ff'),500:((423,270),6.4,(0,-.28,.96),(0,-1,-.28),(498,256),(336,258),(.2,0,-.97),(-.2,0,-.97),'ff'),505:((446,262),6,(.1,-.22,.97),(.1,-1,-.2),(520,254),(342,252),(.2,-.1,-.95),(-.2,-.1,-.95),'ff'),
 510:((402,240),5.5,(0,-.15,.99),(0,-1,-.15),(500,238),(304,208),(.2,-.2,-.93),(-.2,-.2,-.93),'ff'),515:((423,236),4.9,(0,-.12,.99),(0,-1,-.12),(528,236),(314,244),(.2,-.3,-.92),(-.2,-.3,-.92),'fn'),520:((484,246),5.1,(.5,-.2,.84),(-.1,-1,-.2),(560,250),(354,256),(.2,-.4,-.9),(-.2,-.4,-.9),'fn'),
 526:((430,128),5.7,(.02,.55,.83),(0,-.83,.55),(520,150),(358,252),(.15,-.9,-.4),(-.15,-.9,-.4),'fn'),532:((423,138),5.1,(0,.42,.9),(0,-.9,.42),(540,212),(338,232),(.12,-.9,-.4),(-.12,-.9,-.4),'nn'),538:((420,172),4.9,(0,.25,.97),(0,-.97,.25),(486,236),(326,232),(.12,-.95,-.3),(-.12,-.95,-.3),'nn'),541:((428,158),4.9,(0,.3,.95),(0,-.95,.3),(482,240),(330,236),(.12,-.95,-.3),(-.12,-.95,-.3),'nn')}
def ground_pose(h,d,u,f,lh,rh,ll,rl,side='nn'):
    A=fr(u,f); dh=max(d-1.75*A[2,1],1.6); at=lambda px,z:np.array([(px[0]-360)/F*z,-(px[1]-179)/F*z,-z]); c=at(h,dh)-A@np.array([0,1.75,0]); arm=[]
    for px,sd,nf in ((lh,1,side[0]),(rh,-1,side[1])):   # the hand falls on its place of the picture; n: arm towards the camera, f: away from it
        S=c+A@np.array([1.5*sd,.5,0]); w=nz(at(px,1)); b=w@S; k=b*b-S@S+1.25**2; arm.append(nz(w*(b+(-1 if nf=='n' else 1)*np.sqrt(max(k,0)))-S))
    return ((360+c[0]/-c[2]*F,179-c[1]/-c[2]*F),-c[2],u,f,arm[0],arm[1],ll,rl)
def fr(u,f): u=nz(u); f=np.array(f,float); f=nz(f-u*(u@f)); return np.stack([np.cross(u,f),u,f],1)
def aim(a,b):
    a,b=nz(a),nz(b); v=np.cross(a,b); c=a@b; K=np.array([[0,-v[2],v[1]],[v[2],0,-v[0]],[-v[1],v[0],0]]); return np.diag([1.,-1,-1]) if c<-.999 else np.eye(3)+K+K@K/(1+c)
from scipy.spatial.transform import Slerp
DN=np.array((0,-1,0.))
MAIN[(473,541)]={n:ground_pose(*v) for n,v in SOL.items()}
for (a,b),K in MAIN.items():
    for k in [k for k in (a-1,b+1) if k in T and k not in K]: K[k]=None
    ks=sorted(K); rows=[]
    for k in ks:
        if K[k] is None: p,R,_=T[k]; A=GL@R[0]; rows.append((p[0]/p[2],p[1]/p[2],p[2],A,[A@R[i]@DN for i in range(2,6)]))
        else:
            c,d,u,f,*lb=K[k]; rows.append(((c[0]-360)/F,(c[1]-179)/F,d,fr(u,f),[nz(v if v is not None else ((.1,-1,0),(-.1,-1,0))[i-2]) for i,v in enumerate(lb)]))
    f=Pch(ks,np.array([r[:3] for r in rows])); sl=Slerp(ks,Ro.from_matrix([r[3] for r in rows])); g=[Slerp(ks,Ro.from_matrix([r[3].T@r[3]@aim(DN,r[3].T@r[4][i]) for r in rows])) for i in range(4)]
    for n in range(a,b+1): u,v,d=f(n); A=sl(n).as_matrix(); T[n]=(np.array([u*d,v*d,d]),np.stack([GL@A,np.eye(3)]+[x(n).as_matrix() for x in g]),.25)
# bent forward but standing: the legs stay under him
for n in range(541,632):
    w=min(1,(n-540)/8); p,R,e=T[n]; R=R.copy(); A=GL@R[0]
    for i,s in ((4,.1),(5,-.1)): now=nz(A@R[i]@DN); R[i]=aim(DN,A.T@nz(now*(1-w)+np.array((s,-1,-.02))*w))
    T[n]=(p,R,e)
def keyed_rot(K): ks=sorted(K); f=Pch(ks,np.array([K[k] for k in ks],float)); return lambda n:eu(*f(np.clip(n,ks[0],ks[-1])))
def ypr(R): y,p,r=Ro.from_matrix(R).as_euler('YXZ',degrees=True); return p,y,r
# the fall: the camera tips down with him
a165=ypr(cw(165)); fall=keyed_rot({165:a165,166:(-26,a165[1],2),168:(-33,a165[1],12),170:(-38,a165[1],26),172:(-50,a165[1],38),174:(-62,a165[1],44),176:(-74,a165[1],48)})
capture(28,173,lambda n:cw(n) if n<=165 else fall(n))
a370=ypr(cw(370)); up=keyed_rot({355:(-88,a370[1],0),361:(-86,a370[1],0),363:(-80,a370[1],0),365:(-66,a370[1],0),366:(-56,a370[1],0),367:(-46,a370[1],0),368:(-37,a370[1],0),369:(-28,a370[1],0),370:a370})
capture(355,398,lambda n:up(n) if n<370 else cw(n))
near=lambda n:cw(n) if n in camR else Ro.from_matrix([cw(k) for k in (max(j for j in camR if j<n),min(j for j in camR if j>n))]).mean().as_matrix()
capture(471,631,lambda n:near(min(n,619)),sc=2.2)
_dy=Pch([490,494,497,505,515,526,532,541,552,562],[0,-1.4,-.95,-.5,-.25,-.35,-.5,-.4,-.2,0])   # flat on the ground: the camera is low too
for n in range(491,562): OUT[n][[1,8]]+=_dy(n)
# ---- keyed poses. angles in degrees (pitch x, yaw y, roll z); arm raised forward = negative pitch
BN=['T','H','LA','RA','LL','RL']
def keyed(K,a,b,place,cam):
    """K: {frame: {part: (x,y,z)}} completed from the previous key; place(n,R) -> torso place; cam(n) -> place, turn"""
    ks=sorted(K); cur={k:(0,0,0) for k in BN}; rows=[]
    for k in ks: cur={**cur,**K[k]}; rows.append([cur[q] for q in BN])
    f=Pch(ks,np.array(rows,float)) if len(ks)>1 else (lambda n:np.array(rows[0],float))
    for n in range(a,b+1): A=f(np.clip(n,ks[0],ks[-1])); R=np.array([eu(*A[i]) for i in range(6)]); C,Rc=cam(n); put(n,C,Rc,place(n,R,C,Rc),R)
def on_ray(C,Rc,u,v,d): return C+Rc@np.array([(u-360)/F*d,-(v-179)/F*d,-d])
def feet(x,z,up=lambda n:0): return lambda n,R,C,Rc:np.array([x,ground(x,z)-low(np.zeros(3),R)+up(n),z])
# 1-27: quiet, arms along the body
c2=(camC[2],cw(2)); keyed({1:dict(T=(0,0,0),H=(0,0,0),LA=(0,0,4),RA=(0,0,-4)),14:dict(T=(1.5,0,0),H=(2,0,0),LA=(1,0,5.5),RA=(1,0,-5.5)),27:dict(T=(0,0,0),H=(0,0,0),LA=(0,0,4),RA=(0,0,-4))},1,27,feet(0,0),lambda n:c2)
# 174-176: dive into the chest
q=OUT[173].copy(); Rq=Ro.from_quat(q[3:7]).as_matrix(); tq=q[7:10]+Ro.from_quat(q[10:14]).as_matrix()@np.array([.3,.25,.5])
for n,k in ((174,.35),(175,.66),(176,.9)): w=q.copy(); w[:3]=q[:3]*(1-k)+tq*k; w[3:7]=Ro.from_matrix(fall(n)).as_quat(); OUT[n]=w; SEEN[n]=True
for n in range(177,354): OUT[n]=OUT[176]; SEEN[n]=True
OUT[354]=OUT[355]; SEEN[354]=True; z=OUT[355]; OUT[354][:3]=z[:3]*.45+.55*(z[7:10]+Ro.from_quat(z[10:14]).as_matrix()@np.array([0,1.2,.8]))
# 400-467: leaps into the air turning over, freezes, black shape, bends down
cs=np.array([camC[n] for n in range(400,468) if n in camC]); cn=[n for n in range(400,468) if n in camC]; cs=smooth(cs,2.5); cr=smooth_rot(np.array([cw(n) for n in cn]),2.5); wide=lambda n:(cs[int(np.argmin(np.abs(np.array(cn)-n)))],cr[int(np.argmin(np.abs(np.array(cn)-n)))])
UV=Pch([400,401,402,404,407,412,420,430,451,455,459,463,467],np.array([(378,262,19),(376,238,21),(376,222,23),(372,206,25),(374,205,27),(375,206,29),(372,212,30),(368,212,31.5),(368,213,32.5),(370,222,32.5),(366,226,32.5),(366,232,32.5),(366,240,32.5)],float))
air=lambda n,R,C,Rc:on_ray(C,Rc,*UV(n))
keyed({400:dict(T=(-165,10,0),H=(20,0,0),LA=(-160,0,10),RA=(-175,0,-10),LL=(-60,0,10),RL=(-20,0,-10)),402:dict(T=(-250,20,20),LA=(-80,0,30),RA=(-90,0,-30),LL=(-80,0,25),RL=(-70,0,-25)),406:dict(T=(-400,25,30),LA=(-60,0,40),RA=(-70,0,-40),LL=(-90,0,15),RL=(-80,0,-15)),411:dict(T=(-560,20,-10),LA=(-120,0,35),RA=(-60,0,-40)),415:dict(T=(-700,20,-30),H=(10,0,-5),LA=(-40,0,55),RA=(-20,0,-70),LL=(-75,0,8),RL=(-35,0,-12)),
 425:dict(T=(-698,18,-30),RA=(-10,0,-62)),449:dict(T=(-699,18,-30)),451:dict(T=(-688,10,-28),RA=(-50,0,-120)),454:dict(T=(-668,-20,-38),H=(25,0,0),LA=(-70,0,20),RA=(-80,0,-20),LL=(-60,0,5),RL=(-60,0,-5)),458:dict(T=(-672,0,-10),LA=(-110,0,10),RA=(-110,0,-10),LL=(-85,0,8),RL=(-85,0,-8)),463:dict(T=(-650,10,15),H=(30,0,0),LA=(-60,0,60),RA=(-60,0,-60)),467:dict(T=(-645,0,0),LA=(-20,0,85),RA=(-20,0,-85),LL=(-60,0,15),RL=(-60,0,-15))},400,467,air,wide)
# 468-470: seen from below, he drops past the camera
C0=OUT[471][:3].copy(); R0=[Ro.from_quat(OUT[471][a:a+4]).as_matrix() for a in (10,14,18,22,26,30)]
for n,u,v,d,up_,R in ((468,412,160,13.5,37,None),(469,378,2,6.2,0,R0),(470,352,10,6.4,0,R0)):
    Rc=cw(max(n,469)); Rc=Rc@eu(up_,0,0); A=Rc@eu(62,10,8)
    put(n,C0,Rc,on_ray(C0,Rc,u,v,d),np.array(R if R is not None else [A,eu(20,0,0),eu(-60,0,50),eu(-60,0,-50),eu(-95,0,10),eu(-95,0,-10)])); SEEN[n]=True
for n in range(632,641): OUT[n]=OUT[631].copy(); SEEN[n]=True   # hidden by the white flash
# ---- last set: he stands near the big trunk
base=np.median([ypr(cw(n)) for n in range(778,868)],0); new=np.array(M['c800']['ypr'])[[1,0,2]]; C8=np.array(M['c800']['c']); R8=eu(*new); X1=on_ray(C8,R8,361,302,15.4); x1,z1=X1[0],X1[2]
dy=ground(x1,z1)-X1[1]; C8=C8+[0,dy,0]; yaws=np.array([np.array(ypr(cw(n)))-base+new if n in camR else (np.nan,)*3 for n in range(868,N+1)]); ok=~np.isnan(yaws[:,0]); yaws=np.array([np.interp(np.arange(len(yaws)),np.where(ok)[0],yaws[ok,i]) for i in range(3)]).T; yaws=smooth(median_filter(yaws,size=(5,1),mode='nearest'),1.2)
def last(n):
    if n<868: return C8,R8
    k=min(1,(n-868)/3); a=np.array(ypr(R8))*(1-k)+yaws[n-868]*k; return C8,eu(*a)
face=np.degrees(np.arctan2(C8[0]-x1,C8[2]-z1)); print('last set: he stands at',X1.round(1),'turned',face.round(1))
for n,d in ((395,.25),(396,.8),(397,1.5),(398,1.9)): OUT[n,8]-=d   # his hand stays on the ground until the cut
# 399: already the wide shot, he is about to leave the ground
OUT[399]=OUT[400]; SEEN[399]=True; OUT[399,7:10]=OUT[400,:3]+Ro.from_quat(OUT[400,3:7]).as_matrix()@np.array([(385-360)/F,-(316-179)/F,-1])*18.
breath={}
for i,n in enumerate(range(640,869,18)): s=(-1)**i; hi=np.clip((n-800)/25,0,1); breath[n]=dict(T=(-2+1.5*s,face,0),H=(2-2*s,0,2*s),LA=(-25+22*hi+3*s,0,58-34*hi+3*s),RA=(-25+22*hi+3*s,0,-58+34*hi-3*s),LL=(0,0,5),RL=(0,0,-5))
keyed(breath,641,867,feet(x1,z1),last)
# 657-691: close on the laugh. head place read on the pictures
Rg=eu(7,face,0); HD=np.array([(657,381,218),(660,402,250),(663,410,235),(666,421,203),(669,407,185),(672,402,178),(675,402,152),(678,414,159),(681,419,159),(684,410,164),(687,414,157),(690,402,164),(692,400,166)],float); hp=Pch(HD[:,0],HD[:,1:]); Cg=np.array([x1,ground(x1,z1)+2.9,z1])+Rg@np.array([0,0,5.6]); 
G={657:dict(T=(8,face-38,2),H=(0,4,-6),LA=(-14,0,80),RA=(8,0,-52),LL=(0,0,6),RL=(0,0,-6)),661:dict(T=(11,face-40,3),H=(-4,6,-3),LA=(-12,0,80)),666:dict(T=(3,face-36,1),H=(0,2,4),LA=(-16,0,74),RA=(4,0,-50)),674:dict(T=(-5,face-31,-1),H=(-6,2,-4),LA=(-18,0,66),RA=(-4,0,-46)),
 680:dict(T=(-2,face-34,1),H=(-2,0,4),LA=(-20,0,71)),686:dict(T=(-7,face-27,-2),H=(-7,2,-4),LA=(-24,0,64),RA=(-10,0,-50)),691:dict(T=(-4,face-29,0),H=(-4,2,3),LA=(-22,0,67))}
def laugh(n,R,C,Rc): u,v=hp(n); h=on_ray(C,Rc,u,v,5.1); return h-R[0]@(np.array([0,1,0])+R[1]@np.array([0,.75,0]))
keyed(G,657,691,laugh,lambda n:(Cg,Rg))
# 868-956: runs on the spot to one side, turns, runs to the other side, stops in profile
def run(n,side,ph,lift=1.):
    """side -1 = towards the left of the picture; ph: +1 near arm forward, -1 near arm back, 0 passing"""
    near,far=('LA','RA') if side<0 else ('RA','LA'); nl,fl=('LL','RL') if side<0 else ('RL','LL'); s=-side; z=1 if near=='LA' else -1
    return {'T':(-16-4*abs(ph),face+side*(62 if abs(ph)>.3 else 76),0),'H':(6,-side*26,0),near:(-22-108*ph if ph>0 else -22-88*ph*1.0,0,z*(10+14*abs(ph))),far:(-22+88*ph if ph>0 else -22+108*ph,0,-z*(10+14*abs(ph))),nl:(-8+66*ph if ph>0 else -8+52*ph,0,z*4),fl:(-8-52*ph if ph>0 else -8-66*ph,0,-z*4)}
K={866:breath[max(breath)],870:run(0,-1,-.9),873:run(0,-1,-1),875:run(0,-1,-.7),878:run(0,-1,0),881:run(0,-1,.85),884:run(0,-1,1),888:run(0,-1,.9),891:run(0,-1,.1),893:run(0,-1,-.6),895:run(0,-1,-.85),898:run(0,1,.45),900:run(0,1,1),902:run(0,1,.8),905:run(0,1,0),908:run(0,1,-.85),911:run(0,1,-1),914:run(0,1,-.9),917:run(0,1,-.1),920:run(0,1,.85),922:run(0,1,1),924:run(0,1,.6),926:run(0,1,.05),931:{**run(0,1,0),'T':(-9,face+84,0),'RA':(4,0,-6),'LA':(-20,0,8),'LL':(-4,0,3),'RL':(2,0,-3)},941:{**run(0,1,0),'T':(-11,face+86,0),'RA':(0,0,-6),'LA':(-24,0,8),'LL':(-4,0,3),'RL':(2,0,-3)},948:{**run(0,1,0),'T':(-9,face+80,0),'RA':(10,0,-7),'LA':(-30,0,8),'LL':(-8,0,3),'RL':(6,0,-3)},953:run(0,1,-.5),956:run(0,1,-.55)}
hop=Pch([860,868,872,878,884,891,895,898,900,904,911,917,922,926,956],[0,0,.75,0,.85,0,.55,.15,.8,0,.85,0,.85,0,0]); keyed(K,868,N,feet(x1,z1,lambda n:float(hop(n))),last)
# arms crossed before the face: the shoulders slide forward (torso frame: left arm x y z, right arm x y z)
OFS=Pch([612,615,617,620,626,630,632],np.array([(0,)*6,(0,.5,.3,-.1,.5,.5),(-.05,.75,.45,-.15,.95,.7),(.1,.95,.6,-.2,1,.72),(.1,.9,.6,-.1,.9,.7),(-.1,.3,.3,.1,.3,.4),(0,)*6],float))
M_=np.hstack([OUT[1:],np.array([OFS(n) if 612<=n<=632 else (0,)*6 for n in range(1,N+1)])]); miss=np.where(~SEEN[1:])[0]+1; print('missing',miss.tolist())
for k in (3,10,14,18,22,26,30):   # same sign for neighbouring turns
    for n in range(1,N):
        if (M_[n,k:k+4]@M_[n-1,k:k+4])<0: M_[n,k:k+4]*=-1
for a,b in ((68,72),):   # the capture took his back for his front between a and b: straight from one to the other
    for n in range(a+1,b):
        t=(n-a)/(b-a); M_[n-1,7:34]=M_[a-1,7:34]*(1-t)+M_[b-1,7:34]*t
        for k in (10,14,18,22,26,30): M_[n-1,k:k+4]/=np.linalg.norm(M_[n-1,k:k+4])
json.dump(dict(ips=29,x1=[x1,ground(x1,z1),z1],face=float(face),m=np.round(M_,4).tolist()),open(HERE/'mouvement.json','w'),separators=(',',':')); print((HERE/'mouvement.json').stat().st_size//1024,'KB')
