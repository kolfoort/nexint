// Preserve existing account controls and their authentication handlers.
const header=document.querySelector('body>header'),side=document.querySelector('body>aside');
if(header&&side){
 const logo=header.querySelector('a:has(img)');if(logo){logo.classList.add('hub-sidebar-brand');side.prepend(logo)}
 const identity=header.querySelector('.account-identity'),logout=header.querySelector('#logout');
 const labels={nl:['Account','Account & beveiliging'],en:['Account','Account & security'],de:['Konto','Konto & Sicherheit'],es:['Cuenta','Cuenta y seguridad'],ar:['الحساب','الحساب والأمان']};
 const menu=document.createElement('details');menu.className='hub-account-menu';menu.dataset.i18nSkip='';
 const summary=document.createElement('summary');const content=document.createElement('div');content.className='hub-account-options';
 const security=document.createElement('a');security.href='#account';
 menu.append(summary,content);if(identity)content.append(identity);content.append(security);if(logout)content.append(logout);header.append(menu);
 const crumb=document.createElement('span');crumb.className='hub-page-context';header.prepend(crumb);
 const update=()=>{const l=labels[document.documentElement.lang]||labels.en;summary.textContent=l[0]+' ▾';security.textContent=l[1];const active=side.querySelector('nav a.active');crumb.textContent=active?.textContent||document.title.split('|')[0].trim()};
 new MutationObserver(update).observe(side,{subtree:true,attributes:true,childList:true,characterData:true});window.addEventListener('hashchange',()=>{menu.open=false;update()});window.addEventListener('click',e=>{if(!menu.contains(e.target))menu.open=false});window.addEventListener('keydown',e=>{if(e.key==='Escape')menu.open=false});update();
}
