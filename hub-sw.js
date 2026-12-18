// Push delivery only. Never cache authenticated HTML, API responses or account tokens.
self.addEventListener('install',()=>self.skipWaiting());
self.addEventListener('activate',event=>event.waitUntil(self.clients.claim()));
self.addEventListener('push',event=>event.waitUntil((async()=>{
 let data={};try{data=event.data?.json()||{};}catch{}
 let url=new URL('/workspace.html',self.location.origin).href;
 try{const u=new URL(data.url,self.location.origin);if(u.origin===self.location.origin&&u.pathname==='/workspace.html')url=u.href;}catch{}
 await self.registration.showNotification('Nexora Hub',{body:typeof data.body==='string'?data.body.slice(0,200):'New activity in Nexora Hub.',icon:'https://nexint.eu/assets/app/nexora-hub-icon-v1-192.png',badge:'https://nexint.eu/assets/app/nexora-hub-icon-v1-192.png',tag:'nexora-hub-activity',data:{url}});
 if('setAppBadge' in self.navigator&&Number.isSafeInteger(data.unread)&&data.unread>=0)await self.navigator.setAppBadge(data.unread).catch(()=>{});
})()));
self.addEventListener('notificationclick',event=>{event.notification.close();event.waitUntil((async()=>{
 const url=event.notification.data?.url||new URL('/workspace.html',self.location.origin).href;
 const tabs=await self.clients.matchAll({type:'window',includeUncontrolled:true});
 for(const tab of tabs){if(new URL(tab.url).origin===self.location.origin){await tab.navigate(url);await tab.focus();return;}}
 await self.clients.openWindow(url);
})());});
