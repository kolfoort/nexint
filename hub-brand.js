// Hub identity only; account controls and message content are not modified.
const hubAssets='https://nexint.eu/assets/app/';
const wordmark=hubAssets+'nexora-hub-wordmark-v1.jpg';
function link(rel,href,type){let n=document.head.querySelector('link[rel="'+rel+'"]');if(!n){n=document.createElement('link');n.rel=rel;document.head.append(n)}if(n.getAttribute('href')!==href)n.href=href;if(type)n.type=type;}
link('icon',location.hostname==='hub.nexint.eu'?'/favicon.ico?v=20261229-hubicon2':hubAssets+'nexora-hub-favicon-v2.ico','image/x-icon');
link('apple-touch-icon',hubAssets+'nexora-hub-icon-v1-180.png');
function applyHubIdentity(){for(const img of document.querySelectorAll('body>header a img,.hub-sidebar-brand img')){img.src=wordmark;img.alt='Nexora Hub';img.width=1435;img.height=475;img.dataset.hubBrand='';}const side=document.querySelector('body>aside>.eyebrow');if(side?.textContent.trim()==='NEXORA HUB'){side.hidden=true;side.style.display='none';}}
const style=document.createElement('style');style.textContent='body>header a img[data-hub-brand],.hub-sidebar-brand img[data-hub-brand]{object-fit:contain;width:180px;max-width:100%;height:auto;max-height:76px}.hub-sidebar-brand img[data-hub-brand]{width:174px}.hub-sidebar-brand{margin-bottom:22px}@media(max-width:760px){.hub-menu-open .hub-sidebar-brand{display:block;margin-bottom:16px}.hub-menu-open .hub-sidebar-brand img[data-hub-brand]{width:160px}}';document.head.append(style);
if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',applyHubIdentity,{once:true});else applyHubIdentity();
