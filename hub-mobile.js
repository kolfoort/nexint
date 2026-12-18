import './hub-brand.js?v=20261218-hubbrand1';
// Mobile shell and install metadata. Authentication and private data stay unchanged.
const asset=path=>new URL(path,import.meta.url).href;
function meta(name,content){let n=document.head.querySelector(`meta[name="${name}"]`);if(!n){n=document.createElement('meta');n.name=name;document.head.append(n)}n.content=content;}
meta('viewport','width=device-width, initial-scale=1, viewport-fit=cover');
meta('theme-color','#002040');meta('apple-mobile-web-app-capable','yes');
meta('apple-mobile-web-app-title','Nexora Hub');meta('apple-mobile-web-app-status-bar-style','default');
function headLink(rel,href){const selector=rel==='stylesheet'?'link[data-hub-mobile-style]':`link[rel="${rel}"]`;let n=document.head.querySelector(selector);if(!n){n=document.createElement('link');n.rel=rel;if(rel==='stylesheet')n.dataset.hubMobileStyle='';document.head.append(n)}n.href=href;return n;}
headLink('stylesheet',asset('hub-mobile.css?v=20261211-iphone1'));
headLink('apple-touch-icon',asset('assets/app/nexora-hub-icon-v1-180.png'));
const manifest=headLink('manifest',asset(location.hostname==='hub.nexint.eu'?'nexora-hub-subdomain.webmanifest?v=20261218-hubbrand1':'nexora-hub.webmanifest?v=20261218-hubbrand1'));manifest.crossOrigin='anonymous';
const lang=()=>document.documentElement.lang.split('-')[0];
const copy={en:['Menu','Close menu','Install Nexora Hub','On your iPhone, open this page in Safari. Tap …, then Share, then Add to Home Screen. Turn on Open as Web App and tap Add. Sign in with your existing account when requested.','Close'],nl:['Menu','Menu sluiten','Nexora Hub installeren','Open deze pagina op je iPhone in Safari. Tik op …, dan op Deel en vervolgens Zet op beginscherm. Schakel Open als webapp in en tik op Voeg toe. Log zo nodig in met je bestaande account.','Sluiten'],de:['Menü','Menü schließen','Nexora Hub installieren','Öffnen Sie diese Seite auf dem iPhone in Safari. Tippen Sie auf …, Teilen und Zum Home-Bildschirm. Aktivieren Sie Als Web-App öffnen und tippen Sie auf Hinzufügen. Melden Sie sich bei Bedarf mit Ihrem bestehenden Konto an.','Schließen']};
const t=i=>(copy[lang()]||copy.en)[i];
const header=document.querySelector('body>header'),side=document.querySelector('body>aside');
if(header&&side){
 side.id||='hub-main-menu';
 const toggle=document.createElement('button');toggle.type='button';toggle.className='hub-mobile-menu';toggle.dataset.i18nSkip='';toggle.setAttribute('aria-controls',side.id);
 function close(){document.body.classList.remove('hub-menu-open');toggle.setAttribute('aria-expanded','false');toggle.textContent=t(0);toggle.setAttribute('aria-label',t(0));}
 toggle.onclick=()=>{const open=!document.body.classList.contains('hub-menu-open');document.body.classList.toggle('hub-menu-open',open);toggle.setAttribute('aria-expanded',String(open));toggle.textContent=t(open?1:0);toggle.setAttribute('aria-label',t(open?1:0));};
 header.prepend(toggle);close();
 side.addEventListener('click',e=>{if(e.target.closest('a'))close();});window.addEventListener('hashchange',close);
 document.addEventListener('keydown',e=>{if(e.key==='Escape'&&document.body.classList.contains('hub-menu-open')){close();toggle.focus();}});
 const install=document.createElement('button');install.type='button';install.className='hub-install-app';install.dataset.i18nSkip='';install.textContent=t(2);
 install.onclick=()=>{const dialog=document.createElement('dialog');dialog.className='hub-install-dialog';dialog.dataset.i18nSkip='';const h=document.createElement('h2'),p=document.createElement('p'),closeButton=document.createElement('button');h.id='hub-install-title';h.textContent=t(2);p.textContent=t(3);closeButton.type='button';closeButton.textContent=t(4);dialog.setAttribute('aria-labelledby',h.id);dialog.append(h,p,closeButton);document.body.append(dialog);closeButton.onclick=()=>dialog.close();dialog.addEventListener('close',()=>dialog.remove());dialog.showModal();};
 const placeInstall=()=>{const host=document.querySelector('.hub-account-options')||side;if(!install.isConnected)host.append(install);};placeInstall();
 if(!document.querySelector('.hub-account-options')){const observer=new MutationObserver(()=>{if(document.querySelector('.hub-account-options')){document.querySelector('.hub-account-options').append(install);observer.disconnect();}});observer.observe(header,{childList:true,subtree:true});}
 const standalone=window.matchMedia('(display-mode: standalone)').matches||navigator.standalone===true;install.hidden=standalone;
 window.addEventListener('nexora-language-change',()=>{close();install.textContent=t(2);});
}
