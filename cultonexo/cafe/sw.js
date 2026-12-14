// Transitional Cafe: cache only own static files. Never delete caches of other RG products.
const CACHE='cultonexo-cafe-transition-v1', PREFIX='cultonexo-cafe-transition-';
const SCOPE=new URL(self.registration.scope);
self.addEventListener('install',e=>e.waitUntil(self.skipWaiting()));
self.addEventListener('activate',e=>e.waitUntil(caches.keys().then(keys=>Promise.all(keys.filter(k=>k.startsWith(PREFIX)&&k!==CACHE).map(k=>caches.delete(k)))).then(()=>self.clients.claim())));
self.addEventListener('fetch',e=>{
 const r=e.request,u=new URL(r.url);
 if(r.method!=='GET'||u.origin!==SCOPE.origin||!u.pathname.startsWith(SCOPE.pathname))return;
 if(r.mode==='navigate'||/\.(?:html|webmanifest)$/.test(u.pathname)||u.pathname.endsWith('/config.js'))return;
 if(!/\.(?:js|css|svg|webp)$/.test(u.pathname))return;
 e.respondWith(fetch(r).then(async res=>{if(res.ok&&res.type==='basic'){const c=await caches.open(CACHE);await c.put(r,res.clone());}return res;}).catch(async()=>await caches.open(CACHE).then(c=>c.match(r))||Response.error()));
});