'use strict';
// Only the generic offline page is cached. Never cache authenticated HTML,
// API responses, invoices, login pages, or writes.
const CACHE='kolfoort-admin-offline-v4-nexora-hours';const OFFLINE=new URL('offline.html',self.registration.scope).href;
self.addEventListener('install',event=>event.waitUntil(caches.open(CACHE).then(async cache=>{const response=await fetch(OFFLINE,{cache:'reload',credentials:'same-origin'});if(response.ok&&!response.redirected&&response.headers.get('Content-Type')?.includes('text/html'))await cache.put(OFFLINE,response);}).then(()=>self.skipWaiting())));
self.addEventListener('activate',event=>event.waitUntil(caches.keys().then(keys=>Promise.all(keys.filter(k=>k.startsWith('kolfoort-admin-offline-')&&k!==CACHE).map(k=>caches.delete(k)))).then(()=>self.clients.claim())));
self.addEventListener('fetch',event=>{const req=event.request;if(req.method!=='GET'||req.mode!=='navigate'||!req.url.startsWith(self.registration.scope))return;event.respondWith(fetch(req,{cache:'no-store'}).catch(async()=>await caches.match(OFFLINE)||new Response('<h1>Even geen verbinding</h1><p>Verbind je apparaat met internet en open Kolfoort opnieuw.</p>',{status:503,headers:{'Content-Type':'text/html; charset=utf-8'}})));});

