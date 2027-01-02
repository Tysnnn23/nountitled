// Model sheet: frameAt(n) = one view of the Gear 5 skin
import {V,mix,cam,env,map,blades,F,part,J,load,white,mien,pose,at,begin,look,draw,plate,shot,post} from './engine.js';
const A=[[0,9.9,.0,3.15,20,0],[38,9.9,.02,3.15,20,0],[180,9.9,.02,3.15,20,0],[-90,9.9,.02,3.15,20,0],[10,2.4,.0,4.9,26,0],[-32,2.5,.05,4.9,26,1],[150,2.7,.15,5.0,28,0],[18,2.3,-.02,3.0,26,0],[-35,2.3,.0,1.0,28,0],[65,2.6,.1,3.3,28,0],[0,2.4,.0,4.9,26,2],[-60,8.6,.25,3.3,20,1]];
window.frameAt=n=>{n=Math.round(n);const[a,d,h,y,f,m]=A[n];begin(1);map.visible=blades.visible=false;post.uBl.value=.1;mien(['','Rire','Choc'][m]);white(true);pose({ground:0,LA:[0,0,7],RA:[0,0,-7],LL:[0,0,3],RL:[0,0,-3]});const r=a*Math.PI/180,D=d*2.1;look([Math.sin(r)*D,y+h*D,Math.cos(r)*D],[0,y,0],f,0);draw();plate();return shot()};
load('/perso.glb').then(()=>{document.body.dataset.ready=1}).catch(e=>{document.body.dataset.error=e.message+e.stack});
