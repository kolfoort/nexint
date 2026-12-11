/* Same-origin shell bridge. No account data, auth tokens or permissions are changed. */
(()=>{
 const assetBase=new URL('.',document.currentScript?.src||location.href);
 const privatePages=['client-files.html','documents.html','document-admin.html','company-profile.html','company-representatives.html','commission-agreements.html','spa-agreements.html','jv-agreements.html','fco-agreements.html','mcnda-agreements.html','quote-requests.html'];
 const pages=[...privatePages,'account-security.html','request-quote.html','performance-fluids-quote.html','crude-oils-quote.html','fertilizers-feedstocks-quote.html','marine-chartering-quote.html'];
 const eligible=value=>{try{const u=new URL(value,location.href);if(u.origin!==location.origin||u.username||u.password||!pages.includes(u.pathname.slice(1)))return null;if([...u.searchParams.keys()].some(k=>/^(access_token|refresh_token|token|token_hash|code|apikey|password)$/i.test(k))||/(?:access_token|refresh_token)=/i.test(u.hash))return null;return u.pathname+u.search+u.hash}catch{return null}};
 const path=eligible(location.href);if(!path)return;
 if(window.self===window.top){
  // MFA recovery and public enquiry forms must stay accessible outside the authenticated shell.
  if(privatePages.includes(location.pathname.slice(1)))location.replace('/workspace.html#module/'+encodeURIComponent(path));
  return;
 }
 try{if(parent.location.origin!==location.origin||parent.location.pathname!=='/workspace.html')return}catch{return}
 document.documentElement.classList.add('workspace-embedded');document.documentElement.dataset.workspacePage=location.pathname.slice(1).replace('.html','');
 import(new URL('workspace-embedded-language.js?v=20261205-languagefix1',assetBase).href);
 const css=document.createElement('link');css.rel='stylesheet';css.href=new URL('workspace-embedded.css?v=20261211-dossier1',assetBase).href;document.head.append(css);
 const send=(type,path)=>parent.postMessage({type:'nexora-workspace:'+type,path},location.origin);
 const ready=()=>send('ready',eligible(location.href));
 document.addEventListener('click',event=>{
  if(event.defaultPrevented||event.button!==0||event.metaKey||event.ctrlKey||event.shiftKey||event.altKey)return;
  const a=event.target.closest('a[href]');if(!a||a.hasAttribute('download'))return;
  const url=new URL(a.href,location.href);
  if(url.origin===location.origin&&url.pathname==='/workspace.html'){event.preventDefault();parent.location.hash=url.hash||'#overview';return}
  const next=eligible(a.href);if(!next)return;
  // A local anchor in the current document belongs to the existing editor.
  if(a.getAttribute('href')?.startsWith('#'))return;
  event.preventDefault();send('navigate',next);
 });
 window.addEventListener('hashchange',ready);window.addEventListener('popstate',ready);
 window.addEventListener('message',event=>{
  if(event.origin!==location.origin||event.source!==parent||event.data?.type!=='nexora-workspace:language'||!['nl','en','de','es','ar'].includes(event.data.language))return;
  import(new URL('portal-language.js?v=20261205-languagefix1',assetBase).href).then(m=>{if(m.getLanguage()!==event.data.language)m.setLanguage(event.data.language)});
 });
 window.addEventListener('nexora-language-change',()=>parent.postMessage({type:'nexora-workspace:language',language:document.documentElement.lang},location.origin));
 if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',ready,{once:true});else ready();
})();
