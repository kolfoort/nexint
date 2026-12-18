import {notificationRoute} from './notification-route.js?v=20261214-mailroute1';
const words={nl:{title:'Meldingen',enable:'Meldingen inschakelen',disable:'Meldingen uitschakelen',empty:'Geen nieuwe meldingen.',read:'Alles gelezen',close:'Sluiten',on:'Meldingen staan aan op dit apparaat.',denied:'Meldingen zijn geblokkeerd. Sta ze toe in de instellingen van je apparaat.',install:'Open Nexora Hub vanaf je beginscherm om iPhone-meldingen in te schakelen.',failed:'Meldingen kunnen nu niet worden bijgewerkt. Probeer het opnieuw.',mail:'Nieuwe e-mail',quote:'Nieuwe commerciële aanvraag',access:'Nieuwe toegangsaanvraag',upload:'Nieuw document',agreement:'Overeenkomst vraagt aandacht'},en:{title:'Notifications',enable:'Enable notifications',disable:'Disable notifications',empty:'No new notifications.',read:'Mark all as read',close:'Close',on:'Notifications are enabled on this device.',denied:'Notifications are blocked. Allow them in your device settings.',install:'Open Nexora Hub from your Home Screen to enable iPhone notifications.',failed:'Notifications could not be updated. Please try again.',mail:'New email',quote:'New commercial enquiry',access:'New access request',upload:'New document',agreement:'Agreement needs attention'},de:{title:'Mitteilungen',enable:'Mitteilungen aktivieren',disable:'Mitteilungen deaktivieren',empty:'Keine neuen Mitteilungen.',read:'Alle als gelesen markieren',close:'Schließen',on:'Mitteilungen sind auf diesem Gerät aktiviert.',denied:'Mitteilungen sind blockiert. Erlauben Sie diese in den Geräteeinstellungen.',install:'Öffnen Sie Nexora Hub über den Home-Bildschirm, um iPhone-Mitteilungen zu aktivieren.',failed:'Mitteilungen konnten nicht aktualisiert werden. Bitte erneut versuchen.',mail:'Neue E-Mail',quote:'Neue Geschäftsanfrage',access:'Neue Zugangsanfrage',upload:'Neues Dokument',agreement:'Vereinbarung erfordert Aufmerksamkeit'}};
const language=()=>document.documentElement.lang.split('-')[0];
const t=k=>(words[language()]||words.en)[k]||k;
const el=(tag,text)=>{const n=document.createElement(tag);if(text)n.textContent=text;return n;};
const checked=r=>{if(r.error)throw r.error;return r.data;};
export async function mountHubNotifications({db}){
 if(document.querySelector('.hub-notification-button'))return;
 const header=document.querySelector('body>header');if(!header)return;
 const style=el('link');style.rel='stylesheet';style.href=new URL('./hub-notifications.css?v=20261213-1',import.meta.url).href;document.head.append(style);
 const bell=el('button');bell.type='button';bell.className='hub-notification-button';bell.dataset.i18nSkip='';
 bell.innerHTML='<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M18 8a6 6 0 0 0-12 0c0 7-3 7-3 9h18c0-2-3-2-3-9M9 21h6"/></svg><span></span>';
 const label=bell.querySelector('span');header.append(bell);
 let state={unread:0,items:[]},reg=null,key=null,dialog=null,timer=null,stopped=false,showFlight=false;
 const supported='serviceWorker' in navigator&&'PushManager' in window&&'Notification' in window;
 const ios=/iPad|iPhone|iPod/.test(navigator.userAgent)||(navigator.platform==='MacIntel'&&navigator.maxTouchPoints>1);
 const standalone=()=>window.matchMedia('(display-mode: standalone)').matches||navigator.standalone===true;
 const updateLabel=()=>{label.textContent=state.unread?String(state.unread):'';label.hidden=!state.unread;bell.setAttribute('aria-label',`${t('title')}${state.unread?' ('+state.unread+')':''}`);};updateLabel();
 function badge(){if('setAppBadge' in navigator){const work=state.unread?navigator.setAppBadge(state.unread):navigator.clearAppBadge();work.catch(()=>{});}}
 async function refresh(){if(stopped||document.hidden)return;try{state=checked(await db.rpc('hub_notifications'));updateLabel();badge();}catch{/* Keep the workspace available during a notification outage. */}}
 async function setup(){if(!supported||ios&&!standalone())return;try{reg=await navigator.serviceWorker.register('/hub-sw.js',{scope:'/'});await navigator.serviceWorker.ready;key=checked(await db.rpc('hub_push_key'));}catch{reg=null;}}
 async function unsubscribe(){if(!reg)return;const sub=await reg.pushManager.getSubscription();if(sub){checked(await db.rpc('hub_push_unsubscribe',{p_endpoint:sub.endpoint}));await sub.unsubscribe();}await navigator.clearAppBadge?.().catch(()=>{});}
 const routes={mail:'#crm/inbox',quote:'#module/quote-requests.html',access:'#module/document-admin.html',upload:'#documents',agreement:'#agreements'};
 async function show(){
  if(dialog){dialog.close();return;}if(showFlight||stopped)return;showFlight=true;try{await refresh();if(stopped)return;
  const opened=el('dialog');dialog=opened;dialog.className='hub-notifications-dialog';dialog.dataset.i18nSkip='';dialog.setAttribute('aria-label',t('title'));
  const top=el('div'),heading=el('h2',t('title')),close=el('button',t('close'));top.className='hub-notifications-top';close.type='button';close.onclick=()=>opened.close();top.append(heading,close);dialog.append(top);
  const status=el('p');status.setAttribute('role','status');dialog.append(status);
  const toggle=el('button',t('enable'));toggle.type='button';toggle.className='hub-push-toggle';dialog.append(toggle);
  let sub=null;if(reg)try{sub=await reg.pushManager.getSubscription();}catch{}
  if(sub)toggle.textContent=t('disable');
  toggle.onclick=async()=>{
   if(ios&&!standalone()){status.textContent=t('install');return;}
   if(!supported){status.textContent=t('install');return;}
   if(sub){toggle.disabled=true;try{await unsubscribe();sub=null;toggle.textContent=t('enable');status.textContent='';}catch{status.textContent=t('failed');}finally{toggle.disabled=false;}return;}
   if(!reg||!key){status.textContent=t('failed');return;}
   // Permission is requested only from the user's direct tap.
   const permission=Notification.requestPermission();toggle.disabled=true;
   try{if(await permission!=='granted'){status.textContent=t('denied');return;}
    const raw=atob(key.replace(/-/g,'+').replace(/_/g,'/'));const applicationServerKey=Uint8Array.from(raw,c=>c.charCodeAt(0));
    const candidate=await reg.pushManager.subscribe({userVisibleOnly:true,applicationServerKey});
    try{checked(await db.rpc('hub_push_subscribe',{p_subscription:candidate.toJSON(),p_origin:location.origin,p_language:language()}));}catch(e){await candidate.unsubscribe();throw e;}
    sub=candidate;toggle.textContent=t('disable');status.textContent=t('on');badge();
   }catch{status.textContent=t('failed');}finally{toggle.disabled=false;}
  };
  if(ios&&!standalone())status.textContent=t('install');
  if(supported&&Notification.permission==='denied')status.textContent=t('denied');
  const list=el('div');list.className='hub-notification-list';dialog.append(list);
  function draw(){list.replaceChildren();if(!state.items.length)list.append(el('p',t('empty')));for(const item of state.items){const a=el('a'),strong=el('strong',t(item.kind)),date=el('small',new Date(item.created_at).toLocaleString(language()));a.href=notificationRoute(item);a.className=item.read_at?'':'unread';a.append(strong,date);a.onclick=async e=>{e.preventDefault();try{checked(await db.rpc('hub_notification_read',{p_id:item.id}));await refresh();}catch{}if(stopped)return;opened.close();location.hash=a.hash;};list.append(a);}}
  draw();if(state.unread){const read=el('button',t('read'));read.type='button';read.onclick=async()=>{try{read.disabled=true;checked(await db.rpc('hub_notification_read'));await refresh();draw();read.remove();}catch{status.textContent=t('failed');read.disabled=false;}};dialog.append(read);}
  opened.addEventListener('close',()=>{opened.remove();if(dialog===opened)dialog=null;});document.body.append(opened);opened.showModal();}finally{showFlight=false;}
 }
 bell.onclick=()=>show().catch(()=>{});
 await Promise.allSettled([refresh(),setup()]);timer=setInterval(refresh,60000);
 document.addEventListener('visibilitychange',refresh);window.addEventListener('focus',refresh);window.addEventListener('nexora-inbox-updated',refresh);window.addEventListener('nexora-language-change',updateLabel);
 const logout=document.getElementById('logout');if(logout){const original=logout.onclick;logout.onclick=async event=>{try{await unsubscribe();}catch{/* Signing out must remain available offline. */}stopped=true;clearInterval(timer);return original?.call(logout,event);};}
 db.auth.onAuthStateChange(event=>{if(event==='SIGNED_OUT'){stopped=true;clearInterval(timer);bell.remove();dialog?.close();navigator.clearAppBadge?.().catch(()=>{});}});
}
