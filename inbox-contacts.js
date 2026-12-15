const emailPattern=/^[^\s@,;]+@[^\s@,;]+\.[^\s@,;]+$/;
const fold=value=>String(value||'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase();
export function inboxContactOptions(state){
 const contacts=new Map();
 const add=(name,email,company='',label='')=>{email=String(email||'').trim().toLowerCase();if(!emailPattern.test(email))return;const existing=contacts.get(email);const entry={name:name||company||email,email,company,label};if(!existing||existing.name===existing.email)contacts.set(email,entry);};
 for(const item of state.items||[]){if(item.archived||!['lead','contact'].includes(item.kind))continue;const d=item.data||{},company=d.company_name||(state.companies||[]).find(c=>c.id===item.company_id)?.name||'',name=d.contact_name||d.name||d.title||company;add(name,d.email,company);for(const row of d.emails||[])add(name,row.address,company,row.label);}
 for(const c of state.companies||[])if(c.access_state!=='blocked')add(c.representative||c.name,c.email,c.name);
 return [...contacts.values()].sort((a,b)=>a.name.localeCompare(b.name));
}
export function applyContactAddress(value,email){const parts=String(value||'').split(',');parts.pop();const existing=parts.map(v=>v.trim()).filter(Boolean);if(!existing.some(v=>v.toLowerCase()===email.toLowerCase()))existing.push(email);return existing.join(', ');}
let sequence=0;
export function mountInboxContacts(form,{db,signal}={}){
 if(!form)return;let pending,disposed=false;
 signal?.addEventListener('abort',()=>{disposed=true;},{once:true});
 const load=()=>pending??=(async()=>{const r=await db.rpc('crm_state');if(r.error)throw r.error;return inboxContactOptions(r.data||{});})();
 for(const input of form.querySelectorAll('input[name=to],input[name=cc],input[name=bcc]')){
  if(input.disabled||input.dataset.contactLookup)continue;input.dataset.contactLookup='true';
  const box=document.createElement('div'),list=document.createElement('div'),help=document.createElement('small');box.className='inbox-contact-lookup';input.replaceWith(box);box.append(input,list,help);list.id='inbox-contact-options-'+(++sequence);list.className='inbox-contact-options';list.setAttribute('role','listbox');list.hidden=true;help.textContent='Type a CRM contact name or email address.';help.className='inbox-contact-hint';
  input.setAttribute('role','combobox');input.setAttribute('aria-autocomplete','list');input.setAttribute('aria-controls',list.id);input.setAttribute('aria-expanded','false');input.autocomplete='off';
  let matches=[],active=-1,ticket=0;
  const close=()=>{++ticket;list.hidden=true;input.setAttribute('aria-expanded','false');input.removeAttribute('aria-activedescendant');active=-1;};
  const select=index=>{const contact=matches[index];if(!contact)return;input.value=applyContactAddress(input.value,contact.email);close();input.dispatchEvent(new Event('input',{bubbles:true}));input.dispatchEvent(new Event('change',{bubbles:true}));input.focus();close();};
  async function search(){const request=++ticket,query=input.value.split(',').pop().trim();if(!query){close();return;}try{const contacts=await load();if(disposed||request!==ticket||!input.isConnected)return;matches=contacts.filter(c=>fold([c.name,c.email,c.company,c.label].join(' ')).includes(fold(query))).slice(0,8);list.replaceChildren();active=-1;if(!matches.length){close();return;}matches.forEach((c,index)=>{const option=document.createElement('button');option.type='button';option.id=list.id+'-'+index;option.setAttribute('role','option');option.setAttribute('aria-selected','false');const name=document.createElement('strong'),address=document.createElement('span');name.textContent=c.name;address.textContent=[c.label,c.email].filter(Boolean).join(' · ');option.append(name,address);option.onmousedown=e=>e.preventDefault();option.onclick=()=>select(index);list.append(option);});list.hidden=false;input.setAttribute('aria-expanded','true');}catch{help.textContent='CRM contacts are unavailable. You can enter an email address directly.';close();}}
  input.addEventListener('input',search,{signal});input.addEventListener('focus',search,{signal});input.addEventListener('blur',close,{signal});
  input.addEventListener('keydown',event=>{if(list.hidden)return;if(event.key==='Escape'){event.preventDefault();close();}if(['ArrowDown','ArrowUp'].includes(event.key)){event.preventDefault();active=(active+(event.key==='ArrowDown'?1:-1)+matches.length)%matches.length;[...list.children].forEach((el,i)=>el.setAttribute('aria-selected',String(i===active)));input.setAttribute('aria-activedescendant',list.children[active].id);}if(event.key==='Enter'){event.preventDefault();select(active<0?0:active);}},{signal});
 }
}
