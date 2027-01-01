// Cel look shared by every part: two flat colour maps (lit / shadow), a hard painted-light edge, inverted-hull ink lines.
import * as THREE from 'three';
// every colour in this film is a display value: no lighting maths in linear light, like paint on paper
export const disp=h=>new THREE.Color(h).convertLinearToSRGB();
export const SUN={value:new THREE.Vector3(-.42,.72,.55).normalize()},RES={value:new THREE.Vector2(1280,720)};
// black rubber limbs: white and crimson highlight bands follow the view, as they are drawn in every shot
export const HI={value:new THREE.Vector3(-.10,.92,.38).normalize()};
const VERT=(ink)=>`#include <common>
#include <uv_pars_vertex>
#include <morphtarget_pars_vertex>
#include <skinning_pars_vertex>
${ink?'uniform float uInk;uniform vec2 uRes;attribute float aInk;':''}varying vec3 vN,vW,vO;varying vec2 vU;
void main(){vU=uv;vO=position;
#include <beginnormal_vertex>
#include <morphinstance_vertex>
#include <morphnormal_vertex>
#include <skinbase_vertex>
#include <skinnormal_vertex>
#include <begin_vertex>
#include <morphtarget_vertex>
#include <skinning_vertex>
vN=normalize(mat3(modelMatrix)*objectNormal);vec4 w=modelMatrix*vec4(transformed,1.);vW=w.xyz;gl_Position=projectionMatrix*viewMatrix*w;
${ink?'vec3 n=normalize(mat3(projectionMatrix)*mat3(viewMatrix)*vN);vec2 o=length(n.xy)>1e-5?normalize(n.xy):vec2(0.);gl_Position.xy+=o*uInk*(1.-aInk)*2./uRes*gl_Position.w*min(1.,uRes.y/720.*9./max(gl_Position.w,.01)*.5+.35)*uRes.y/720.;gl_Position.z+=.0006*gl_Position.w;':''}}`;
const FRAG=`varying vec3 vN,vW,vO;varying vec2 vU;uniform sampler2D uLit,uShd,uBias;uniform vec3 uSun;uniform float uThr,uMix;uniform vec3 uTint;uniform float uFlat;uniform vec3 uFlatC;uniform float uRub;uniform vec3 uHi;uniform vec2 uDuo;uniform vec3 uDuoC;
void main(){vec3 N=normalize(vN);if(!gl_FrontFacing)N=-N;float b=texture2D(uBias,vU).r-.5;float t=dot(N,normalize(uSun))*.5+.5+b*2.;float e=fwidth(t)*.8+.004;float s=smoothstep(uThr-e,uThr+e,t);
vec3 c=mix(texture2D(uShd,vU).rgb,texture2D(uLit,vU).rgb,s)*uTint;
vec3 Vd=normalize(cameraPosition-vW);float fr=1.-max(dot(N,Vd),0.);
if(uRub>.5&&uRub<1.5){float f=fr;vec3 up=normalize(uHi);float k=b*1.6+.012*sin(vO.x*9.+vO.y*6.)+.010*sin(vO.y*13.-vO.z*11.+vO.x*3.);float h=dot(N,normalize(up+Vd*1.05))+k;float a=dot(N,up);float eh=fwidth(h)*.8+.002,ef=fwidth(f)*.8+.004;
 vec3 W=vec3(.97,.91,.925),R=vec3(.83,.16,.30),D=vec3(.56,.06,.13);float bot=smoothstep(.64-ef,.64+ef,f+k*.5);c=mix(c,D,bot);
 float hr=smoothstep(.915-eh,.915+eh,h),hw=smoothstep(.962-eh,.962+eh,h);c=mix(c,R,hr);c=mix(c,W,hw);
 float top=smoothstep(.02,.16,a);float r1=smoothstep(.56-ef,.56+ef,f+k*.6+.12*a)*top,r2=smoothstep(.74-ef,.74+ef,f+k*.6+.10*a)*top;c=mix(c,R,r1);c=mix(c,W,r2);}
else if(uRub>1.5&&uRub<2.5){float m=smoothstep(.30,.50,texture2D(uLit,vU).r),a=dot(N,normalize(uHi))+.05*sin(vO.x*7.+vO.z*9.),ea=fwidth(a)*.8+.004,ef=fwidth(fr)*.8+.004;c=mix(vec3(.075,.07,.09),vec3(.17,.17,.205),smoothstep(-.12-ea,-.12+ea,a));c=mix(c,a>.1?vec3(.42,.46,.53):vec3(.05,.05,.065),m*.9);c=mix(c,vec3(.42,.46,.53),smoothstep(.66-ef,.66+ef,fr+.10*a));}
else if(uRub>2.5){float m=smoothstep(.30,.50,texture2D(uLit,vU).r);c=mix(vec3(.66,.44,.26),vec3(.957,.753,.588),s);c=mix(c,vec3(.50,.30,.17),m*.55*(1.-s*.4));}
if(uDuo.x>0.){vec3 q=texture2D(uShd,vU).rgb;float l=dot(q,vec3(.3,.59,.11)),L=dot(texture2D(uLit,vU).rgb,vec3(.3,.59,.11));float ln=smoothstep(.10,.13,L)*(1.-smoothstep(.36,.44,L));c=mix(uFlatC,uDuoC,max(ln,(1.-s)*.0));if(uDuo.x>1.5)c=mix(uFlatC,uDuoC,step(.5,s)*.35);}
c=mix(c,uFlatC,uFlat);gl_FragColor=vec4(c,1.);
}`;
const TL=new THREE.TextureLoader(),cache={};
const px=(r,g,b)=>{const t=new THREE.DataTexture(new Uint8Array([r,g,b,255]),1,1);t.needsUpdate=true;return t};
export function tex(url,srgb=true){return cache[url]??=new Promise(ok=>TL.load(url,t=>{t.flipY=false;t.colorSpace=THREE.NoColorSpace;t.anisotropy=8;t.wrapS=t.wrapT=THREE.RepeatWrapping;t.generateMipmaps=true;t.minFilter=THREE.LinearMipmapLinearFilter;ok(t)},undefined,()=>ok(null)))}
// name -> tex/<name>_lit.png, tex/<name>_shd.png, tex/<name>_bias.png (bias optional: 128 neutral, darker = falls into shadow sooner, lighter = stays lit)
export async function cel(dir,name,{thr=.46,side=THREE.FrontSide,rubber=0}={}){const[a,b,c]=await Promise.all([tex(`${dir}/${name}_lit.png`),tex(`${dir}/${name}_shd.png`),tex(`${dir}/${name}_bias.png`,false)]);
 if(!a)console.warn('missing texture '+name);return new THREE.ShaderMaterial({side,vertexShader:VERT(false),fragmentShader:FRAG,uniforms:{uLit:{value:a||px(255,0,255)},uShd:{value:b||a||px(120,0,120)},uBias:{value:c||px(128,128,128)},uSun:SUN,uThr:{value:thr},uTint:{value:new THREE.Color(1,1,1)},uRub:{value:rubber},uHi:HI,uFlat:{value:0},uDuo:{value:new THREE.Vector2()},uDuoC:{value:new THREE.Color(1,1,1)},uFlatC:{value:new THREE.Color(0)}}})}
// ink line: a back-faced copy pushed out by a constant width on screen (px at 720p).  Geometry may carry _INK (0 = full line, 1 = none)
export function ink(mesh,width=1.6,color='#0d0709'){const g=mesh.geometry;if(!g.attributes.aInk)g.setAttribute('aInk',g.attributes._ink||new THREE.BufferAttribute(new Float32Array(g.attributes.position.count),1));
 const m=new THREE.ShaderMaterial({side:THREE.BackSide,vertexShader:VERT(true),fragmentShader:'uniform vec3 uC;void main(){gl_FragColor=vec4(uC,1.);}',uniforms:{uInk:{value:width},uRes:RES,uC:{value:disp(color)}}});
 const o=mesh.isSkinnedMesh?new THREE.SkinnedMesh(g,m):new THREE.Mesh(g,m);if(mesh.isSkinnedMesh)o.bind(mesh.skeleton,mesh.bindMatrix);o.name=mesh.name+'_ink';o.morphTargetInfluences=mesh.morphTargetInfluences;o.morphTargetDictionary=mesh.morphTargetDictionary;o.frustumCulled=false;mesh.add(o);return o}
