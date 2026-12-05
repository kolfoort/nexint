import {billingLanguages,billingText} from './copy.js?v=20261205-finance-round1';
let language='nl';
try{language=(window.parent!==window?window.parent.nexoraWorkspaceLanguage:null)||localStorage.getItem('nexora-portal-language')||'nl'}catch{}
if(!billingLanguages.includes(language))language='en';
const original=new WeakMap();
const protectedSelectors='[data-billing-raw],input,textarea,script,style,pre,canvas,.invoice-lines,.invoice-details > div:first-child,.client-card h3,.client-card p,.project-row h3,.project-row p,.selection-item small,.timer-card > p';
export const getBillingLanguage=()=>language;
export const getBillingLocale=()=>({nl:'nl-NL',en:'en-GB',de:'de-DE',es:'es-ES',ar:'ar-AE'}[language]||'en-GB');
export const translateBilling=text=>billingText(String(text),language);
function translateNode(node){
 const parent=node.parentElement;if(!parent||parent.closest(protectedSelectors))return;
 if(parent.closest('tbody')&&!parent.closest('button,.status'))return;
 if(parent.closest('option')&&/^\d+$/.test(parent.closest('option').value))return;
 const previous=original.get(node),source=previous&&node.data===previous.rendered?previous.source:node.data;
 const rendered=translateBilling(source);if(node.data!==rendered)node.data=rendered;original.set(node,{source,rendered});
}
export function applyBillingLanguage(){
 document.documentElement.lang=language;document.documentElement.dir=language==='ar'?'rtl':'ltr';
 const walker=document.createTreeWalker(document.body,NodeFilter.SHOW_TEXT);while(walker.nextNode())translateNode(walker.currentNode);
 for(const el of document.querySelectorAll('[aria-label],[placeholder],[title]')){
  if(el.closest(protectedSelectors)&&!el.matches('input,textarea'))continue;
  for(const name of ['aria-label','placeholder','title'])if(el.hasAttribute(name)){
   let saved=original.get(el)||{};const current=el.getAttribute(name),prev=saved[name],source=prev&&current===prev.rendered?prev.source:current,rendered=translateBilling(source);
   if(current!==rendered)el.setAttribute(name,rendered);saved[name]={source,rendered};original.set(el,saved);
  }
 }
}
export function setBillingLanguage(next){if(!billingLanguages.includes(next))return;language=next;applyBillingLanguage()}
window.addEventListener('message',event=>{if(window.parent!==window&&event.origin===location.origin&&event.source===window.parent&&event.data?.type==='nexora-workspace:language')setBillingLanguage(event.data.language)});
window.BillingI18n={text:translateBilling,locale:getBillingLocale,apply:applyBillingLanguage};
let queued=false;const observer=new MutationObserver(()=>{if(queued)return;queued=true;queueMicrotask(()=>{queued=false;applyBillingLanguage()})});
observer.observe(document.body,{subtree:true,childList:true,characterData:true});applyBillingLanguage();
