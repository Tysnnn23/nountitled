// Poses of the reference, to compare the character side by side with it. frameAt(time of the reference)
import {load,pose,look,render,parts} from './foret.js';
const P={
 0.2:[()=>look([0,4.1,16],12,0),{},0],
 1.0:[()=>look([-1.55,2.75,4.5],19,0,-3.5),{Torso:[6,-14,2],Head:[0,-14,12],LA:[4,0,12],RA:[-14,0,-10]},0],
 3.0:[()=>look([-1.05,3.15,3.9],8,0,-1),{Torso:[40,4,-6,0,-.7,0],Head:[-10,-4,3],LA:[-62,0,-62],RA:[-58,0,-14]},0],
 12.2:[()=>look([-1.35,3.05,-.75],-90,0,30),{Torso:[-90,0,0,0,-2.4,0],Head:[10,0,-4],RA:[0,0,-64],LA:[0,0,60]},1],
 18.7:[()=>look([-1.15,2.3,5.5],14,0),{Torso:[46,6,0,0,-.5,0],Head:[30,-4,0],LA:[-50,0,2],RA:[-46,0,-12]},1],
 20.9:[()=>look([-.45,2.75,4.7],16,0,-1),{Torso:[2,-46,0],Head:[2,22,2],LA:[-14,0,2],RA:[6,0,-8]},1]};
window.frameAt=t=>{const k=Object.keys(P).reduce((a,b)=>Math.abs(b-t)<Math.abs(a-t)?b:a),[c,p,n]=P[k];c();pose(p);parts.Nuage.visible=!!n;return render(+k)};
load('perso.glb?'+Date.now()).then(()=>document.body.dataset.ready=1).catch(e=>document.body.dataset.error=e.stack||e);
