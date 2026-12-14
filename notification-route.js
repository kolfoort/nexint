export function notificationRoute(item){
 const routes={quote:'#module/quote-requests.html',access:'#module/document-admin.html',upload:'#documents',agreement:'#agreements'};
 return item.kind==='mail'?'#crm/inbox?notification='+encodeURIComponent(item.id):routes[item.kind]||'#overview';
}
