// First navigation and immediate source, carried in links without cookies or browser storage.
const PUBLIC_PATHS=new Set(["/", "/ar/", "/ar/contact.html", "/ar/crude-oils.html", "/ar/fertilizers-feedstocks.html", "/ar/marine-chartering.html", "/ar/performance-fluids.html", "/ar/personal-note.html", "/ar/team.html", "/base-oils.html", "/contact.html", "/crude-oils-ar.html", "/crude-oils-de.html", "/crude-oils-es.html", "/crude-oils-nl.html", "/crude-oils.html", "/de/", "/de/contact.html", "/de/crude-oils.html", "/de/fertilizers-feedstocks.html", "/de/marine-chartering.html", "/de/performance-fluids.html", "/de/personal-note.html", "/de/team.html", "/en590-diesel.html", "/energy-journey.html", "/es/", "/es/contact.html", "/es/crude-oils.html", "/es/fertilizers-feedstocks.html", "/es/marine-chartering.html", "/es/performance-fluids.html", "/es/personal-note.html", "/es/team.html", "/fertilizers-feedstocks.html", "/jet-a1.html", "/marine-chartering-ar.html", "/marine-chartering-de.html", "/marine-chartering-es.html", "/marine-chartering-journey.html", "/marine-chartering-nl.html", "/marine-chartering.html", "/nl/", "/nl/contact.html", "/nl/crude-oils.html", "/nl/fertilizers-feedstocks.html", "/nl/marine-chartering.html", "/nl/performance-fluids.html", "/nl/personal-note.html", "/nl/team.html", "/performance-fluids-ar.html", "/performance-fluids-de.html", "/performance-fluids-es.html", "/performance-fluids-nl.html", "/performance-fluids.html", "/personal-note.html", "/photos-videos.html", "/team-ar.html", "/team-de.html", "/team-es.html", "/team-nl.html", "/team.html", "/urea.html"]);
const UTM=['utm_source','utm_medium','utm_campaign','utm_content','utm_term'];
const clean=v=>typeof v==='string'&&v.length<=100&&/^[a-zA-Z0-9 ._~+\-]*$/.test(v)?v:'';
const publicPath=v=>{if(typeof v!=='string'||!v)return '';try{const u=new URL(v,'https://nexint.eu');return ['https://nexint.eu','http://127.0.0.1:8770'].includes(u.origin)&&PUBLIC_PATHS.has(u.pathname)?u.pathname:''}catch{return ''}};
const domain=v=>{try{const u=new URL(v.includes('://')?v:'https://'+v);return /^https?:$/.test(u.protocol)&&!u.username&&!u.password&&/^[a-z0-9.-]+$/.test(u.hostname)&&u.hostname.length<=150?u.hostname:''}catch{return ''}};
export function sourceContext(href,referrer=''){
 const u=new URL(href),q=u.searchParams,ref=referrer?new URL(referrer):null;
 const own=ref&&ref.origin===u.origin;
 const result={version:1,landing_page:publicPath(q.get('nx_entry')||'')||publicPath(u.href)||publicPath(own?ref.href:''),source_page:publicPath(q.get('nx_page')||'')||publicPath(own?ref.href:'')||publicPath(u.href),form_page:u.pathname,referrer_host:domain(q.get('nx_ref')||'')||(!own&&ref?domain(ref.href):'')};
 for(const k of UTM)result[k]=clean(q.get(k)||'');
 return result;
}
export function readSource(transaction){
 try{const a=JSON.parse(transaction?.attribution||'null');if(!a||a.version!==1)return null;return {version:1,landing_page:publicPath(a.landing_page),source_page:publicPath(a.source_page),form_page:/^\/[a-z-]+-quote\.html$/.test(a.form_page||'')?a.form_page:'',referrer_host:domain(a.referrer_host||''),...Object.fromEntries(UTM.map(k=>[k,clean(a[k])]))}}catch{return null}
}
export function sourceRows(transaction){const a=readSource(transaction);if(!a)return [];return [['First page',a.landing_page],['Enquiry source page',a.source_page],['Referring website',a.referrer_host||'Direct / unavailable'],['Campaign source',a.utm_source],['Campaign medium',a.utm_medium],['Campaign',a.utm_campaign],['Campaign content',a.utm_content],['Campaign term',a.utm_term],['Form',a.form_page]].filter(([,v])=>v);}
export function decorateSourceLinks(doc=document,loc=location){
 if(!PUBLIC_PATHS.has(loc.pathname))return;
 let context;try{context=sourceContext(loc.href,doc.referrer)}catch{return}
 const apply=a=>{try{const u=new URL(a.getAttribute('href'),loc.href);if(u.origin!==loc.origin||a.hasAttribute('download')||!(PUBLIC_PATHS.has(u.pathname)||/^\/[a-z-]+-quote\.html$/.test(u.pathname)))return;if(u.pathname===loc.pathname&&u.search===loc.search&&u.hash)return;
 u.searchParams.set('nx_entry',context.landing_page);u.searchParams.set('nx_page',loc.pathname);if(context.referrer_host)u.searchParams.set('nx_ref',context.referrer_host);
 for(const k of UTM)if(context[k]&&!u.searchParams.has(k))u.searchParams.set(k,context[k]);a.href=u.pathname+u.search+u.hash;}catch{}};
 for(const a of doc.querySelectorAll('a[href]'))apply(a);
 doc.addEventListener('click',e=>{const a=e.target.closest?.('a[href]');if(a)apply(a)},true);
}
