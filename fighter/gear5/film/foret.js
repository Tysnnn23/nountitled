// Engine: purple forest, character, post. Everything is a pure function of the time. Units are studs, character at 0, camera in front (+z).
import * as THREE from 'three';
import {GLTFLoader} from 'three/addons/loaders/GLTFLoader.js';
import {mergeGeometries} from 'three/addons/utils/BufferGeometryUtils.js';
export {THREE};
THREE.ColorManagement.enabled=false;
export const V=(x=0,y=0,z=0)=>new THREE.Vector3(x,y,z),cl=(x,a=0,b=1)=>Math.min(b,Math.max(a,x)),mix=(a,b,k)=>a+(b-a)*k,ss=(a,b,x)=>{x=cl((x-a)/(b-a));return x*x*(3-2*x)},D=Math.PI/180;
export const hash=n=>{const s=Math.sin(n*127.1+11.7)*43758.5453;return s-Math.floor(s)};
export const W=+(new URLSearchParams(location.search).get('w')||1280),H=Math.round(W*359/720/2)*2;
export const r=new THREE.WebGLRenderer({antialias:false,preserveDrawingBuffer:true});r.setSize(W,H,false);r.outputColorSpace=THREE.LinearSRGBColorSpace;r.autoClear=false;document.body.append(r.domElement);
export const sc=new THREE.Scene(),cam=new THREE.PerspectiveCamera(70,W/H,.1,900);
const C=h=>new THREE.Color(h);
export const env={uT:{value:0},uFog:{value:C('#5b6da0')},uLit:{value:1}};
const NO=`float h2(vec2 p){p=fract(p*vec2(.1031,.1030));p+=dot(p,p.yx+33.33);return fract((p.x+p.y)*p.x*13.7);}
float vn(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);return mix(mix(h2(i),h2(i+vec2(1,0)),f.x),mix(h2(i+vec2(0,1)),h2(i+1.),f.x),f.y);}
float fb(vec2 p){float s=0.,a=.5;for(int i=0;i<5;i++){s+=a*vn(p);p=mat2(.8,.6,-.6,.8)*p*2.03+17.1;a*=.5;}return s;}
uniform vec3 uFog;uniform float uT;vec3 fog(vec3 c,vec3 w){float d=length(w-cameraPosition);return mix(c,uFog*(1.+.25*smoothstep(0.,60.,w.y)),.70*(1.-exp(-max(d-52.,0.)*.0092)));}`;
const FS='varying vec2 v;void main(){v=uv;gl_Position=vec4(position.xy,0.,1.);}';
const quad=(u,f,o={})=>{const m=new THREE.Mesh(new THREE.PlaneGeometry(2,2),new THREE.ShaderMaterial({uniforms:u,vertexShader:FS,fragmentShader:f,depthTest:false,depthWrite:false,...o}));m.frustumCulled=false;return m};
// ---------------------------------------------------------------- sky: blue, soft lilac clouds
export const sky=quad({...env,uI:{value:new THREE.Matrix4()}},NO+`varying vec2 v;uniform mat4 uI;void main(){vec4 a=uI*vec4(v*2.-1.,1.,1.);vec3 d=normalize(a.xyz/a.w-cameraPosition);float h=d.y;
vec3 c=mix(vec3(.44,.56,.84),vec3(.33,.55,.86),smoothstep(.0,.55,h));vec2 q=vec2(atan(d.x,-d.z)*1.9,h*3.1)+vec2(uT*.004,0.);float f=fb(q*1.15+vec2(.9,4.2)),g=fb(q*2.6+9.);float m=smoothstep(.30,.56,f+.16*(g-.5)+.10*smoothstep(.25,.9,h)+.05*smoothstep(.2,.0,h));
vec3 k=mix(vec3(.52,.52,.77),vec3(.67,.64,.85),smoothstep(.40,.72,f+.3*(g-.45)));c=mix(c,k,m*.92);c=mix(c,vec3(.42,.50,.80),exp(-max(h,0.)*9.)*.85);gl_FragColor=vec4(c,1.);}`);sky.renderOrder=-20;sc.add(sky);
// ---------------------------------------------------------------- ground: dark under the trees, a lit strip behind
const gy=(x,z)=>{const d=-z-30+5*Math.sin(x*.045+1)+3*Math.sin(x*.11);return 1.3*ss(0,7,d)+1.1*ss(38,46,d+4*Math.sin(x*.06+2))+1.5*ss(85,100,d)+.05*Math.sin(x*.5)*Math.sin(z*.6)*ss(2,9,Math.hypot(x,z))};
const gG=new THREE.PlaneGeometry(700,700,350,350).rotateX(-Math.PI/2);{const p=gG.attributes.position;for(let i=0;i<p.count;i++){let x=p.getX(i),z=p.getZ(i);x=Math.sign(x)*Math.abs(x/350)**1.7*350;z=Math.sign(z)*Math.abs(z/350)**1.7*350;p.setXYZ(i,x,gy(x,z),z)}gG.computeVertexNormals()}
const WV='varying vec3 w,n;varying vec3 k;attribute vec3 color;void main(){vec4 q=modelMatrix*vec4(position,1.);w=q.xyz;n=normalize(mat3(modelMatrix)*normal);k=color;gl_Position=projectionMatrix*viewMatrix*q;}';
export const ground=new THREE.Mesh(gG,new THREE.ShaderMaterial({uniforms:env,vertexShader:WV.replace('attribute vec3 color;','').replace('k=color;','k=vec3(1.);'),fragmentShader:NO+`varying vec3 w,n,k;void main(){vec2 p=w.xz;float d=length(w-cameraPosition),near=exp(-d*.045);
float a=vn(p*9.),b=vn(p*21.+4.),e=vn(p*3.1),f=fb(p*.35);float L=smoothstep(.45,.95,a*.55+b*.6);float nr=exp(-d*.12);
vec3 c=mix(vec3(.035,.085,.030),vec3(.085,.165,.040),e*.6+.4*f);c=mix(c,vec3(.14,.22,.06),L*(.25*near+.45*nr));c=mix(c,vec3(.012,.035,.018),smoothstep(.62,.30,a*.5+b*.5)*(.25*near+.5*nr));
float sun=smoothstep(-33.,-37.,w.z+5.*sin(p.x*.045+1.)+3.*sin(p.x*.11))*(.45+.55*smoothstep(.40,.60,fb(p*.028+3.)));c=mix(c,vec3(.30,.58,.24)*(.9+.2*e),sun*.95);c*=1.-.55*(1.-smoothstep(.55,2.3,length(p*vec2(.8,1.2))))*smoothstep(.6,.0,w.y)*.8;gl_FragColor=vec4(fog(c,w),1.);}`}));ground.frustumCulled=false;ground.renderOrder=-10;sc.add(ground);
// ---------------------------------------------------------------- trees: tapered trunks, foliage of bevelled blocks
const G=[];const tint=(g,c,c2)=>{g=g.index?g.toNonIndexed():g;g.deleteAttribute('uv');g.computeVertexNormals();const n=g.attributes.position.count,a=new Float32Array(n*3),k=C(c),l=C(c2||c);for(let i=0;i<n;i+=3){const q=hash(i*.37+n);const m=k.clone().lerp(l,q);for(let j=0;j<3;j++)a.set([m.r,m.g,m.b],(i+j)*3)}g.setAttribute('color',new THREE.BufferAttribute(a,3));G.push(g)};
const block=(x,y,z,a,b,c,ry,rz,col,bev=.22)=>{const s=new THREE.Shape(),e=Math.min(a,b)*bev;[[-a/2+e,-b/2],[a/2-e,-b/2],[a/2,-b/2+e],[a/2,b/2-e],[a/2-e,b/2],[-a/2+e,b/2],[-a/2,b/2-e],[-a/2,-b/2+e]].forEach((p,i)=>i?s.lineTo(...p):s.moveTo(...p));s.closePath();
 const g=new THREE.ExtrudeGeometry(s,{depth:c-2*e,bevelEnabled:true,bevelThickness:e,bevelSize:e*.8,bevelOffset:-e*.8,bevelSegments:1,steps:1}).translate(0,0,-c/2+e).rotateZ(rz).rotateY(ry).translate(x,y,z);tint(g,col,C(col).multiplyScalar(.86))};
const trunk=(P,R,col='#0c1c40',n=8)=>{for(let i=0;i<P.length-1;i++){const a=V(...P[i]),b=V(...P[i+1]),d=b.clone().sub(a),g=new THREE.CylinderGeometry(R[i+1],R[i],d.length()*1.02,n,1);g.applyQuaternion(new THREE.Quaternion().setFromUnitVectors(V(0,1,0),d.clone().normalize())).translate(...a.add(b).multiplyScalar(.5).toArray());tint(g,col)}};
const LILA=['#472f74','#55307e','#32285e'],TEAL=['#0f2f49','#143a55','#0b243d'],DARK=['#031c2e','#052336','#031826'];
const crown=(x,y,z,s,cols,sd,n=7,fl=.55)=>{block(x,y,z,s*1.5,s*fl*1.5,s*1.4,hash(sd)*.5,0,cols[0]);for(let i=0;i<n;i++){const a=i/n*6.283+sd,q=.62+.25*hash(sd+i),k=.55+.35*hash(sd+i*3);block(x+Math.cos(a)*s*q,y+(hash(sd+i*7)-.5)*s*fl*1.5,z+Math.sin(a)*s*q,s*k*1.2,s*k*fl*1.5,s*k*1.1,hash(sd+i*5)*1.5,(hash(sd+i*9)-.5)*.35,cols[i%cols.length])}};
// px = place in the reference picture (720 wide), d = distance from the first camera
const at=(px,d)=>[(px-360)/359*1.4003*d,16-d];
const tree=(px,d,h,s,cols,sd,o={})=>{const[x,z]=at(px,d),y=gy(x,z),w=o.w||h*.055;trunk([[x,y-1,z],[x,y+h*.12,z],[x+w*.3,y+h*.5,z],[x+(o.lean||0),y+h*.92,z]],[w*2.1,w*1.25,w,w*.8],o.trunk||'#0b1936');for(let i=0;i<(o.br??2);i++){const a=(i?-1:1)*(1+hash(sd+i)),e=h*(.55+.12*i);trunk([[x,y+e,z],[x+a*s*.45,y+e+h*.07,z],[x+a*s*.75,y+e+h*.20,z]],[w*.6,w*.45,w*.3],o.trunk||'#0b1936',6)}crown(x+(o.lean||0),y+h,z,s,cols,sd,o.n,o.fl)};
tree(240,92,34,9,LILA,3);tree(288,118,30,8,TEAL,5);tree(163,100,52,15,TEAL,8,{w:2.2});tree(62,88,26,15,LILA,11,{br:0,fl:.8});tree(622,96,38,15,TEAL,14,{w:2.6});tree(560,128,66,24,LILA,17,{w:4,trunk:'#122a5a'});tree(392,112,28,9,TEAL,19);tree(470,150,40,12,TEAL,23,{trunk:'#1a3468'});tree(690,120,60,22,DARK,29,{w:4});tree(-60,110,44,20,LILA,31);tree(780,92,50,20,LILA,37,{w:3});tree(330,175,34,11,LILA,41);tree(200,185,38,14,TEAL,43);tree(440,190,34,14,LILA,47);tree(530,190,40,14,TEAL,49);tree(100,180,44,18,TEAL,53);tree(650,190,44,18,LILA,59);
for(const[px,d,a,b,i]of[[170,84,14,11,1],[112,96,16,9,2],[214,110,9,8,3],[24,90,15,12,4]]){const[x,z]=at(px,d);block(x,gy(x,z)+b*.45,z,a,b,a*.9,.3*i,0,LILA[i%3],.16)}
for(const[px,d,h]of[[334,98,24],[652,120,20],[352,140,26]]){const[x,z]=at(px,d),y=gy(x,z);for(let i=0;i<7;i++){const k=i/7;trunk([[x,y+h*k,z],[x+.3*(i%2?1:-1),y+h*(k+.17),z]],[h*.13*(1-k)**.7+.2,h*.10*(1-k)**.9+.05],i%2?'#3a3486':'#2f2f78',7)}}
// the two big trees
{const[x,z]=at(22,42);trunk([[x-3,-1,z],[x-3,3,z],[x-4,12,z],[x-6,26,z],[x-8,60,z]],[17,13.5,11.5,10.5,10],'#030a20',9);}
{const[x,z]=at(433,62),y=gy(x,z);trunk([[x,y-1,z],[x,y+4,z],[x+.6,y+18,z],[x+1,y+44,z]],[8.2,5.9,4.9,4.6],'#050f28',9);crown(x+4,y+50,z,22,DARK,61,8,.6);block(x-10,y+40,z+4,22,13,20,.2,.05,DARK[1]);block(x+17,y+42,z+2,20,13,18,-.3,-.06,DARK[0]);}
{const[x,z]=at(525,80),y=gy(x,z);trunk([[x,y-1,z],[x,y+5,z],[x-1,y+26,z],[x+2,y+52,z]],[7.5,4.6,3.7,3.5],'#081532',9);trunk([[x,y+26,z],[x+9,y+34,z],[x+14,y+44,z]],[2.4,2,1.4],'#081532',7);crown(x+10,y+58,z,23,LILA,67,8,.55);}
export const trees=new THREE.Mesh(mergeGeometries(G),new THREE.ShaderMaterial({uniforms:env,side:THREE.DoubleSide,vertexShader:WV,fragmentShader:NO+`varying vec3 w,n,k;void main(){vec3 N=normalize(cross(dFdx(w),dFdy(w)));if(dot(N,cameraPosition-w)<0.)N=-N;float l=dot(N,normalize(vec3(-.45,.80,.40)));vec3 c=k*(.62+.62*smoothstep(-.3,1.,l));c+=vec3(.20,.10,.30)*smoothstep(.45,.95,N.y)*dot(k,vec3(.9));c*=.92+.16*vn(w.xy*.8+w.z*.5);gl_FragColor=vec4(fog(c,w),1.);}`}));trees.frustumCulled=false;sc.add(trees);
// floating petals
const PN=90,pg=new THREE.InstancedBufferGeometry();pg.setAttribute('position',new THREE.Float32BufferAttribute([-1,-1,0,1,-1,0,1,1,0,-1,1,0],3));pg.setIndex([0,1,2,0,2,3]);{const a=new Float32Array(PN*4);for(let i=0;i<PN;i++)a.set([hash(i*3.1),hash(i*5.7),hash(i*7.9),hash(i*9.3)],i*4);pg.setAttribute('aI',new THREE.InstancedBufferAttribute(a,4))}
export const petals=new THREE.Mesh(pg,new THREE.ShaderMaterial({uniforms:env,transparent:true,depthWrite:false,vertexShader:'attribute vec4 aI;uniform float uT;varying vec2 v;varying float f;void main(){vec3 c=vec3((fract(aI.x+uT*.012*(.5+aI.w))-.5)*70.,fract(aI.y-uT*.03*(.5+aI.z))*26.+.5,-aI.z*55.+4.);c.x+=sin(uT*1.3+aI.w*6.)*.8;vec4 q=viewMatrix*vec4(c,1.);float a=aI.w*6.+uT*(1.+aI.x);q.xy+=mat2(cos(a),sin(a),-sin(a),cos(a))*position.xy*(.10+.16*aI.w)*(1.+.02*-q.z)*vec2(1.,.75);v=position.xy;f=smoothstep(2.,7.,-q.z);gl_Position=projectionMatrix*q;}',fragmentShader:'varying vec2 v;varying float f;void main(){float d=length(v*vec2(1.,1.+.3*v.x));float a=smoothstep(1.,.55,d)*f*.62;if(a<.01)discard;gl_FragColor=vec4(.78,.42,.86,a);}'}));petals.frustumCulled=false;petals.renderOrder=5;sc.add(petals);
// ---------------------------------------------------------------- character
export const J={},REST={};export const skins=[];export const look0={uKey:{value:V(-.30,.84,.45).normalize()},uAmb:{value:new THREE.Color(.51,.44,.58)},uDif:{value:new THREE.Color(.24,.15,.23)},uCloud:{value:1},uHeart:{value:new THREE.Vector4(0,0,0,0)},uHeartC:{value:C('#ff5a2a')}};
const CV=`#include <common>
#include <skinning_pars_vertex>
attribute float _kind;varying vec3 w,n;varying vec2 v;varying float kd;void main(){
#include <skinbase_vertex>
#include <beginnormal_vertex>
#include <skinnormal_vertex>
#include <begin_vertex>
#include <skinning_vertex>
v=uv;kd=_kind;n=normalize(mat3(modelMatrix)*objectNormal);vec4 q=modelMatrix*vec4(transformed,1.);w=q.xyz;gl_Position=projectionMatrix*viewMatrix*q;}`;
const CF=`varying vec3 w,n;varying vec2 v;varying float kd;uniform sampler2D map;uniform vec3 uKey,uAmb,uDif,uHeartC;uniform vec4 uHeart;uniform float uNeon;void main(){vec3 t=texture2D(map,v).rgb;if(uNeon>.5){gl_FragColor=vec4(vec3(1.30,1.19,1.28),1.);return;}vec3 N=normalize(n);float l=dot(N,uKey);vec3 c=t*(uAmb*(.90+.18*N.y)+uDif*smoothstep(-.35,1.,l));if(kd>.5)c=t*.9;float d=length(w-uHeart.xyz);c+=(t+.1)*uHeartC*uHeart.w/(1.+d*d*1.6);gl_FragColor=vec4(c,1.);}`;
export const parts={};
export async function load(url){const g=await new GLTFLoader().loadAsync(url);g.scene.traverse(o=>{if(o.isBone)J[o.name]=o;if(o.isSkinnedMesh){const m=o.material.map;m.colorSpace='';m.anisotropy=8;o.material=new THREE.ShaderMaterial({uniforms:{map:{value:m},...look0,uNeon:{value:o.name.includes('Nuage')?1:0}},vertexShader:CV,fragmentShader:CF});o.frustumCulled=false;parts[o.name.replace('m_','')]=o}});for(const k in J)REST[k]=J[k].position.clone();sc.add(g.scene);return g}
// pose: {Torso:[rx,ry,rz, x,y,z], Head:[rx,ry,rz], LA, RA, LL, RL ...} in degrees; order YXZ, x>0 bends forward
export function pose(P){for(const k in J){const p=P[k]||[0,0,0];J[k].rotation.set((p[0]||0)*D,(p[1]||0)*D,(p[2]||0)*D,'YXZ');J[k].position.copy(REST[k]);if(p.length>3)J[k].position.add(V(p[3],p[4],p[5]))}}
export const look=(p,pitch,yaw,roll=0,fov=70)=>{cam.position.set(...p);cam.rotation.set(pitch*D,yaw*D,roll*D,'YXZ');cam.fov=fov;cam.updateProjectionMatrix()};
// ---------------------------------------------------------------- post: bloom, grading
const RT=(w,h,o={})=>new THREE.WebGLRenderTarget(w,h,{type:THREE.HalfFloatType,minFilter:THREE.LinearFilter,magFilter:THREE.LinearFilter,depthBuffer:false,...o}),A=RT(W,H,{depthBuffer:true,samples:4}),B=[2,4,8,16].map(k=>[RT(W/k|0,H/k|0),RT(W/k|0,H/k|0)]);
export const post={uB:{value:.46},uSat:{value:1.36},uCon:{value:1.0},uFl:{value:new THREE.Vector4(1,1,1,0)}};
const ps=new THREE.Scene(),pc=new THREE.Camera(),brt=quad({t:{value:null},k:{value:0}},'varying vec2 v;uniform sampler2D t;uniform float k;void main(){vec3 c=texture2D(t,v).rgb;gl_FragColor=vec4(k>.5?c*smoothstep(1.02,1.25,max(c.r,max(c.g,c.b))):c,1.);}'),blr=quad({t:{value:null},d:{value:new THREE.Vector2()}},'varying vec2 v;uniform sampler2D t;uniform vec2 d;void main(){vec3 c=texture2D(t,v).rgb*.20;for(int i=1;i<6;i++){float w=exp(-float(i*i)*.09)*.20;c+=(texture2D(t,v+d*float(i)).rgb+texture2D(t,v-d*float(i)).rgb)*w*.86;}gl_FragColor=vec4(c,1.);}'),
fin=quad({a:{value:A.texture},b0:{value:B[0][0].texture},b1:{value:B[1][0].texture},b2:{value:B[2][0].texture},b3:{value:B[3][0].texture},...post},`varying vec2 v;uniform sampler2D a,b0,b1,b2,b3;uniform float uB,uSat,uCon;uniform vec4 uFl;void main(){vec3 c=texture2D(a,v).rgb;c+=uB*(texture2D(b0,v).rgb*.35+texture2D(b1,v).rgb*.35+texture2D(b2,v).rgb*.35+texture2D(b3,v).rgb*.3);float l=dot(c,vec3(.3,.55,.15));c=max(mix(vec3(l),c,uSat),0.);c=(c-.5)*uCon+.5;c=mix(c,uFl.rgb,uFl.a);gl_FragColor=vec4(c,1.);}`);
const pass=(m,t)=>{ps.children.length=0;ps.add(m);r.setRenderTarget(t);r.render(ps,pc)};
export function render(t){env.uT.value=t;cam.updateMatrixWorld();sky.material.uniforms.uI.value.copy(cam.matrixWorld).multiply(cam.projectionMatrixInverse);r.setRenderTarget(A);r.clear();r.render(sc,cam);let s=A.texture;B.forEach(([x,y],i)=>{brt.material.uniforms.t.value=s;brt.material.uniforms.k.value=i?0:1;pass(brt,x);blr.material.uniforms.t.value=x.texture;blr.material.uniforms.d.value.set(1.3/x.width,0);pass(blr,y);blr.material.uniforms.t.value=y.texture;blr.material.uniforms.d.value.set(0,1.3/x.height);pass(blr,x);s=x.texture});pass(fin,null);return r.domElement.toDataURL('image/jpeg',.93)}
