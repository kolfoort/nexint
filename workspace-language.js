import {getLanguage,setLanguage,portalLanguages} from './portal-language.js?v=20261205-languagefix1';
import {workspaceTranslation,workspaceLanguageCodes} from './workspace-i18n.js?v=20261208-documents-menu1';
import {workspaceFlags} from './workspace-flags.js?v=20261205-admin2';
const originals=new WeakMap(),attributes=new WeakMap();
export function applyWorkspaceLanguage(){
 const lang=getLanguage();window.nexoraWorkspaceLanguage=lang;document.documentElement.lang=lang;document.documentElement.dir=lang==='ar'?'rtl':'ltr';
 const walker=document.createTreeWalker(document.body,document.defaultView.NodeFilter.SHOW_TEXT);let n;
 while(n=walker.nextNode()){
  if(!n.parentElement||n.parentElement.closest('script,style,noscript,textarea,input,pre,[data-workspace-raw],[data-workspace-language],#identity'))continue;
  const previous=originals.get(n),source=previous&&n.data===previous.rendered?previous.source:n.data,rendered=workspaceTranslation(source,lang);
  originals.set(n,{source,rendered});if(n.data!==rendered)n.data=rendered;
 }
 for(const e of document.querySelectorAll('[aria-label]:not([data-workspace-language] *)')){if(e.closest('[data-workspace-language]'))continue;const previous=attributes.get(e),value=e.getAttribute('aria-label'),source=previous&&value===previous.rendered?previous.source:value,rendered=workspaceTranslation(source,lang);attributes.set(e,{source,rendered});if(value!==rendered)e.setAttribute('aria-label',rendered)}
 document.querySelectorAll('iframe.module-frame,iframe.central-billing-frame').forEach(frame=>{
  const heading=document.querySelector('.module-toolbar h1');if(heading)frame.title=heading.textContent;
  frame.contentWindow?.postMessage({type:'nexora-workspace:language',language:lang},location.origin);
 });
}
export function initializeWorkspaceLanguage({db,notice}){
 const widget=document.createElement('div');widget.dataset.workspaceLanguage='';widget.className='workspace-language';widget.dir='ltr';
 const toggle=document.createElement('button');toggle.type='button';toggle.className='secondary language-toggle';toggle.setAttribute('aria-haspopup','menu');toggle.setAttribute('aria-expanded','false');
 const popup=document.createElement('div');popup.className='workspace-language-options';popup.setAttribute('role','menu');popup.hidden=true;
 const open=value=>{popup.hidden=!value;toggle.setAttribute('aria-expanded',String(value))};
 const choices=[];
 function update(){const lang=getLanguage();toggle.innerHTML=workspaceFlags[lang]+'<span>'+lang.toUpperCase()+'</span><span aria-hidden="true">⌄</span>';toggle.setAttribute('aria-label',workspaceTranslation('Taal',lang));for(const b of choices)b.setAttribute('aria-checked',String(b.dataset.language===lang))}
 for(const [code,label]of portalLanguages){const b=document.createElement('button');b.type='button';b.dataset.language=code;b.setAttribute('role','menuitemradio');b.innerHTML=workspaceFlags[code];const name=document.createElement('span');name.textContent=label;b.append(name);b.onclick=async()=>{
  choices.forEach(x=>x.disabled=true);try{const result=await db.rpc('save_my_portal_language',{p_language:code});if(result.error)throw result.error;setLanguage(code);open(false);toggle.focus()}catch{notice(workspaceTranslation('Taal opslaan mislukt. Probeer opnieuw.',getLanguage()))}finally{choices.forEach(x=>x.disabled=false)}
 };choices.push(b);popup.append(b)}
 toggle.onclick=()=>open(popup.hidden);toggle.onkeydown=event=>{if(event.key==='ArrowDown'){event.preventDefault();open(true);choices[0].focus()}};
 widget.onkeydown=event=>{if(event.key==='Escape'){open(false);toggle.focus()}if(['ArrowDown','ArrowUp'].includes(event.key)&&choices.includes(document.activeElement)){event.preventDefault();const n=choices.indexOf(document.activeElement);choices[(n+(event.key==='ArrowDown'?1:-1)+choices.length)%choices.length].focus()}};
 widget.append(toggle,popup);document.getElementById('logout').before(widget);document.addEventListener('click',event=>{if(!widget.contains(event.target))open(false)});
 window.addEventListener('nexora-language-change',()=>{update();applyWorkspaceLanguage()});update();
 let pending=false;const observer=new MutationObserver(()=>{if(pending)return;pending=true;queueMicrotask(()=>{pending=false;applyWorkspaceLanguage()})});observer.observe(document.getElementById('view'),{subtree:true,childList:true,characterData:true});
 const statusObserver=new MutationObserver(()=>applyWorkspaceLanguage());statusObserver.observe(document.getElementById('status'),{childList:true,characterData:true,subtree:true});
 applyWorkspaceLanguage();return {apply:applyWorkspaceLanguage,receive:()=>applyWorkspaceLanguage()};
}
