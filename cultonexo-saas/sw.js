const CACHE = "cultonexo-saas-static-v5";
const STATIC = ["./index.html","./styles.css?v=1","./app.js?v=5","./cafe-ops.js","./cafe-extras.js","./cafe-qr-admin.js","./vendor/qrcode-generator-2.0.4.js","./assets/icon.svg","./manifest.webmanifest"];
self.addEventListener("install",e=>{
  e.waitUntil(caches.open(CACHE).then(c=>c.addAll(STATIC)).then(()=>self.skipWaiting()));
});
self.addEventListener("activate",e=>{
  e.waitUntil(caches.keys().then(keys=>Promise.all(keys.filter(k=>k.startsWith("cultonexo-saas-static-")&&k!==CACHE).map(k=>caches.delete(k)))).then(()=>self.clients.claim()));
});
self.addEventListener("fetch",e=>{
  const r=e.request,u=new URL(r.url);
  if(r.method!=="GET"||u.origin!==self.location.origin)return;
  // Never cache login, backend responses, invite links or dynamic configuration.
  if(u.pathname.endsWith("/public-cafe.html")||u.pathname.endsWith("/public-cafe.js")||u.pathname.endsWith("/config.js")||u.searchParams.has("invite")||u.hash.startsWith("#invite="))return;
  if(r.mode==="navigate"){
    e.respondWith(fetch(r).catch(()=>caches.match("./index.html")));
    return;
  }
  if(STATIC.some(p=>new URL(p,self.registration.scope).href===u.href)){
    e.respondWith(caches.match(r).then(found=>found||fetch(r)));
  }
});