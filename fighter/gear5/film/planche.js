// The character alone in neutral light, one view per whole number (see V); assembled by planche.py
import {THREE,load,pose,render,parts,sc,cam,sky,ground,trees,petals,look0,post} from './foret.js';
for(const o of[sky,ground,trees,petals])o.visible=false;
sc.background=new THREE.Color('#7f8aa8');
look0.uAmb.value.setRGB(.60,.58,.66);look0.uDif.value.setRGB(.42,.41,.38);
post.uSat.value=1.0;post.uB.value=.20;
const rest={LA:[0,0,8],RA:[0,0,-8],LL:[0,0,3],RL:[0,0,-3]};
// [azimuth, height of the eye, target height, distance, field of view, cloud]
const V=[[0,3.6,3.45,22,22.5,1],[38,3.9,3.45,22,22.5,1],[90,3.6,3.45,22,22.5,1],[180,3.9,3.45,22,22.5,1],[0,3.6,3.45,22,22.5,0],[0,4.9,5.15,11,24,0],[-34,5.3,5.15,11,24,0],[0,3.5,3.1,9,21,0],[28,1.6,.95,9,19,0],[152,4.3,3.3,11,22,0]];
window.frameAt=t=>{const[a,y,h,d,f,n]=V[Math.round(t)],k=a*Math.PI/180;cam.fov=f;cam.updateProjectionMatrix();cam.position.set(Math.sin(k)*d,y,Math.cos(k)*d);cam.up.set(0,1,0);cam.lookAt(0,h,0);look0.uKey.value.set(Math.sin(k-.55)*.75,.62,Math.cos(k-.55)*.75).normalize();pose(rest);parts.Nuage.visible=!!n;return render(0)};
load('perso.glb?'+Date.now()).then(()=>document.body.dataset.ready=1).catch(e=>document.body.dataset.error=e.stack||e);
