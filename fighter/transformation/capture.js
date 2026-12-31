// node capture.js <three dir> sheet <out dir> <w> t1,t2,...     node capture.js <three dir> range <out dir> <w> <first> <last> <step> <fps>
const {chromium}=require('playwright'),fs=require('fs'),path=require('path'),http=require('http');
const [,,three,mode,out,w,...a]=process.argv;fs.mkdirSync(out,{recursive:true});
(async()=>{const srv=http.createServer((q,s)=>{const f=path.join(__dirname,q.url.split('?')[0]==='/'?'index.html':path.normalize(q.url.split('?')[0]));fs.readFile(f,(e,d)=>{s.writeHead(e?404:200,{'content-type':f.endsWith('html')?'text/html':f.endsWith('js')?'text/javascript':'application/octet-stream'});s.end(d)})}).listen(0);await new Promise(r=>srv.on('listening',r));
const b=await chromium.launch({args:['--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader','--ignore-gpu-blocklist']});const p=await b.newPage({viewport:{width:640,height:360}});
p.on('console',m=>/error|warn/i.test(m.type())&&!/GPU stall|GL Driver/.test(m.text())&&console.log(m.text().slice(0,900)));p.on('pageerror',e=>{console.log('ERR',e.message,(e.stack||'').slice(0,300));process.exit(1)});
await p.route('https://cdn.jsdelivr.net/npm/three@0.170.0/**',r=>r.fulfill({path:path.join(three,r.request().url().split('three@0.170.0/')[1]),contentType:'text/javascript'}));
await p.goto(`http://localhost:${srv.address().port}/?w=${w}`);await p.waitForSelector('body[data-ready],body[data-error]',{timeout:90000,state:'attached'});const er=await p.evaluate(()=>document.body.dataset.error);if(er){console.log(er);process.exit(1)}
const T=mode==='sheet'?a[0].split(',').map((t,i)=>[+t,String(i).padStart(4,'0')]):(()=>{const L=[];for(let i=+a[0];i<+a[1];i+=+a[2])L.push([i/+a[3],String(i).padStart(5,'0')]);return L})();
const t0=Date.now();let n=0;for(const[t,name]of T){const f=path.join(out,name+'.jpg');if(mode==='range'&&fs.existsSync(f))continue;const d=await p.evaluate(t=>frameAt(t),t);fs.writeFileSync(f+'.tmp',Buffer.from(d.slice(23),'base64'));fs.renameSync(f+'.tmp',f);n++}
console.log(`${n} frames, ${((Date.now()-t0)/Math.max(n,1)).toFixed(0)} ms each`);await b.close();srv.close()})().catch(e=>{console.log(e.message);process.exit(1)});
