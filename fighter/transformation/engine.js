// Rendering engine of the transformation: rigged Fighter, storm set, steam, inks and post-processing. Everything is a pure function of time.
import * as THREE from 'three';
import {GLTFLoader} from 'three/addons/loaders/GLTFLoader.js';
import {RoomEnvironment} from 'three/addons/environments/RoomEnvironment.js';
export {THREE};
export const V=(x=0,y=0,z=0)=>new THREE.Vector3(x,y,z),cl=(x,a=0,b=1)=>Math.min(b,Math.max(a,x)),mix=(a,b,k)=>a+(b-a)*k;
export const ss=(a,b,x)=>{x=cl((x-a)/(b-a));return x*x*(3-2*x)},hash=n=>{const s=Math.sin(n*127.1+11.7)*43758.5453;return s-Math.floor(s)};
export const hit=(t,L,d=.18)=>L.reduce((m,h)=>t>=h?Math.max(m,Math.exp(-(t-h)/d)):m,0);          // 1 on the beat, then decays
export const steps=(t,L,w=.12)=>L.reduce((s,h)=>s+back(cl((t-h)/w)),0)/L.length;                    // staircase that climbs one step per beat
export const back=x=>x<=0?0:x>=1?1:1+2.2*(x-1)**3+1.2*(x-1)**2;
export const wob=(t,f=1,s=0)=>Math.sin(t*f*6.283+s)*.6+Math.sin(t*f*10.17+s*2.1)*.4;
const C=h=>new THREE.Color(h);

export const W=+(new URLSearchParams(location.search).get('w')||1280),H=Math.round(W*9/16);
const r=new THREE.WebGLRenderer({antialias:false,preserveDrawingBuffer:true});r.setPixelRatio(1);r.setSize(W,H,false);r.autoClear=false;r.shadowMap.enabled=true;r.shadowMap.type=THREE.PCFSoftShadowMap;document.body.append(r.domElement);
const hf={type:THREE.HalfFloatType,minFilter:THREE.LinearFilter,magFilter:THREE.LinearFilter};
const rtA=new THREE.WebGLRenderTarget(W,H,{...hf,samples:4,depthTexture:new THREE.DepthTexture(W,H,THREE.UnsignedIntType)}),rtB=new THREE.WebGLRenderTarget(W,H,{...hf,depthBuffer:false}),rb=[0,1].map(()=>new THREE.WebGLRenderTarget(W>>2,H>>2,{...hf,depthBuffer:false}));
export const sc=new THREE.Scene(),over=new THREE.Scene(),cam=new THREE.PerspectiveCamera(30,16/9,.08,220);
sc.environment=new THREE.PMREMGenerator(r).fromScene(new RoomEnvironment(),.06).texture;sc.environmentIntensity=.42;
export const key=new THREE.DirectionalLight('#fff3e6',2.6),rim=new THREE.DirectionalLight('#dfeaff',2.2);key.castShadow=true;key.shadow.mapSize.set(2048,2048);key.shadow.bias=-.0006;key.shadow.normalBias=.022;Object.assign(key.shadow.camera,{left:-4,right:4,top:4,bottom:-4,near:1,far:30});sc.add(key,key.target,rim,rim.target);

const NOISE=`float h2(vec2 p){p=fract(p*vec2(123.34,456.21));p+=dot(p,p+45.32);return fract(p.x*p.y);}
float vn(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);return mix(mix(h2(i),h2(i+vec2(1,0)),f.x),mix(h2(i+vec2(0,1)),h2(i+vec2(1,1)),f.x),f.y);}
float fbm(vec2 p){float a=.5,s=0.;for(int i=0;i<4;i++){s+=a*vn(p);p=p*2.03+vec2(17.1,9.2);a*=.5;}return s/.9375;}
`;
const T0={value:0};
// ---------------------------------------------------------------- set: sky, ground, rocks, clouds
export const sky={uT:T0,uA:{value:C('#34506f')},uB:{value:C('#7f99b3')},uC:{value:C('#22384f')},uRain:{value:.5},uInv:{value:new THREE.Matrix4()},uDrift:{value:0}};
const fsq=(uniforms,fragmentShader,o={})=>{const m=new THREE.Mesh(new THREE.PlaneGeometry(2,2),new THREE.ShaderMaterial({uniforms,depthTest:false,depthWrite:false,...o,vertexShader:'varying vec2 v;void main(){v=uv;gl_Position=vec4(position.xy,.99999,1.);}',fragmentShader}));m.frustumCulled=false;return m};
const skyM=fsq(sky,NOISE+`varying vec2 v;uniform float uT,uRain,uDrift;uniform vec3 uA,uB,uC;uniform mat4 uInv;void main(){vec4 q=uInv*vec4(v*2.-1.,1.,1.);vec3 d=normalize(q.xyz/q.w-cameraPosition);
vec2 p=vec2(atan(d.x,-d.z)*2.2+uDrift,d.y*3.4);float n=fbm(p*vec2(1.1,2.6)+vec2(uT*.03,0.)),m=fbm(p*vec2(2.3,5.)-vec2(uT*.05,3.));
vec3 c=mix(uA,uB,smoothstep(.38,.72,n));c=mix(c,uC,smoothstep(.50,.78,m)*.8);
vec2 s=vec2(v.x*130.+v.y*6.,v.y*2.2+uT*4.2);float k=h2(vec2(floor(s.x),7.));float l=smoothstep(.5,.0,abs(fract(s.x)-.5)*3.)*step(.62,k)*smoothstep(.55,.9,fract(s.y*(.5+k*.5)+k*13.));c+=l*uRain*vec3(.22,.27,.33);gl_FragColor=vec4(c,1.);}`);skyM.renderOrder=-10;sc.add(skyM);
export const gnd={uT:T0,uSh:{value:new THREE.Vector4(0,0,1.4,0)},uS2:{value:new THREE.Vector4(0,0,1,0)},uCam:{value:0}};
export const ground=new THREE.Mesh(new THREE.PlaneGeometry(320,320),new THREE.ShaderMaterial({uniforms:gnd,vertexShader:'varying vec3 w;void main(){w=(modelMatrix*vec4(position,1.)).xyz;gl_Position=projectionMatrix*viewMatrix*vec4(w,1.);}',
fragmentShader:NOISE+`varying vec3 w;uniform vec4 uSh,uS2;void main(){vec2 p=w.xz;float d=length(w-cameraPosition),n=fbm(p*vec2(.35,1.1)),m=fbm(p*vec2(1.6,5.)+9.),g=fbm(p*vec2(7.,19.));
vec3 c=mix(vec3(.60,.205,.055),vec3(.80,.36,.115),smoothstep(.3,.7,n));c=mix(c,vec3(.36,.105,.035),smoothstep(.56,.78,m)*.75);c*=.86+.28*g;c=mix(c,vec3(.10,.03,.015),smoothstep(.70,.80,fbm(p*vec2(.9,1.4)+31.))*smoothstep(14.,4.,d)*.7);
float s=length((p-uSh.xy)/vec2(uSh.z,uSh.z*.72));c*=1.-uSh.w*smoothstep(1.,.55,s);s=length((p-uS2.xy)/vec2(uS2.z,uS2.z*.72));c*=1.-uS2.w*smoothstep(1.,.55,s);c=mix(c,vec3(.62,.42,.33),smoothstep(18.,110.,d)*.55);gl_FragColor=vec4(c,1.);}`}));ground.rotation.x=-Math.PI/2;sc.add(ground);
const toonV=`varying vec3 n,w,o;varying float vk;uniform float uT,uWob;void main(){vec4 q=instanceMatrix*vec4(position,1.);vk=fract(float(gl_InstanceID)*.618);o=position;w=(modelMatrix*q).xyz;n=normalize(mat3(modelMatrix)*mat3(instanceMatrix)*normal);gl_Position=projectionMatrix*viewMatrix*vec4(w,1.);}`;
const place=(geo,mat,L)=>{const m=new THREE.InstancedMesh(geo,mat,L.length),d=new THREE.Object3D();L.forEach((e,i)=>{d.position.set(...e.p);d.rotation.set(...(e.r||[0,0,0]));d.scale.set(...e.s);d.updateMatrix();m.setMatrixAt(i,d.matrix)});m.frustumCulled=false;return m};
export const rockU={uT:T0,uWob:{value:0}};
{const g=new THREE.IcosahedronGeometry(1,1),p=g.attributes.position;for(let i=0;i<p.count;i++){const k=Math.round(p.getX(i)*97+p.getY(i)*57+p.getZ(i)*31),s=.78+.42*hash(k);p.setXYZ(i,p.getX(i)*s,p.getY(i)*s*1.1,p.getZ(i)*s)}g.computeVertexNormals();
const L=[[-9.5,-3,1.5],[-7.6,-1.2,.6],[-11,-2.5,1.1],[8.6,-2.6,1.4],[10.8,-1.5,2.0],[6.9,-3.4,.7],[5.6,1.4,.28],[-5.4,1.2,.3],[-13,-7,2.2],[14,-8,2.6],[-4.2,-9,.8],[5,-12,1.1],[0.8,6.2,.22],[-2.2,5.6,.3],[3.1,-5,.45]];for(let i=0;i<34;i++){const a=3.0+hash(i)*3.4,R=16+hash(i+50)*34;L.push([Math.cos(a)*R,Math.sin(a)*R,.8+hash(i+9)*2.4])}
var rocks=place(g,new THREE.ShaderMaterial({uniforms:rockU,vertexShader:toonV,fragmentShader:NOISE+`varying vec3 n,w,o;varying float vk;void main(){float l=dot(normalize(n),normalize(vec3(-.45,.75,.45)));vec3 c=mix(vec3(.075,.165,.275),vec3(.24,.42,.58),smoothstep(-.05,.12,l));c=mix(c,vec3(.52,.70,.82),smoothstep(.62,.72,l));float h=vn(o.xy*vec2(3.,16.)+vk*9.)*vn(o.zy*vec2(2.,9.));c*=1.-.45*smoothstep(.42,.60,h);c=mix(c,vec3(.45,.55,.66),smoothstep(20.,90.,length(w-cameraPosition))*.6);gl_FragColor=vec4(c,1.);}`}),L.map(([x,z,s],i)=>({p:[x,s*.35,z],r:[hash(i)*3,hash(i+3)*6,hash(i+7)*3],s:[s*1.1,s*1.25,s]})));sc.add(rocks)}
export const cloudU={uT:T0,uWob:{value:0},uL:{value:C('#c9c4b6')},uD:{value:C('#8d877b')},uF:{value:C('#6f879e')}};
const cloudMat=new THREE.ShaderMaterial({uniforms:cloudU,vertexShader:toonV.replace('varying vec3 n','varying vec3 vn_;varying vec3 n').replace('vec4 q=','vec3 b=position;float bb=sin(b.x*5.+float(gl_InstanceID))*sin(b.y*6.+uT*.25)*sin(b.z*5.5+1.7)+.5*sin(b.x*9.+uT*.2)*sin(b.y*10.+float(gl_InstanceID))*sin(b.z*9.);vec4 q=').replace('vec4(position,1.)','vec4(position*(1.+.13*bb),1.)').replace('varying vec3 vn_;',''),
fragmentShader:NOISE+`varying vec3 n,w,o;varying float vk;uniform vec3 uL,uD,uF;void main(){vec3 N=normalize(n);float l=dot(N,normalize(vec3(-.5,.72,.42)))+.42*(vn(o.xy*2.6+vk*40.)+vn(o.yz*5.2+vk*20.)*.5-.75);vec3 c=mix(uD,uL,smoothstep(-.02,.03,l));c=mix(c,uD*.72,smoothstep(-.40,-.50,l)*.7);c=mix(c,uL*1.13,smoothstep(.70,.74,l)*.6);c=mix(c,uF,smoothstep(25.,120.,length(w-cameraPosition))*.55);gl_FragColor=vec4(c,1.);}`});
{const L=[];let s=1;const puff=(x,y,z,R,n)=>{for(let i=0;i<n;i++){const a=hash(s++)*6.28,b=Math.sqrt(hash(s++)),q=R*(.16+.36*hash(s++)**1.6);L.push({p:[x+Math.cos(a)*R*b*1.2,y+(hash(s++)-.30)*R*1.15*(1.15-b*.7),z+Math.sin(a)*R*b*.6],r:[i,i*1.7,i*.6],s:[q,q*.95,q]})}};
for(let i=0;i<15;i++){const a=-2.75+i*.355;puff(Math.sin(a)*(30+7*hash(i+70)),2.5+hash(i+20)*3,-Math.cos(a)*(30+7*hash(i+70)),7.0,30)}                 // ring along the horizon
for(let i=0;i<9;i++){const a=-2.4+i*.6;puff(Math.sin(a)*42,20+hash(i+31)*9,-Math.cos(a)*42,8.5,24)}                                                             // hanging bank above
puff(-17,1.2,-4,4.2,20);puff(18,1.2,-3,4.2,20);
var clouds=place(new THREE.IcosahedronGeometry(1,3),cloudMat,L);sc.add(clouds);
const PI2=i=>3.35+hash(i+400)*2.72,D=[];for(let i=0;i<60;i++){const a=PI2(i),R=12+hash(i+500)*18,q=.08+.24*hash(i+600)**2;D.push({p:[Math.cos(a)*R,1+hash(i+700)*13,Math.sin(a)*R],r:[i,i*2,i*3],s:[q,q*1.3,q]})}
const cg=new THREE.IcosahedronGeometry(1,0);var debris=place(cg,cloudMat,D);sc.add(debris)}
const PUFF=48,puffM=new THREE.InstancedMesh(new THREE.IcosahedronGeometry(1,3),cloudMat.clone(),PUFF);puffM.frustumCulled=false;puffM.material.uniforms={uT:T0,uWob:{value:0},uL:{value:C('#e8cfb2')},uD:{value:C('#b98a62')},uF:{value:C('#c79f7c')}};sc.add(puffM);let puffN=0;const pm=new THREE.Matrix4();
export const puff=(x,y,z,s)=>{if(puffN<PUFF&&s>.004)puffM.setMatrixAt(puffN++,pm.makeScale(s*1.1,s*.92,s).setPosition(x,y,z))};
export const set={ground,rocks,clouds,debris};

// ---------------------------------------------------------------- the Fighter
export const F={uRim:{value:C(0)},uRimW:{value:.55},uSil:{value:0},uSilC:{value:C('#16283f')},uCel:{value:.8},uArmL:{value:2},uArmR:{value:2},uLeg:{value:2},uFace:{value:1},uMark:{value:1},uGlow:{value:0},uShut:{value:0},uEye:{value:0},uBase:{value:null},uOrd:{value:null},uT:T0};
const HEAD='uniform vec3 uRim,uSilC;uniform float uRimW,uSil,uCel,uArmL,uArmR,uLeg,uFace,uMark,uGlow,uShut,uEye,uT;uniform sampler2D uBase,uOrd;float gE=0.;vec3 gA=vec3(0.);\n';
const LIMB=u=>`{float k=${u};float L=dot(diffuseColor.rgb,vec3(.33));vec3 sk=vec3(.80,.47,.285);float st=smoothstep(.60,.74,sin(vMapUv.x*34.+sin(vMapUv.y*9.)*1.6)*.5+.5);vec3 bk=mix(vec3(.018,.019,.025),vec3(.040,.044,.055),st*.0+.3);vec3 b=mix(sk,bk,clamp(k,0.,1.));diffuseColor.rgb=mix(b,pow(diffuseColor.rgb,vec3(1.22))*1.02,clamp(k-1.,0.,1.));}`;
const CODE={armL:LIMB('uArmL'),armR:LIMB('uArmR'),leg:LIMB('uLeg'),
head:`{vec3 b=texture2D(uBase,vMapUv).rgb;float n=clamp(uFace*1.4-.4*fract(sin(dot(floor(vMapUv*90.),vec2(12.9,78.2)))*43758.5),0.,1.);diffuseColor.rgb=mix(b,diffuseColor.rgb,n);float L=dot(diffuseColor.rgb,vec3(.33));diffuseColor.rgb=mix(diffuseColor.rgb,vec3(.66,.35,.20),uShut*(1.-smoothstep(.06,.24,L)));}`,
eye:`{vec2 e=(vec2(vMapUv.x,1.-vMapUv.y)-.5)/.49*vec2(.1,.08)+vec2(.117,4.641);float c=4.6205+.30*(e.x-.05)-.0045*sin(clamp((e.x-.045)/.135,0.,1.)*3.1416);float ln=smoothstep(.0092,.0055,abs(e.y-c-.004));float f=smoothstep(.011,.0,abs(e.y-c-.013))*.4;vec3 s=mix(vec3(.80,.47,.285),vec3(.42,.17,.09),f);s=mix(s,vec3(.02,.006,.006),ln);diffuseColor.rgb=mix(diffuseColor.rgb,s,uShut);gE=uEye*(1.-uShut);}`,
marks:`{vec4 q=texture2D(uOrd,vec2(vMapUv.x,1.-vMapUv.y));float sc=step(q.b,.0012);float on=step(q.g,uMark);diffuseColor.a*=max(sc,on);float ed=smoothstep(.10,.0,uMark-q.g)*step(uMark,.999)*(1.-sc);gA=vec3(1.,.55,.62)*(ed*2.0+uGlow*(1.-sc)*1.6);}`,smoke:'',none:''};
// Boundman limbs: cel highlight cut in three steps (crimson, pink, white) and a crimson edge
const GLOSS=u=>`{float g=clamp(${u}-1.,0.,1.);vec3 vn=normalize(normal),vd=normalize(vViewPosition);float s=0.;\n#if NUM_DIR_LIGHTS>0\ns=dot(vn,normalize(directionalLights[0].direction+vd));\n#endif\nvec3 o=outgoingLight;o=mix(o,vec3(.60,.012,.050),smoothstep(.60,.66,fv)*.85);o=mix(o,vec3(.62,.012,.052),smoothstep(.925,.932,s));o=mix(o,vec3(1.,.42,.52),smoothstep(.957,.962,s));o=mix(o,vec3(1.12),smoothstep(.970,.975,s));o=mix(o,vec3(1.,.50,.58),smoothstep(.86,.90,fv)*.8);outgoingLight=mix(outgoingLight,o,g);}`;
const STEAM=`{float e=smoothstep(.15,.95,fv);float l=dot(diffuseColor.rgb,vec3(.33));outgoingLight=mix(vec3(.80,.86,1.0),vec3(1.26,1.28,1.32),smoothstep(.72,.93,l));outgoingLight=mix(outgoingLight,vec3(1.45,1.47,1.55),e);}`;const GL={armL:GLOSS('uArmL'),armR:GLOSS('uArmR'),leg:GLOSS('uLeg'),smoke:STEAM};
const NL='float dotNL = saturate( dot( geometryNormal, directLight.direction ) );';
function patch(m,k){m.onBeforeCompile=s=>{Object.assign(s.uniforms,F);const L=THREE.ShaderChunk.lights_physical_pars_fragment;if(!L.includes(NL))throw new Error('light chunk changed');
 s.fragmentShader=s.fragmentShader.replace('#include <common>','#include <common>\n'+HEAD).replace('#include <lights_physical_pars_fragment>',L.replace(NL,'float nl0=dot(geometryNormal,directLight.direction);float dotNL=mix(saturate(nl0),smoothstep(-.02,.20,nl0)*.86,uCel);'))
 .replace('#include <map_fragment>','#include <map_fragment>\n'+CODE[k])
 .replace('#include <opaque_fragment>',`float fv=1.-saturate(dot(normalize(normal),normalize(vViewPosition)));${GL[k]||''}outgoingLight+=gA;outgoingLight=mix(outgoingLight,uSilC*(.75+.9*pow(fv,2.)),uSil);outgoingLight+=uRim*${k==='none'?'.45':'1.'}*smoothstep(1.-uRimW,1.,fv)*(.35+.65*smoothstep(1.-uRimW*.55,1.-uRimW*.35,fv));outgoingLight=mix(outgoingLight,vec3(1.9,2.0,2.15),gE);outgoingLight=(outgoingLight.r+outgoingLight.g+outgoingLight.b<60.)?clamp(outgoingLight,vec3(0.),vec3(1.7)):vec3(.02);\n#include <opaque_fragment>${k==='smoke'?'\n gl_FragColor.a=.5;':''}`)};m.customProgramCacheKey=()=>'f_'+k}
export let part={};let J={},ORDER=[];const RIG=[];
// two bodies share the scene: 0 = before the transformation, 1 = Boundman
export function use(i){if(!RIG[i])return;for(const g of RIG)g.root.visible=g===RIG[i];({J,ORDER,part}=RIG[i])}
const tv=V(),tq=new THREE.Quaternion(),te=new THREE.Euler(),tm=new THREE.Matrix4(),tm2=new THREE.Matrix4();
export async function load(){
 const tl=new THREE.TextureLoader(),[g0,g1,base,ord]=await Promise.all([new GLTFLoader().loadAsync('assets/fighter_rig.glb'),new GLTFLoader().loadAsync('assets/fighter_boundman.glb'),tl.loadAsync('assets/headbase_color.jpg'),fetch('assets/marks.bin').then(q=>q.arrayBuffer())]);
 base.flipY=false;base.colorSpace=THREE.SRGBColorSpace;base.anisotropy=8;F.uBase.value=base;const o=new THREE.DataTexture(new Uint16Array(ord),1024,1024,THREE.RGBAFormat,THREE.HalfFloatType);o.minFilter=o.magFilter=THREE.LinearFilter;o.needsUpdate=true;F.uOrd.value=o;markU.uM.value=o;
 for(const g of[g0,g1])add(g);use(0);return part}
function add(g){J={};ORDER=[];part={};RIG.push({J,ORDER,part,root:g.scene});
 g.scene.updateMatrixWorld(true);const B=[];g.scene.traverse(b=>{if(b.isBone&&!J[b.name]){B.push(b)}});
 g.scene.traverse(q=>{if(q.isSkinnedMesh){part[q.name]=q}});
 // several skins may share the same bone nodes; the rest pose is read once per name
 for(const b of B){const j=J[b.name]??={name:b.name,nodes:[],p:V().setFromMatrixPosition(b.matrixWorld).divideScalar(.35),r:b.matrixWorld.clone(),par:b.parent?.isBone?b.parent.name:null,c:[]};j.nodes.push(b);if(j.nodes.length===1)ORDER.push(j)}
 for(const j of ORDER)if(j.par)J[j.par].c.push(j.name);
 const M=n=>V(n.x,n.y,n.z);for(const j of ORDER){const k=j.name.replace(/(\d)_/,(m,d)=>`${+d+1}_`),y=V().setFromMatrixColumn(j.r,1).normalize();j.d=y;j.T=new THREE.Quaternion();j.w=V();j.cr=[1,1];j.ln=1;j.m=new THREE.Matrix4()}
 for(const s of['L','R']){const x=s==='L'?1:-1,hd=J['hand_'+s].d,hb=V(x,.10,-.05);hb.addScaledVector(hd,-hb.dot(hd)).normalize();J['hand_'+s].hb=hb;J['hand_'+s].curl=V().crossVectors(hd,hb.clone().negate()).normalize();J['hand_'+s].hf=V(0,0,1).addScaledVector(hd,-hd.z).normalize()}
 const roots=g.scene;roots.traverse(q=>{q.matrixAutoUpdate=false;q.matrixWorldAutoUpdate=false;if(!q.isMesh)return;q.matrixWorld.identity();q.bindMatrix.identity();q.bindMatrixInverse.identity();q.bindMode='detached';q.frustumCulled=false;q.castShadow=q.receiveShadow=true;const m=q.material;for(const k of['map','normalMap'])if(m[k])m[k].anisotropy=4;if(m.sheen)m.sheen=0;m.envMapIntensity=1;
  const n=q.name,k=/Arm_Left/.test(n)?'armL':/Arm_Right/.test(n)?'armR':/Leg_/.test(n)?'leg':/^02_Head$/.test(n)?'head':/Eye_/.test(n)?'eye':/Markings/.test(n)?'marks':/Smoke/.test(n)?'smoke':'none';if(k==='marks'){m.transparent=false;m.alphaTest=.5;m.polygonOffset=true;m.polygonOffsetFactor=-2;m.polygonOffsetUnits=-2;q.castShadow=false}if(k.startsWith('arm')||k==='leg'){const c=q.material=m.clone();patch(c,k);c.envMapIntensity=.45;c.clearcoat=.5}else patch(m,k);if(k==='smoke')q.castShadow=false});
 sc.add(roots)}
export const vis=re=>{for(const n in part)part[n].visible=re.test(n)};
// P: {root:[x,y,z], ry, rx, rz, stand, lift, bones:{name:{d:[dir], e:[x,y,z], tw, c:[cx,cz]|c, l, at:[x,y,z], q:Euler}}}
const S4=new THREE.Matrix4();
function smat(j,out){const[d,c,l]=[j.d,j.cr,j.ln],a=[d.x,d.y,d.z],cc=[c[0],(c[0]+c[1])/2,c[1]],e=out.elements;out.identity();for(let i=0;i<3;i++)for(let k=0;k<3;k++){const cr=i===k?cc[i]:0;e[k*4+i]=cr*(1)-Math.sqrt(cc[i]*cc[k])*a[i]*a[k]+l*a[i]*a[k]}return out}
export const joint=n=>J[n].world;
export function pose(P){const B=P.bones||{},R=new THREE.Quaternion().setFromEuler(new THREE.Euler(P.rx||0,P.ry||0,P.rz||0,'YXZ'));
 for(const j of ORDER){const b=B[j.name]||{},p=j.par?J[j.par]:null;const c=b.c??1;j.cr=Array.isArray(c)?c:[c,c];j.ln=b.l??1;
  if(p){j.w.copy(j.p).sub(p.p).applyMatrix4(smat(p,S4)).applyQuaternion(p.T).add(p.w);j.T.copy(p.T)}else{j.w.copy(j.p);j.T.identity()}
  if(b.off)j.w.add(tv.set(...b.off));
  if(b.d){const f=j.d.clone().applyQuaternion(j.T),g=V(...b.d).normalize();j.T.premultiply(tq.setFromUnitVectors(f,g));if(b.tw)j.T.premultiply(tq.setFromAxisAngle(g,b.tw))}
  if(b.e)j.T.multiply(tq.setFromEuler(te.set(b.e[0],b.e[1],b.e[2],'YXZ')));if(b.ax)j.T.multiply(tq.setFromAxisAngle(b.ax,b.an));
  if(b.at){j.w.set(...b.at);j.T.setFromEuler(te.set(...b.q,'YXZ'));}}
 const root=V(...(P.root||[0,0,0]));if(P.stand!==false){let lo=1e9;for(const s of['L','R']){const f=J['foot_'+s],a=f.w.clone().applyQuaternion(R),tip=f.d.clone().multiplyScalar(.62).applyQuaternion(f.T).applyQuaternion(R).add(a);lo=Math.min(lo,a.y-.30,tip.y-.06)}root.y-=lo}
 const G=new THREE.Matrix4().compose(root,R,V(1,1,1)),K=tm2.makeScale(1/.35,1/.35,1/.35);P.G=G;
 for(const j of ORDER){j.m.compose(j.w,j.T,V(1,1,1)).multiply(smat(j,S4)).multiply(tm.makeTranslation(-j.p.x,-j.p.y,-j.p.z)).multiply(K).multiply(j.r);j.m.premultiply(G);j.world=j.w.clone().applyMatrix4(G);for(const n of j.nodes)n.matrixWorld.copy(j.m)}
 return root}
// hand shapes: k 0 = as sculpted, 1 = closed fist, -1 = fingers stretched wide
export function hand(B,s,k,sc=1){const h=J['hand_'+s],f=cl(k),o=cl(-k);const cu={index:[1.28,1.45,.80],middle:[1.24,1.42,.80],ring:[1.20,1.40,.78],pinky:[1.16,1.36,.76]},sp={index:.20,middle:.05,ring:-.12,pinky:-.30};(B['hand_'+s]??={}).c=sc;B['hand_'+s].l=sc;
 for(const n in cu)for(let i=0;i<3;i++){const a=cu[n][i]*f-[.10,.30,.24][i]*o,q=new THREE.Quaternion().setFromAxisAngle(h.curl,a);if(!i&&o)q.premultiply(tq.setFromAxisAngle(h.hb,(s==='L'?-1:1)*sp[n]*o*1.35));B[n+(i+1)+'_'+s]={qq:q,...axang(q),c:sc,l:sc}}
 const D=[[.62,-.72,.20],[.42,-.42,-.80],[.05,-.05,-1]];for(let i=0;i<3;i++){const j=J['thumb'+(i+1)+'_'+s],g=j.d.clone().lerp(V().addScaledVector(h.d,D[i][0]).addScaledVector(h.hb,D[i][1]).addScaledVector(h.hf,D[i][2]).normalize(),f).normalize(),Q=new THREE.Quaternion().setFromUnitVectors(j.d,g);j.Q=Q.clone();if(i)Q.premultiply(J['thumb'+i+'_'+s].Q.clone().invert());if(o&&i<2)Q.premultiply(tq.setFromAxisAngle(h.curl,-o*.24));B['thumb'+(i+1)+'_'+s]={...axang(Q),c:sc,l:sc}}return B}
const axang=q=>{const a=2*Math.acos(cl(q.w,-1,1)),s=Math.sqrt(1-q.w*q.w);return s<1e-4?{ax:V(1,0,0),an:0}:{ax:V(q.x/s,q.y/s,q.z/s),an:a}};
// body proportions: 0 = before the transformation, 1 = as modelled
export function build(B,k,o={}){const m=(n,a,l=1)=>{const b=B[n]??={},f=o[n]??1;b.c=(b.c??1)*mix(a,1,k)*f;b.l=(b.l??1)*mix(l,1,k)};const t=(n,x,z,l=1)=>{const b=B[n]??={},f=o[n]??1;b.c=[mix(x,1,k)*f,mix(z,1,k)*f];b.l=mix(l,1,k)};
 t('hips',.80,.84);t('spine',.66,.80);t('chest',.70,.74);t('neck',.70,.74);for(const s of['L','R']){m('upperarm_'+s,.56);m('forearm_'+s,.58);m('hand_'+s,.80,.86);m('thigh_'+s,.76);m('shin_'+s,.66);m('foot_'+s,.86,.92);for(const f of['index','middle','ring','pinky','thumb'])for(let i=1;i<4;i++)m(f+i+'_'+s,.76,.90)}return B}

// ---------------------------------------------------------------- giant inflated arm (before the final form)
export const bal={uT:T0,uA:{value:V()},uB:{value:V()},uR:{value:1},uE:{value:new THREE.Vector2(.2,.3)},uRim:{value:C(0)},uSk:{value:.8},uSh:{value:1}};
{const g=new THREE.PlaneGeometry(1,1,180,120);g.translate(.5,.5,0);var balloon=new THREE.Mesh(g,new THREE.ShaderMaterial({uniforms:bal,side:THREE.DoubleSide,vertexShader:`uniform vec3 uA,uB;uniform float uR,uT,uSk;uniform vec2 uE;varying vec3 n,w;varying vec2 q;
vec3 S(float u,float a){vec3 d=normalize(uB-uA),x=normalize(cross(d,vec3(.13,1.,.21))),y=cross(d,x);float bell=pow(max(sin(3.14159*pow(u,uSk)),0.),.72);float r=mix(uE.x,uE.y,u)+uR*bell;float f=sin(a*7.+sin(u*4.+a)*1.3+u*2.)+.6*sin(a*13.+u*5.);r*=1.+.050*f*(1.-.6*u)+.018*sin(uT*21.+u*9.+a*2.);vec3 b=vec3(0.,uR*.16*sin(3.14159*u),0.);return uA+(uB-uA)*u+b+(x*cos(a)+y*sin(a))*r;}
void main(){float u=uv.x,a=uv.y*6.2831853;vec3 p=S(u,a),pu=S(min(u+.01,1.),a)-S(max(u-.01,0.),a),pa=S(u,a+.03)-S(u,a-.03);n=normalize(cross(pa,pu));if(u<.004||u>.996)n=normalize(p-mix(uA,uB,.5));w=p;q=vec2(u,uv.y);gl_Position=projectionMatrix*viewMatrix*vec4(p,1.);}`,
fragmentShader:NOISE+`uniform vec3 uRim;uniform float uSh;varying vec3 n,w;varying vec2 q;void main(){vec3 N=normalize(n),v=normalize(cameraPosition-w);if(dot(N,v)<0.)N=-N;float l=dot(N,normalize(vec3(-.4,.8,.5)));vec3 c=mix(vec3(.013,.013,.019),vec3(.030,.032,.043),smoothstep(-.1,.02,l));
float a=q.y*17.+sin(q.x*3.2)*1.1+vn(vec2(q.y*40.,q.x*3.))*.7;float t=abs(fract(a)-.5)*2.;float wd=(.05+.26*q.x*(1.-q.x)*2.)*step(.35,h2(vec2(floor(a),3.)));float s=smoothstep(wd,wd-.05,t)*smoothstep(-.35,.25,l);c=mix(c,vec3(.115,.128,.158),s*uSh);c=mix(c,vec3(.17,.19,.23),smoothstep(.80,.84,l)*uSh);
float f=1.-abs(dot(N,v));c=mix(c,vec3(.16,.18,.22),smoothstep(.62,.70,f)*.8);c+=uRim*(smoothstep(.72,.98,f)+.25*smoothstep(.4,.9,f));gl_FragColor=vec4(c,1.);}`}));balloon.frustumCulled=false;balloon.visible=false;sc.add(balloon)}
export {balloon};

// ---------------------------------------------------------------- overlays: steam ribbons, steam veil, fire, ink markings
const dpt={value:rtA.depthTexture},nf={value:new THREE.Vector2()};
export const keep={value:new THREE.Vector4(0,0,0,.35)};const RIB=[];const ribMat=()=>new THREE.ShaderMaterial({transparent:true,depthTest:false,depthWrite:false,side:THREE.DoubleSide,uniforms:{uT:T0,uW:{value:.1},uP:{value:new THREE.Vector2(0,1)},u2:{value:0},uD:dpt,uNF:nf,uC:{value:C('#ffffff')},uO:{value:1},uSd:{value:0},uKeep:keep,uRes:{value:new THREE.Vector2(W,H)}},
vertexShader:`attribute vec3 aT;attribute vec2 aS;uniform float uW,u2,uT,uSd;uniform vec2 uP;varying vec2 v;varying float z,k;void main(){float t=aS.x;v=aS;vec3 p=position+u2*vec3(0.)+.05*vec3(sin(uT*2.1+t*5.+uSd),cos(uT*1.7+t*4.+uSd),0.)*mix(1.,.5,u2);vec4 c,d;if(u2>.5){c=vec4(p.x/1.7778,p.y,0.,1.);d=vec4((p+aT*.01).x/1.7778,(p+aT*.01).y,0.,1.);z=0.;}else{vec4 e=viewMatrix*vec4(p,1.);z=-e.z;c=projectionMatrix*e;d=projectionMatrix*viewMatrix*vec4(p+aT*.01,1.);}
vec2 a=(d.xy/d.w-c.xy/c.w)*vec2(1.7778,1.);a=length(a)>1e-6?normalize(a):vec2(1.,0.);float q=clamp((t-uP.x)/max(uP.y-uP.x,.001),0.,1.);k=step(uP.x,t)*step(t,uP.y);float w=uW*min(1.,(uP.y-uP.x)*1.5)*pow(max(sin(3.14159*pow(q,.80)),0.),1.45)*(.82+.18*sin(t*11.+uSd+uT*1.3));float s=u2>.5?1.:projectionMatrix[1][1]/c.w;vec2 o=vec2(-a.y,a.x)*w*s*aS.y*1.45;c.xy+=o*vec2(1./1.7778,1.)*c.w;gl_Position=c;}`,
fragmentShader:NOISE+`uniform sampler2D uD;uniform vec2 uNF,uRes;uniform vec4 uKeep;uniform vec3 uC;uniform float uT,uO,uSd,u2;varying vec2 v;varying float z,k;void main(){if(k<.5)discard;float s=abs(v.y)*1.45;float core=smoothstep(1.02,.90,s),gl=smoothstep(1.45,.8,s);if(u2<.5){float d=texture2D(uD,gl_FragCoord.xy/uRes).x;float zz=uNF.x*uNF.y/(uNF.y-d*(uNF.y-uNF.x));if(z>zz)discard;}
float n=fbm(vec2(v.x*7.-uT*1.4+uSd,v.y*1.4+uSd));vec3 c=mix(uC,uC*vec3(.80,.84,.92),smoothstep(.42,.66,n)*.75*(1.-smoothstep(.55,.95,s)));float a=max(core*.97,gl*gl*.42);vec2 sp=(gl_FragCoord.xy/uRes*2.-1.)*vec2(1.7778,1.);a*=mix(1.,smoothstep(uKeep.z,uKeep.z+uKeep.w,length(sp-uKeep.xy)),step(.001,uKeep.z));gl_FragColor=vec4(c*mix(.96,1.04,core),a*uO);}`});
for(let i=0;i<40;i++){const N=56,g=new THREE.BufferGeometry(),P=new Float32Array(N*6),T=new Float32Array(N*6),S=new Float32Array(N*4),I=[];for(let j=0;j<N;j++){S.set([j/(N-1),-1,j/(N-1),1],j*4);if(j<N-1){const a=j*2;I.push(a,a+1,a+2,a+1,a+3,a+2)}}
 g.setAttribute('position',new THREE.BufferAttribute(P,3));g.setAttribute('aT',new THREE.BufferAttribute(T,3));g.setAttribute('aS',new THREE.BufferAttribute(S,2));g.setIndex(I);const m=new THREE.Mesh(g,ribMat());m.frustumCulled=false;m.visible=false;m.renderOrder=5;over.add(m);RIB.push({m,N,key:''})}
let ribN=0;
// path(s)->[x,y,z]; two:1 = screen units (x ±1.78, y ±1)
export function ribbon(path,w,a=0,b=1,o={}){if(ribN>=RIB.length||b-a<.01)return;const q=RIB[ribN++],{m,N}=q,u=m.material.uniforms,P=m.geometry.attributes.position.array,T=m.geometry.attributes.aT.array;let pr=null;const L=[];for(let j=0;j<N;j++)L.push(path(j/(N-1)));
 for(let j=0;j<N;j++){const c=L[j],e=L[Math.min(j+1,N-1)],f=L[Math.max(j-1,0)],t=[e[0]-f[0],e[1]-f[1],(e[2]||0)-(f[2]||0)],l=Math.hypot(...t)||1;for(const s of[0,3]){P.set([c[0],c[1],c[2]||0],j*6+s);T.set(t.map(x=>x/l),j*6+s)}}
 m.geometry.attributes.position.needsUpdate=m.geometry.attributes.aT.needsUpdate=true;u.uW.value=w;u.uP.value.set(a,b);u.u2.value=o.world?0:1;u.uO.value=o.o??1;u.uSd.value=o.sd??ribN*3.7;u.uC.value.set(o.c??'#ffffff');m.visible=true;m.renderOrder=o.back?3:5}
// swirl that tightens towards its tip, the shape of the steam in the reference
export const curl=(x,y,ang,len,k,z=0,pw=2.2)=>{const N=56,L=[[x,y,z]];let a=ang;for(let i=1;i<N;i++){const s=i/(N-1);a+=k*Math.pow(s,pw)*(pw+1)/N;const p=L[i-1];L.push([p[0]+Math.cos(a)*len/N,p[1]+Math.sin(a)*len/N,z])}return s=>L[Math.min(N-1,Math.round(s*(N-1)))]};
export const curlW=(o,u,v,ang,len,k,pw=2.2)=>{const f=curl(0,0,ang,len,k,0,pw);return s=>{const[p,q]=f(s);return[o.x+u.x*p+v.x*q,o.y+u.y*p+v.y*q,o.z+u.z*p+v.z*q]}};
export const veil={uT:T0,uK:{value:0},uH:{value:new THREE.Vector4(0,0,0,.5)},uC1:{value:C('#ffffff')},uC2:{value:C('#c4d0e0')},uS:{value:1.2},uV:{value:new THREE.Vector2(.1,.25)},uO:{value:1}};
const veilM=fsq(veil,NOISE+`varying vec2 v;uniform float uT,uK,uS,uO;uniform vec4 uH;uniform vec3 uC1,uC2;uniform vec2 uV;void main(){vec2 p=(v*2.-1.)*vec2(1.7778,1.);vec2 q=p*uS-uV*uT;vec2 w=vec2(fbm(q+3.),fbm(q+vec2(8.3,2.8)));float n=fbm(q*1.15+w*1.7);float d=length((p-uH.xy)*vec2(.8,1.))-uH.z;float k=uK*mix(1.,smoothstep(-uH.w,uH.w,d+(n-.5)*.9),step(.001,uH.z));float a=smoothstep(1.-k,1.18-k*.9,n+.18*k);vec3 c=mix(uC2,uC1,smoothstep(.36,.62,n+(w.x-.5)*.5));gl_FragColor=vec4(c,a*uO);}`,{transparent:true});veilM.renderOrder=4;over.add(veilM);
export const fire={uT:T0,uK:{value:0}};const fireM=fsq(fire,NOISE+`varying vec2 v;uniform float uT,uK;void main(){vec2 p=(v*2.-1.)*vec2(1.7778,1.);float side=pow(abs(p.x)/1.7778,2.6);vec2 q=vec2(p.x*1.25,p.y*.8-uT*1.35);float w=fbm(q*1.3+vec2(0.,-uT*.5));float n=fbm(q*1.7+w*1.3);float h=-1.10+uK*.50+side*uK*1.10;float dt=fbm(q*4.6+w*2.);float a=n*1.35+dt*.45-.25-(p.y-h)*.85;float k=smoothstep(.46,.58,a);float g=n*.7+dt*.6;vec3 c=mix(vec3(.80,.085,.006),vec3(1.08,.30,.016),smoothstep(.50,.74,g));c=mix(c,vec3(1.30,.72,.09),smoothstep(.70,.88,g));c=mix(vec3(.55,.05,.004),c,smoothstep(.48,.72,a));gl_FragColor=vec4(c,k*.96);}`,{transparent:true});fireM.renderOrder=6;over.add(fireM);
export const markU={uT:T0,uM:{value:null},uV:{value:new THREE.Vector4(0,3.75,1,0)},uP:{value:1},uO:{value:0},uG:{value:0},uL:{value:0}};
const markM=fsq(markU,NOISE+`varying vec2 v;uniform sampler2D uM;uniform vec4 uV;uniform float uT,uP,uO,uG,uL;void main(){vec2 p=(v*2.-1.)*vec2(1.7778,1.);float cs=cos(uV.w),sn=sin(uV.w);vec2 m=uV.xy+mat2(cs,sn,-sn,cs)*p*uV.z;vec4 q=texture2D(uM,(m-vec2(-.80,2.95))/1.6);
float n=fbm(p*1.1+vec2(uT*.08,-uT*.05));vec3 bg=mix(vec3(.058,.030,.215),vec3(.165,.085,.47),n);bg+=vec3(.10,.07,.26)*smoothstep(.9,.1,length(p-vec2(1.2,-.9)));
vec2 g=m*3.1+vec2(fbm(m*2.2+4.),fbm(m*2.2+9.))*1.5;float ln=abs(fract(length(g-vec2(0.,11.6))*1.6)-.5);bg=mix(bg,vec3(.028,.016,.20),smoothstep(.10,.03,ln)*uL*.8);
float s=q.r+(vn(m*38.)-.5)*.0022;float gn=q.g+max(q.r,-.06)*1.7+(fbm(m*16.)-.5)*.03;float on=smoothstep(uP+.004,uP-.012,gn);float px=uV.z/360.;float e=smoothstep(px*1.2,-px*1.2,s)*on;float cl=fbm(m*5.2+vec2(uT*.10,1.));float ed=smoothstep(-.030,-.002,s);vec3 ink=mix(vec3(.16),vec3(.80),smoothstep(.34,.66,cl));ink=mix(ink,vec3(1.12),max(ed*ed,uG));
float hd=smoothstep(.060,.0,uP-gn)*step(uP,.995)*on;ink+=hd*.9;vec3 c=mix(bg+vec3(.62,.58,1.)*exp(-max(s,0.)/(.012+.02*uG))*on*(.42+uG),ink,e);gl_FragColor=vec4(c,uO);}`,{transparent:true});markM.renderOrder=9;over.add(markM);

// ---------------------------------------------------------------- post: ink lines, bloom, rays, flash, grain of rain
const inkU={uC:{value:rtA.texture},uD:dpt,uNF:nf,uR:{value:new THREE.Vector2(1/W,1/H)},uI:{value:1}};const inkQ=fsq(inkU,`varying vec2 v;uniform sampler2D uC,uD;uniform vec2 uR,uNF;uniform float uI;float z(vec2 o){float d=texture2D(uD,v+o*uR).x;return uNF.x*uNF.y/(uNF.y-d*(uNF.y-uNF.x));}
void main(){vec3 c=texture2D(uC,v).rgb;float k=1.15*${(W/1280).toFixed(3)},a=z(vec2(0.)),l=z(vec2(-k,0.)),r=z(vec2(k,0.)),u=z(vec2(0.,k)),d=z(vec2(0.,-k));float e=max(abs(l+r-2.*a),abs(u+d-2.*a))/min(a,min(min(l,r),min(u,d)));float mz=min(a,min(min(l,r),min(u,d)));float i=smoothstep(.012,.034,e)*mix(1.,.30,smoothstep(12.,32.,mz))*step(mz,70.);float am=min(texture2D(uC,v).a,min(min(texture2D(uC,v+vec2(k,0.)*uR).a,texture2D(uC,v-vec2(k,0.)*uR).a),min(texture2D(uC,v+vec2(0.,k)*uR).a,texture2D(uC,v-vec2(0.,k)*uR).a)));i*=smoothstep(.72,.98,am);c=mix(c,c*vec3(.10,.07,.09),i*uI);gl_FragColor=vec4(c,1.);}`);
const dn=fsq({uC:{value:rtB.texture}},`varying vec2 v;uniform sampler2D uC;void main(){vec3 c=texture2D(uC,v).rgb;c=min(c,vec3(3.));float l=max(c.r,max(c.g,c.b));gl_FragColor=vec4(c*smoothstep(1.02,1.55,l),1.);}`);
const blU={uC:{value:null},uD:{value:new THREE.Vector2()}},bl=fsq(blU,`varying vec2 v;uniform sampler2D uC;uniform vec2 uD;void main(){vec3 c=texture2D(uC,v).rgb*.196;float w[4];w[0]=.175;w[1]=.121;w[2]=.066;w[3]=.040;for(int i=0;i<4;i++){vec2 o=uD*(float(i)+1.)*1.35;c+=(texture2D(uC,v+o).rgb+texture2D(uC,v-o).rgb)*w[i];}gl_FragColor=vec4(c,1.);}`);
export const post={uC:{value:rtB.texture},uB:{value:rb[0].texture},uT:T0,uBl:{value:.9},uFl:{value:new THREE.Vector4(1,1,1,0)},uRay:{value:0},uRc:{value:new THREE.Vector2(0,0)},uMb:{value:new THREE.Vector3()},uVg:{value:.35},uFg:{value:.4},uCt:{value:1}};
const fin=fsq(post,NOISE+`varying vec2 v;uniform sampler2D uC,uB;uniform float uT,uBl,uRay,uVg,uFg,uCt;uniform vec4 uFl;uniform vec2 uRc;uniform vec3 uMb;
vec3 tone(vec3 c){float m=max(c.r,max(c.g,c.b));if(m>.72){float n=1.-.28*.28/(m-.72+.28);c*=n/m;c=mix(c,vec3(n),clamp((m-1.)*.18,0.,.55));}return c;}
void main(){vec2 p=(v*2.-1.)*vec2(1.7778,1.);vec3 c;if(uMb.x*uMb.x+uMb.y*uMb.y+abs(uMb.z)>1e-7){c=vec3(0.);float j=h2(gl_FragCoord.xy+fract(uT*7.)*31.)-.5;for(int i=0;i<13;i++){float k=(float(i)+j-6.)/6.;c+=texture2D(uC,v+uMb.xy*k+(v-.5)*uMb.z*k).rgb;}c/=13.;}else c=texture2D(uC,v).rgb;c+=texture2D(uB,v).rgb*uBl;
if(uRay>0.){vec2 q=p-uRc;float a=atan(q.y,q.x),d=length(q);float n=vn(vec2(a*9.,uT*3.))*.6+vn(vec2(a*23.,uT*5.+4.))*.4;float s=smoothstep(.62-.5*uRay,.80-.3*uRay,n)*smoothstep(0.,.5,d+uRay*.4)+smoothstep(.9*uRay,.0,d)*1.2;c=mix(c,vec3(1.08),clamp(s*uRay*1.25,0.,1.));}
vec2 s=vec2(p.x*34.+p.y*3.,p.y*.9+uT*7.);float k=h2(vec2(floor(s.x),3.));c+=smoothstep(.10,.0,abs(fract(s.x)-.5))*step(.72,k)*smoothstep(.72,.98,fract(s.y*(.5+k)+k*9.))*uFg*.35;
c=tone(max(c,0.));c=mix(c,uFl.rgb,uFl.a);c=mix(vec3(.0),c,uCt);c*=1.-uVg*smoothstep(.75,2.1,length(p));c=mix(12.92*c,1.055*pow(max(c,1e-5),vec3(1./2.4))-.055,step(.0031308,c));c+=(h2(gl_FragCoord.xy+fract(uT)*61.)-.5)/255.;gl_FragColor=vec4(c,1.);}`);
const one=new THREE.OrthographicCamera(-1,1,1,-1,0,1),q1=new THREE.Scene();const blit=(m,t)=>{q1.clear();q1.add(m);r.setRenderTarget(t);r.render(q1,one)};
export function begin(t){T0.value=t;ribN=0;for(const q of RIB)q.m.visible=false;balloon.visible=false;keep.value.set(0,0,0,.35);puffN=0;veil.uK.value=0;veil.uH.value.set(0,0,0,.5);veil.uO.value=1;fire.uK.value=0;markU.uO.value=0;markU.uG.value=0;markU.uL.value=0;post.uFl.value.set(1,1,1,0);post.uRay.value=0;post.uMb.value.set(0,0,0);post.uVg.value=.35;post.uFg.value=.4;post.uBl.value=.9;post.uCt.value=1;inkU.uI.value=1;
 F.uRim.value.set(0);F.uRimW.value=.55;F.uSil.value=0;F.uGlow.value=0;F.uShut.value=0;F.uEye.value=0;bal.uRim.value.set(0);gnd.uSh.value.w=gnd.uS2.value.w=0}
export function look(p,t,fov=30,roll=0){cam.position.set(...p);cam.up.set(Math.sin(roll),Math.cos(roll),0);cam.fov=fov;cam.lookAt(...t);cam.updateProjectionMatrix();cam.updateMatrixWorld()}
export function light(k,rm,c=[0,3.4,0],R=3.6){key.position.set(...c).add(V(...k).normalize().multiplyScalar(14));key.target.position.set(...c);rim.position.set(...c).add(V(...rm).normalize().multiplyScalar(14));rim.target.position.set(...c);const s=key.shadow.camera;if(s.right!==R){Object.assign(s,{left:-R,right:R,top:R,bottom:-R});s.updateProjectionMatrix()}}
export function draw(o3=true){puffM.count=puffN;puffM.visible=puffN>0;puffM.instanceMatrix.needsUpdate=true;nf.value.set(cam.near,cam.far);sky.uInv.value.copy(cam.matrixWorld).multiply(cam.projectionMatrixInverse);veilM.visible=veil.uK.value>0;fireM.visible=fire.uK.value>0;markM.visible=markU.uO.value>0;
 if(o3){r.setRenderTarget(rtA);r.clear();r.render(sc,cam);blit(inkQ,rtB)}else{r.setRenderTarget(rtB);r.setClearColor(0,1);r.clear()}
 r.setRenderTarget(rtB);r.render(over,cam);blit(dn,rb[0]);for(let i=0;i<2;i++){const w=(1+i*1.6)*W/1280;blU.uC.value=rb[0].texture;blU.uD.value.set(w/(W>>2),0);blit(bl,rb[1]);blU.uC.value=rb[1].texture;blU.uD.value.set(0,w/(H>>2));blit(bl,rb[0])}blit(fin,null)}
export const shot=()=>r.domElement.toDataURL('image/jpeg',.94);
