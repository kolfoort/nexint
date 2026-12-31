import {prepareSocialImage} from './social-image-input.js?v=20261231-social4';
import {socialText as t} from './social-i18n.js?v=20261231-social4';
import {protectForm,hasUnsavedChanges} from './workspace-edit-guard.js?v=20261218-compose1';
import {validateSocialPost} from './social-core.js?v=20261231-social4';

export async function mountSocial(root,{db,member,notice:report}){
 root._socialAbort?.abort();root.replaceChildren();
 if(!member.is_admin){root.textContent=t('Social Media is beschikbaar voor Management.');return;}
 const controller=new AbortController();root._socialAbort=controller;root.dataset.socialRoot='';
 const notice=text=>report(t(text));
 let posts=[],accounts=[],scheduler=false,current=null,mode='planning',previousMode='planning',calendar=false,month=null,dirty=false,busy=false,channelFilter='all',previewRevision=0;
 const mediaPreviews=new Map();
 const locale=()=>document.documentElement.lang==='nl'?'nl-NL':'en-GB';
 const formatDate=(value,options)=>new Date(value).toLocaleDateString(locale(),options);
 const time=value=>new Date(value).toLocaleTimeString(locale(),{hour:'2-digit',minute:'2-digit'});
 const timezone=Intl.DateTimeFormat().resolvedOptions().timeZone;
 const label={draft:'Concept',planned:'Nog goedkeuren',scheduled:'Automatisch ingepland',publishing:'Publicatie wordt verwerkt',published:'Gepubliceerd',uncertain:'Uitkomst controleren',failed:'Niet gepubliceerd'};
 const el=(tag,text,cls)=>{const n=document.createElement(tag);if(text!==undefined)n.textContent=t(text);if(cls)n.className=cls;return n;};
 const check=r=>{if(r.error)throw Error(r.error.message||'Aanvraag niet afgerond');return r.data;};
 const call=async(body)=>{const session=check(await db.auth.getSession()).session;if(!session)throw Error(t('Log opnieuw in.'));return check(await db.functions.invoke('social-publish',{body,headers:{'x-portal-authorization':'Bearer '+session.access_token}}));};
 const button=(text,run,cls='secondary')=>{const b=el('button',text,cls);b.type='button';b.onclick=()=>Promise.resolve(run()).catch(e=>notice(e.message));return b;};
 const accountName=channel=>channel==='instagram'?'Instagram · @nexora_int':'LinkedIn · Nexora International';
 const badge=status=>el('span',label[status]||status,'social-badge is-'+status);
 const title=p=>p.caption.split('\n').find(s=>s.trim())?.slice(0,120)||t('Nieuw bericht');
 const inGroup=(p,group)=>group==='planning'?['scheduled','publishing'].includes(p.status):group==='drafts'?['draft','planned'].includes(p.status):group==='published'?p.status==='published':['uncertain','failed'].includes(p.status);
 const sorted=items=>[...items].sort((a,b)=>Date.parse(a.planned_at||a.created_at||0)-Date.parse(b.planned_at||b.created_at||0));
 const canLeave=()=>{if(busy){notice('Wacht tot de huidige handeling is afgerond.');return false;}return !(dirty||hasUnsavedChanges(root))||confirm(t('Niet-opgeslagen wijzigingen verlaten?'));};
 const source=async value=>{if(!value.startsWith('nexora-media:'))return value;if(!mediaPreviews.has(value))mediaPreviews.set(value,call({action:'preview',image_url:value}).then(r=>r.preview_url).catch(e=>{mediaPreviews.delete(value);throw e;}));return mediaPreviews.get(value);};
 function addImage(container,value,alt,cls){
  const image=el('img',undefined,cls);image.alt=alt;image.loading='lazy';container.append(image);
  source(value).then(url=>{if(!controller.signal.aborted&&image.isConnected)image.src=url;}).catch(()=>{image.replaceWith(el('span','Afbeelding niet beschikbaar','social-image-missing'));});
  image.onerror=async()=>{image.onerror=null;mediaPreviews.delete(value);try{image.src=await source(value);}catch{image.replaceWith(el('span','Afbeelding niet beschikbaar','social-image-missing'));}};
  return image;
 }
 function openEditor(post){if(!canLeave())return;previousMode=mode==='editor'?previousMode:mode;current=post;dirty=false;mode='editor';render();root.querySelector('[data-editor-heading]')?.focus({preventScroll:true});root.scrollIntoView?.({block:'start'});}
 function closeEditor(){if(!canLeave())return;dirty=false;current=null;mode=previousMode;render();}
 function render(){
  if(controller.signal.aborted)return;root.replaceChildren();
  const head=el('div',undefined,'social-heading'),copy=el('div');copy.append(el('h1','Social Media'),el('p',mode==='editor'?'Bekijk je bericht, controleer het voorbeeld en kies wat je ermee wilt doen.':'Je publicaties, overzichtelijk op één plek.','social-subtitle'));head.append(copy);
  head.append(mode==='editor'?button('Terug naar overzicht',closeEditor):button('Nieuw bericht',()=>openEditor(null),'social-primary'));root.append(head);
  if(mode==='editor'){renderEditor();return;}
  const connection=el('div',undefined,'social-connection-strip');
  for(const [key,name]of [['instagram','Instagram'],['linkedin','LinkedIn']]){const ok=accounts.find(a=>a.channel===key)?.configured;connection.append(el('span',name+' · '+t(ok?'Verbonden':key==='linkedin'?'In afwachting':'Niet verbonden'),'social-connection '+(ok?'connected':'pending')));}
  root.append(connection);
  const tabs=el('div',undefined,'social-tabs');tabs.setAttribute('role','group');tabs.setAttribute('aria-label',t('Berichten filteren'));
  const groups=[['planning','Planning'],['drafts','Concepten'],['published','Gepubliceerd']];if(posts.some(p=>inGroup(p,'attention')))groups.push(['attention','Aandacht nodig']);groups.push(['channels','Kanalen']);
  for(const [key,text]of groups){const count=key==='channels'?null:posts.filter(p=>inGroup(p,key)).length;const b=button(text,()=>{mode=key;render();},key===mode?'active':'');b.dataset.socialTab=key;b.setAttribute('aria-pressed',String(key===mode));if(count!==null)b.append(el('span',String(count),'social-tab-count'));tabs.append(b);}root.append(tabs);
  if(mode==='channels'){renderChannels();return;}
  const body=el('section',undefined,'social-overview panel');root.append(body);
  const bar=el('div',undefined,'social-section-heading'),heading=el('div');
  heading.append(el('h2',mode==='planning'?'Ingeplande berichten':mode==='drafts'?'Concepten':mode==='published'?'Gepubliceerde berichten':'Controleer deze berichten'));
  heading.append(el('p',mode==='planning'?(scheduler?'Wordt automatisch gepubliceerd op het getoonde tijdstip.':'Automatische planning niet actief'):mode==='drafts'?'Concepten worden niet gepubliceerd totdat je ze goedkeurt.':mode==='published'?'Bevestigde publicaties op je sociale kanalen.':'Controleer eerst het platform voordat je opnieuw publiceert.','social-note'));bar.append(heading);
  const tools=el('div',undefined,'social-list-tools');const filter=el('select');filter.setAttribute('aria-label',t('Kanaal filteren'));
  for(const [value,text]of [['all','Alle kanalen'],['instagram','Instagram'],['linkedin','LinkedIn']]){const o=el('option',text);o.value=value;filter.append(o);}filter.value=channelFilter;filter.onchange=()=>{channelFilter=filter.value;render();};tools.append(filter);
  if(mode==='planning'){const toggle=el('div',undefined,'social-view-toggle');for(const [text,value]of [['Lijst',false],['Kalender',true]]){const b=button(text,()=>{calendar=value;render();},calendar===value?'active':'secondary');b.setAttribute('aria-pressed',String(calendar===value));toggle.append(b);}tools.append(toggle);}bar.append(tools);body.append(bar);
  const items=sorted(posts.filter(p=>inGroup(p,mode)&&(channelFilter==='all'||p.channel===channelFilter)));if(mode==='published')items.reverse();
  if(mode==='planning'&&calendar){renderCalendar(body,items);return;}
  body.append(el('p',t('Tijden in ')+timezone,'social-timezone'));
  if(!items.length){const empty=el('div',undefined,'social-empty');empty.append(el('h3',mode==='planning'?'Nog geen berichten ingepland':mode==='drafts'?'Geen concepten':'Geen berichten in dit overzicht'),el('p',mode==='planning'?'Maak een bericht en keur het goed om het automatisch te publiceren.':'Je berichten verschijnen hier zodra ze deze status hebben.'));if(mode==='planning'||mode==='drafts')empty.append(button('Nieuw bericht',()=>openEditor(null),'social-primary'));body.append(empty);return;}
  const list=el('div',undefined,'social-post-list');for(const p of items)list.append(postCard(p));body.append(list);
 }
 function postCard(p){
  const row=button('',()=>openEditor(p),'social-post-card');row.dataset.postId=p.id;row.setAttribute('aria-label',t('Bekijk bericht')+': '+title(p));
  const picture=el('span',undefined,'social-post-picture');if(p.image_url)addImage(picture,p.image_url,title(p));else picture.append(el('span','Tekstbericht'));row.append(picture);
  const date=el('span',undefined,'social-post-date');if(p.planned_at){date.append(el('strong',formatDate(p.planned_at,{day:'numeric',month:'short'})),el('span',time(p.planned_at)));}else date.append(el('span','Geen datum'));row.append(date);
  const content=el('span',undefined,'social-post-copy');content.append(el('span',accountName(p.channel),'social-post-channel'),el('strong',title(p),'social-post-title'),badge(p.status));row.append(content,el('span',mode==='drafts'?'Bewerken':'Bekijken','social-post-open'));return row;
 }
 function renderCalendar(container,items){
  if(!month){const first=items.find(p=>p.planned_at&&Date.parse(p.planned_at)>=Date.now());const d=first?new Date(first.planned_at):new Date();month=new Date(d.getFullYear(),d.getMonth(),1);}
  const bar=el('div',undefined,'social-calendar-toolbar');bar.append(button('Vorige maand',()=>{month=new Date(month.getFullYear(),month.getMonth()-1,1);render();}),el('h3',formatDate(month,{month:'long',year:'numeric'})),button('Volgende maand',()=>{month=new Date(month.getFullYear(),month.getMonth()+1,1);render();}));container.append(bar,el('p',t('Tijden in ')+timezone,'social-timezone'));
  const grid=el('div',undefined,'social-calendar');const start=new Date(month);start.setDate(1-((start.getDay()+6)%7));
  for(let i=0;i<42;i++){const day=new Date(start);day.setDate(start.getDate()+i);const end=new Date(day);end.setDate(day.getDate()+1);const matches=items.filter(p=>p.planned_at&&Date.parse(p.planned_at)>=day.getTime()&&Date.parse(p.planned_at)<end.getTime());const cell=el('section',undefined,'social-day'+(matches.length?' has-posts':'')+(day.getMonth()!==month.getMonth()?' outside-month':''));cell.append(el('h4',formatDate(day,{weekday:'short',day:'numeric'})));for(const p of matches){const b=button('',()=>openEditor(p),'social-calendar-post');b.append(el('strong',time(p.planned_at)),el('span',title(p)),badge(p.status));cell.append(b);}grid.append(cell);}container.append(grid);
  if(!items.some(p=>p.planned_at&&new Date(p.planned_at).getMonth()===month.getMonth()&&new Date(p.planned_at).getFullYear()===month.getFullYear()))container.append(el('p','Deze maand zijn er geen berichten ingepland.','social-note'));
 }
 function renderChannels(){
  const wrap=el('div',undefined,'social-channels');root.append(wrap);
  for(const [key,name]of [['instagram','@nexora_int'],['linkedin','Nexora International']]){const a=accounts.find(a=>a.channel===key),card=el('section',undefined,'panel social-channel-card');card.append(el('p',key==='instagram'?'Instagram':'LinkedIn','social-note'),el('h2',name),el('span',a?.configured?'Verbonden':key==='linkedin'?'In afwachting':'Niet verbonden','social-channel-state '+(a?.configured?'connected':'pending')));
   if(key==='instagram'){if(a?.expiresAt)card.append(el('p',t('Geldig tot ')+formatDate(a.expiresAt,{day:'numeric',month:'long',year:'numeric'})));card.append(el('p','Berichten worden alleen op dit gekoppelde account gepubliceerd.'));const connect=button(a?.configured?'Opnieuw verbinden':'Instagram verbinden',async()=>{const result=await call({action:'connect'});const u=new URL(result.url);if(u.origin!=='https://www.facebook.com'||u.pathname!=='/dialog/oauth')throw Error(t('Ongeldige aanmeldlink.'));location.assign(u.href);});connect.disabled=!a?.canConnect;card.append(connect);}else if(!a?.configured)card.append(el('p','Publicatietoegang is aangevraagd bij LinkedIn.'));wrap.append(card);}
  const info=el('section',undefined,'panel social-scheduler-info');info.append(el('h2',scheduler?'Automatische planning actief':'Automatische planning niet actief'),el('p',scheduler?'Goedgekeurde berichten worden door de server gepubliceerd. Je hoeft de Hub niet open te houden.':'Nieuwe automatische publicaties kunnen nu niet worden ingepland.'));root.append(info);
 }
 function renderEditor(){
  const locked=current&&!['draft','planned'].includes(current.status),isScheduled=current?.status==='scheduled';
  const frame=el('div',undefined,'social-editor'+(locked?' is-readonly':''));root.append(frame);
  const banner=el('section',undefined,'social-editor-state '+(isScheduled?'scheduled':''));banner.append(badge(current?.status||'draft'));
  if(current?.planned_at)banner.append(el('strong',formatDate(current.planned_at,{day:'numeric',month:'long',year:'numeric'})+' · '+time(current.planned_at)+' · '+timezone));
  banner.append(el('p',isScheduled?'Dit bericht wordt automatisch gepubliceerd. Trek de planning in voordat je de inhoud wijzigt.':current?.status==='published'?'Dit bericht is gepubliceerd en kan hier niet meer worden gewijzigd.':'Sla je concept op en keur het daarna goed voor automatische publicatie.'));
  if(isScheduled)banner.append(button('Planning intrekken en bewerken',async()=>{if(!confirm(t('De automatische planning intrekken om dit bericht te bewerken?')))return;await call({action:'unschedule',id:current.id,revision:current.revision});await load();render();notice('Planning ingetrokken. Het bericht wordt niet automatisch geplaatst.');}));frame.append(banner);
  const columns=el('div',undefined,'social-editor-columns'),editor=el('section',undefined,'panel social-edit-panel'),previewPanel=el('section',undefined,'panel social-preview-panel');columns.append(editor,previewPanel);frame.append(columns);
  const h=el('h2',current?(locked?'Bericht bekijken':'Bericht bewerken'):'Nieuw bericht');h.tabIndex=-1;h.dataset.editorHeading='';editor.append(h);
  const form=el('form');form.dataset.socialForm='';editor.append(form);
  const field=(title,n)=>{const l=el('label',title);l.append(n);form.append(l);return n;};
  const channel=el('select');for(const key of ['instagram','linkedin']){const o=el('option',accountName(key));o.value=key;channel.append(o);}channel.value=current?.channel||'instagram';field('Kanaal',channel);
  const caption=field('Tekst',el('textarea'));caption.rows=8;caption.value=current?.caption||'';if(locked){caption.hidden=true;caption.parentElement.append(el('div',caption.value,'social-readonly-caption'));}
  const upload=field(current?.image_url?'Afbeelding vervangen':'Afbeelding toevoegen',el('input'));upload.type='file';upload.accept='image/jpeg,image/png,image/webp';
  const imageNote=el('p','JPEG, PNG of WebP. Je beeld wordt voorbereid als JPEG en blijft privé tot publicatie.','social-note');form.append(imageNote);
  const image=el('input');image.type='text';image.value=current?.image_url||'';image.placeholder='https://nexint.eu/assets/…/foto.jpg';
  const advanced=el('details',undefined,'social-image-link');advanced.append(el('summary','Afbeeldingslink gebruiken'));const imageLabel=el('label','Afbeeldingsverwijzing');imageLabel.append(image);advanced.append(imageLabel);form.append(advanced);if(image.value.startsWith('nexora-media:')){image.readOnly=true;advanced.hidden=true;}
  const remove=button('Afbeelding verwijderen',()=>{image.value='';image.readOnly=false;advanced.hidden=false;upload.value='';markDirty();refresh();});remove.hidden=!image.value;form.append(remove);
  const planned=field('Publicatiedatum en tijd',el('input'));planned.type='datetime-local';if(current?.planned_at){const d=new Date(current.planned_at);planned.value=new Date(d.getTime()-d.getTimezoneOffset()*60000).toISOString().slice(0,16);}form.append(el('p',t('Tijden in ')+timezone,'social-note'));
  const rights=el('input');rights.type='checkbox';rights.checked=!!current?.rights_confirmed;field('Ik mag deze tekst en afbeelding namens Nexora publiceren.',rights).parentElement.classList.add('social-rights');
  previewPanel.append(el('h2',locked?'Afbeelding bij dit bericht':'Voorbeeld van je bericht'));const preview=el('section',undefined,'social-preview');preview.setAttribute('aria-label',t('Voorbeeld'));previewPanel.append(preview);if(!locked)previewPanel.append(el('p','Zo komen beeld en tekst samen. De uiteindelijke weergave kan per platform verschillen.','social-note'));
  const actions=el('div',undefined,'social-editor-actions'),saveButton=button('Concept opslaan',save,'secondary'),schedule=button('Goedkeuren en inplannen',async()=>{if(dirty||!current)throw Error(t('Sla de wijzigingen eerst op en controleer het voorbeeld.'));if(!current.planned_at||!current.rights_confirmed)throw Error(t('Kies een datum en bevestig de gebruiksrechten.'));if(!confirm(t('Dit bericht automatisch publiceren op ')+new Date(current.planned_at).toLocaleString(locale())+' ('+timezone+')?'))return;await perform(async()=>{await call({action:'schedule',id:current.id,revision:current.revision,confirm:true});await load();dirty=false;current=null;mode='planning';busy=false;render();notice('Bericht goedgekeurd en automatisch ingepland.');});},'social-primary');actions.append(saveButton,schedule);if(!locked)form.append(actions);
  const direct=el('details',undefined,'social-direct-publish');direct.append(el('summary','Meer publicatieopties'));const publish=button('Publiceren',async()=>{if(dirty||!current)throw Error(t('Sla de wijzigingen eerst op en controleer het voorbeeld.'));if(!confirm(t('Dit bericht openbaar publiceren op ')+accountName(current.channel)+'?'))return;await perform(async()=>{await call({action:'publish',id:current.id,revision:current.revision,confirm:true});await load();dirty=false;current=null;mode='published';busy=false;render();notice('Publicatie bevestigd door het platform.');});});direct.append(el('p','Direct publiceren plaatst het bericht nu, zonder op de gekozen datum te wachten.','social-note'),publish);if(!locked)form.append(direct);
  if(current?.permalink){const a=el('a','Bekijk publicatie');a.href=current.permalink;a.target='_blank';a.rel='noopener noreferrer';previewPanel.append(a);}
  function updateActions(){const ready=!!current&&!dirty&&!busy&&current.rights_confirmed&&accounts.some(a=>a.channel===channel.value&&a.configured)&&['draft','planned'].includes(current.status);publish.disabled=!ready;schedule.disabled=!ready||!scheduler||!current?.planned_at;saveButton.disabled=busy||locked;for(const field of [upload,channel,caption,image,planned,rights,remove])field.disabled=busy||locked;}
  function markDirty(){dirty=true;form.dataset.dirty='true';updateActions();}
  async function perform(task){if(busy)return;busy=true;updateActions();try{return await task();}finally{busy=false;if(form.isConnected)updateActions();}}
  async function save(){return perform(async()=>{const p=validateSocialPost({channel:channel.value,caption:caption.value,image_url:image.value,planned_at:planned.value?new Date(planned.value).toISOString():null,rights_confirmed:rights.checked});const id=check(await db.rpc('social_save',{p_id:current?.id||null,p_revision:current?.revision||null,p_post:p}));posts=check(await db.rpc('social_posts'));current=posts.find(p=>p.id===id);dirty=false;busy=false;render();notice('Concept opgeslagen. Er is niets gepubliceerd.');});}
  async function refresh(){const revision=++previewRevision;preview.replaceChildren(el('strong',channel.value==='instagram'?'@nexora_int':'Nexora International','social-preview-identity'));if(image.value){try{const p=validateSocialPost({channel:channel.value,caption:caption.value||'Voorbeeld',image_url:image.value,rights_confirmed:false});const url=await source(p.image_url);if(revision!==previewRevision||!preview.isConnected)return;const img=el('img');img.src=url;img.alt=t('Gekozen afbeelding');preview.append(img);}catch{preview.append(el('p','Afbeelding niet beschikbaar','social-note'));}}else preview.append(el('div','Voeg een afbeelding toe','social-preview-placeholder'));if(!locked)preview.append(el('p',caption.value||t('Je tekst verschijnt hier.'),'social-preview-caption'));}
  upload.onchange=async()=>{if(!upload.files?.[0]||busy)return;await perform(async()=>{const result=await call({action:'upload',data:await prepareSocialImage(upload.files[0])});image.value=result.image_url;image.readOnly=true;advanced.hidden=true;remove.hidden=false;mediaPreviews.set(result.image_url,result.preview_url);markDirty();await refresh();notice('Afbeelding toegevoegd. Sla je concept op. Er is niets gepubliceerd.');}).catch(e=>notice(e.message));};
  form.oninput=()=>{markDirty();refresh();};form.onsubmit=e=>{e.preventDefault();save().catch(e=>notice(e.message));};if(locked){for(const n of [channel,caption,upload,image,remove,planned,rights])n.disabled=true;upload.parentElement.hidden=true;imageNote.hidden=true;advanced.hidden=true;remove.hidden=true;rights.parentElement.hidden=true;}updateActions();refresh();protectForm(form);
 }
 async function load(){const id=current?.id;posts=check(await db.rpc('social_posts'));current=id?posts.find(p=>p.id===id)||null:null;if(controller.signal.aborted)return;try{const result=await call({action:'status'});accounts=result.accounts||[];scheduler=result.scheduler===true;}catch{accounts=[];scheduler=false;}}
 if(location.hash.includes('?connection=')){const ok=location.hash.endsWith('=connected');history.replaceState(null,'','#social');notice(ok?'Instagram-autorisatie ontvangen. De verbindingsstatus wordt gecontroleerd.':'Instagram-koppeling niet afgerond. Je kunt opnieuw verbinden.');}
 await load();render();
}
