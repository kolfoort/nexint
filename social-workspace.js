import {socialText as t} from './social-i18n.js?v=20261231-social2';
import {protectForm} from './workspace-edit-guard.js?v=20261218-compose1';
import {validateSocialPost,socialLabels} from './social-core.js?v=20261231-social2';
export async function mountSocial(root,{db,member,notice}){
 const report=notice;notice=value=>report(t(value));
 if(!member.is_admin){root.textContent=t('Social Media is beschikbaar voor Management.');return;}
 const controller=new AbortController();root._socialAbort?.abort();root._socialAbort=controller;
 let posts=[],current=null,accounts=[],dirty=false,busy=false;
 if(location.hash.includes('?connection=')){const ok=location.hash.endsWith('=connected');history.replaceState(null,'','#social');notice(ok?'Instagram-autorisatie ontvangen. De verbindingsstatus wordt gecontroleerd.':'Instagram-koppeling niet afgerond. Je kunt opnieuw verbinden.');}
 const el=(tag,text,cls)=>{const n=document.createElement(tag);if(text!==undefined)n.textContent=t(text);if(cls)n.className=cls;return n;};
 const check=r=>{if(r.error)throw Error(r.error.message||'Aanvraag niet afgerond');return r.data;};
 const call=async(body)=>{const session=check(await db.auth.getSession()).session;if(!session)throw Error('Log opnieuw in.');return check(await db.functions.invoke('social-publish',{body,headers:{'x-portal-authorization':'Bearer '+session.access_token}}));};
 const heading=el('h1','Social Media'),intro=el('p','Maak en beheer berichten voor Instagram en LinkedIn.','lead'),status=el('div',undefined,'social-accounts'),toolbar=el('div',undefined,'social-toolbar'),layout=el('div',undefined,'social-grid'),list=el('section',undefined,'panel'),editor=el('section',undefined,'panel');
 root.append(heading,intro,status,toolbar,layout);layout.append(list,editor);
 const button=(text,run,secondary=false)=>{const b=el('button',text,secondary?'secondary':'');b.type='button';b.onclick=()=>Promise.resolve(run()).catch(e=>notice(e.message));return b;};
 toolbar.append(button('Nieuw bericht',()=>{if(dirty&&!confirm(t('Niet-opgeslagen wijzigingen verlaten?')))return;current=null;dirty=false;renderEditor();}));
 function renderList(){list.replaceChildren(el('h2','Berichten'));if(!posts.length)list.append(el('p','Nog geen berichten.'));for(const p of posts){const b=button((p.channel==='instagram'?'Instagram':'LinkedIn')+' · '+t(socialLabels[p.status])+'\n'+p.caption.slice(0,100),()=>{if(dirty&&!confirm(t('Niet-opgeslagen wijzigingen verlaten?')))return;current=p;dirty=false;renderEditor();},true);b.classList.add('social-post');list.append(b);}}
 function renderEditor(){
 editor.replaceChildren(el('h2',current?'Bericht bewerken':'Nieuw bericht'));const form=el('form');form.dataset.socialForm='';editor.append(form);
 const field=(title,n)=>{const label=el('label',title);label.append(n);form.append(label);return n;};
 const channel=el('select');for(const [v,t]of [['instagram','Instagram · @nexora_int'],['linkedin','LinkedIn · Nexora International']]){const o=el('option',t);o.value=v;channel.append(o);}channel.value=current?.channel||'instagram';field('Kanaal',channel);
 const caption=field('Tekst',el('textarea'));caption.rows=9;caption.value=current?.caption||'';
 const image=field('Afbeelding · openbare Nexora JPEG',el('input'));image.type='url';image.placeholder='https://nexint.eu/assets/…/foto.jpg';image.value=current?.image_url||'';
 const planned=field('Gewenst publicatiemoment · jouw lokale tijd',el('input'));planned.type='datetime-local';if(current?.planned_at){const d=new Date(current.planned_at);planned.value=new Date(d.getTime()-d.getTimezoneOffset()*60000).toISOString().slice(0,16);}
 form.append(el('p','Een datum bewaart je planning. Automatisch publiceren wordt pas actief nadat de koppelingen en publicatiewerker zijn geactiveerd.','social-note'));
 const rights=el('input');rights.type='checkbox';rights.checked=!!current?.rights_confirmed;field('Ik mag deze tekst en afbeelding namens Nexora publiceren.',rights);
 const preview=el('section',undefined,'social-preview');preview.setAttribute('aria-label','Voorbeeld');form.append(preview);
 const data=()=>validateSocialPost({channel:channel.value,caption:caption.value,image_url:image.value,planned_at:planned.value?new Date(planned.value).toISOString():null,rights_confirmed:rights.checked});
 const refresh=()=>{preview.replaceChildren(el('strong',channel.value==='instagram'?'@nexora_int':'Nexora International'),el('p',caption.value));try{const p=validateSocialPost({channel:channel.value,caption:caption.value||'Voorbeeld',image_url:image.value||'',rights_confirmed:false});if(p.image_url){const img=el('img');img.src=p.image_url;img.alt='Gekozen afbeelding';preview.append(img);}}catch{};};
 const save=async()=>{if(busy)return;busy=true;try{const p=data(),id=check(await db.rpc('social_save',{p_id:current?.id||null,p_revision:current?.revision||null,p_post:p}));posts=check(await db.rpc('social_posts'));current=posts.find(p=>p.id===id);dirty=false;form.dataset.dirty='false';renderList();renderEditor();notice('Concept opgeslagen. Er is niets gepubliceerd.');return current;}finally{busy=false;}};
 const actions=el('div',undefined,'social-toolbar'),saveButton=button('Concept opslaan',save);actions.append(saveButton);
 const publish=button('Publiceren',async()=>{if(dirty)throw Error('Sla de wijzigingen eerst op en controleer het voorbeeld.');if(!current)throw Error('Sla het concept eerst op.');if(!confirm(t('Dit bericht openbaar publiceren op ')+(current.channel==='instagram'?'@nexora_int':'Nexora International op LinkedIn')+'?'))return;busy=true;publish.disabled=true;try{await call({action:'publish',id:current.id,revision:current.revision,confirm:true});await load();notice('Publicatie bevestigd door het platform.');}finally{busy=false;}});
 publish.disabled=!current||!accounts.find(a=>a.channel===channel.value)?.configured||!['draft','planned'].includes(current?.status);actions.append(publish);form.append(actions);
 if(current&&!['draft','planned'].includes(current.status)){for(const n of [channel,caption,image,planned,rights,saveButton])n.disabled=true;form.append(el('p',t(socialLabels[current.status])));}
 if(current?.permalink){const a=el('a','Bekijk publicatie');a.href=current.permalink;a.target='_blank';a.rel='noopener noreferrer';form.append(a);}
 form.oninput=()=>{dirty=true;form.dataset.dirty='true';publish.disabled=true;refresh();};form.onsubmit=e=>{e.preventDefault();save().catch(e=>notice(e.message));};refresh();protectForm(form);
 }
 async function load(){posts=check(await db.rpc('social_posts'));if(controller.signal.aborted)return;try{accounts=(await call({action:'status'})).accounts||[];}catch{accounts=[];}status.replaceChildren();for(const [channel,name]of [['instagram','@nexora_int'],['linkedin','Nexora International']]){const a=accounts.find(a=>a.channel===channel),card=el('div',undefined,'social-account');card.append(el('p',name+' · '+t(a?.configured?'Verbonden':'Nog niet verbonden')));if(channel==='instagram'){const connect=button(a?.configured?'Opnieuw verbinden':'Instagram verbinden',async()=>{if(dirty&&!confirm(t('Niet-opgeslagen wijzigingen verlaten?')))return;const result=await call({action:'connect'});const u=new URL(result.url);if(u.origin!=='https://www.facebook.com'||u.pathname!=='/dialog/oauth')throw Error('Ongeldige aanmeldlink.');location.assign(u.href);},true);connect.disabled=!a?.canConnect;card.append(connect);if(a?.expiresAt)card.append(el('small',t('Geldig tot ')+new Date(a.expiresAt).toLocaleDateString()));}else if(!a?.configured)card.append(el('small','Publicatietoegang is aangevraagd bij LinkedIn.'));status.append(card);}renderList();renderEditor();}
 await load();
}
