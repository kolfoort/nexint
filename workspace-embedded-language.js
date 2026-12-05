import {getLanguage} from './portal-language.js?v=20261205-languagefix1';
import {workspaceTranslation} from './workspace-i18n.js?v=20261205-admin2';
// Reuse existing English document policy. Translate interface text only.
const sources=new WeakMap();let pending=false;
function apply(){
 const lang=getLanguage(),walker=document.createTreeWalker(document.body,NodeFilter.SHOW_TEXT);let n;
 while(n=walker.nextNode()){
  if(!n.parentElement||n.parentElement.closest('header,footer,script,style,noscript,textarea,input,pre,canvas,strong,[data-contract-content],[data-i18n-skip],[data-workspace-raw],#nda-section,#client-file-title,#file-company-name,#account,#company-profile-summary,.card h2'))continue;
  const previous=sources.get(n),source=previous&&n.data===previous.rendered?previous.source:n.data,rendered=workspaceTranslation(source,lang);
  sources.set(n,{source,rendered});if(n.data!==rendered)n.data=rendered;
 }
}
function boot(){apply();new MutationObserver(()=>{if(pending)return;pending=true;queueMicrotask(()=>{pending=false;apply()})}).observe(document.body,{subtree:true,childList:true,characterData:true});window.addEventListener('nexora-language-change',apply)}
if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',boot,{once:true});else boot();
