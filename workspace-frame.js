import {resolveWorkspaceModule,workspaceModuleHref,moduleFromHash} from './workspace-routes.js?v=20261208-documents-menu1';
export function installModuleNavigation(container){
 container.addEventListener('click',event=>{
  if(event.defaultPrevented||event.button!==0||event.metaKey||event.ctrlKey||event.shiftKey||event.altKey)return;
  const a=event.target.closest('a[href]');if(!a||a.hasAttribute('download'))return;
  const href=workspaceModuleHref(a.href,location.href);if(!href)return;
  event.preventDefault();location.hash=href;
 });
}
export function mountWorkspaceModule(root,{onReturn,onSection,onChange,onLanguage}){
 const route=moduleFromHash(location.hash,location.href);if(!route)return false;
 onSection(route.section);document.body.classList.add('is-module');
 const toolbar=document.createElement('div');toolbar.className='module-toolbar';
 const heading=document.createElement('h1');heading.textContent=route.label;
 const back=document.createElement('button');back.type='button';back.className='secondary';back.textContent='Terug naar overzicht';back.onclick=onReturn;
 toolbar.append(heading,back);
 const state=document.createElement('p');state.className='module-state';state.setAttribute('role','status');state.textContent='Onderdeel laden…';
 const frame=document.createElement('iframe');frame.className='module-frame';frame.title=route.label;frame.referrerPolicy='same-origin';
 frame.src=new URL(route.path,location.origin).href;
 frame.addEventListener('load',()=>{
  try{
   const current=frame.contentWindow.location;
   if(current.origin!==location.origin){state.textContent='Deze pagina kan niet binnen de werkruimte worden geopend.';return}
   if(current.pathname==='/client-login.html'){location.replace('client-login.html');return}
   state.textContent='';
  }catch{state.textContent='Onderdeel kan niet worden geladen. Gebruik het menu om opnieuw te openen.'}
 });
 root.append(toolbar,state,frame);
 const receive=event=>{
  if(event.origin!==location.origin||event.source!==frame.contentWindow||!frame.isConnected)return;
  if(event.data?.type==='nexora-workspace:navigate'){
   const href=workspaceModuleHref(event.data.path,location.href);if(href)location.hash=href;
  }
  if(event.data?.type==='nexora-workspace:ready'){
   const next=resolveWorkspaceModule(event.data.path,location.href);if(!next)return;
   const href=workspaceModuleHref(next.path,location.href);if(location.hash!==href)history.replaceState(null,'',href);
   heading.textContent=next.label;frame.title=next.label;onSection(next.section);state.textContent='';onChange?.();
  }
  if(event.data?.type==='nexora-workspace:language'&&['nl','en','de','es','ar'].includes(event.data.language))onLanguage?.(event.data.language);
 };
 window.addEventListener('message',receive);
 // Remove the listener when the user leaves this module, including same-origin redirects.
 const watcher=new MutationObserver(()=>{if(!frame.isConnected){window.removeEventListener('message',receive);watcher.disconnect()}});watcher.observe(root,{childList:true});
 return true;
}
