const escapeHTML = value => String(value ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
export const splitChoices = value => Array.isArray(value) ? value : String(value || '').split(/\s*;\s*/).filter(Boolean);
export function choiceField(key, label, choices, value) {
 const selected = splitChoices(value).filter(v=>v!=='unknown');
 const options = [...choices, ...selected.filter(v => !choices.some(([id]) => id === v)).map(v => [v, v])];
 return `<fieldset class="crm-choice-group wide"><legend>${escapeHTML(label)}</legend><div class="crm-choice-grid">${options.map(([id,text])=>`<label class="crm-choice"><input type="checkbox" name="${key}" value="${escapeHTML(id)}" ${selected.includes(id)?'checked':''}><span>${escapeHTML(text)}</span></label>`).join('')}</div></fieldset>`;
}
export function leadSections(defs, renderField, values, lang='en') {
 const nl=lang==='nl';
 const groups = [
  [nl?'Contactgegevens':'Contact details', ['contact_name','function','email','emails','phones','country','_company','company_name']],
  [nl?'Rollen en interesses':'Roles and interests', ['requester_role','product','quantity']],
  [nl?'Opvolging':'Follow-up', ['title','owner_id','source','status','notes']]
 ];
 return groups.map(([title,keys])=>`<section class="crm-editor-section"><h3>${title}</h3><div class="crm-form-grid">${keys.map(key=>{const f=defs.find(d=>d.key===key);return renderField({...f,label: ({_company:nl?'Bestaande relatie koppelen':'Link existing relationship',company_name:nl?'Bedrijfsnaam (indien niet gekoppeld)':'Company name (if not linked)',contact_name:nl?'Naam contactpersoon':'Contact name',title:nl?'Naam / interne referentie':'Name / internal reference'})[key]||f.label});}).join('')}</div></section>`).join('');
}
export const leadRoleChoices = [['buyer','Buyer'],['seller','Seller'],['broker','Broker'],['introducer','Introducer'],['investor','Investor'],['investment_banker','Investment banker'],['economist','Economist']];
export const leadProductChoices = [['EN590','EN590'],['Jet A-1','Jet A-1'],['Crude oil','Crude oil'],['D2 / D6','D2 / D6'],['LNG','LNG'],['LPG','LPG'],['Bitumen','Bitumen'],['Base oils','Base oils'],['Fertilizers','Fertilizers'],['Crypto','Crypto'],['PPP trading','PPP trading'],['Investment / financing','Investment / financing']];

export function legacyContactValues(values) {
 const out={...values},lines=String(values.notes||'').split('\n'),phones=[],kept=[];
 for(const line of lines){
  let match=line.match(/^Functie:\s*(.+)$/i);
  if(match&&!out.function){out.function=match[1];continue;}
  match=line.match(/^(WhatsApp\s*\/\s*Signal\s*\/\s*Telegram|Telefoon US|Telefoon UK):\s*(\+?[\d\s()\-]+)$/i);
  if(match&&!Array.isArray(values.phones)){phones.push({label:/US$/i.test(match[1])?'US':/UK$/i.test(match[1])?'UK':'Mobile',number:match[2].trim(),whatsapp:/WhatsApp/i.test(match[1]),signal:/Signal/i.test(match[1]),telegram:/Telegram/i.test(match[1])});continue;}
  kept.push(line);
 }
 if(!Array.isArray(out.phones))out.phones=phones;
 out.notes=kept.join('\n').trim();return out;
}
export function channelRow(kind,row={},index=0){
 const phone=kind==='phones',label=phone?'Phone label':'Email label',value=phone?row.number:row.address;
 return `<div class="crm-channel-row" data-channel-row><label>${label}<input data-channel-label value="${escapeHTML(row.label||'')}" placeholder="${phone?'Mobile, office, US…':'Work, private…'}" maxlength="80"></label><label>${phone?'Phone number':'Email address'}<input data-channel-value type="${phone?'tel':'email'}" value="${escapeHTML(value||'')}" maxlength="254" ${phone?'autocomplete="tel"':'autocomplete="email"'}></label>${phone?`<div class="crm-channel-services">${['whatsapp','signal','telegram'].map(service=>`<label class="crm-check"><input type="checkbox" data-service="${service}" ${row[service]?'checked':''}>${service==='whatsapp'?'WhatsApp':service[0].toUpperCase()+service.slice(1)}</label>`).join('')}</div>`:''}<button type="button" class="secondary" data-channel-remove aria-label="Remove ${phone?'phone number':'email address'}">Remove</button></div>`;
}
export function channelField(kind,label,values=[]){
 return `<fieldset class="crm-channel-group wide" data-channel-group="${kind}"><legend>${escapeHTML(label)}</legend><div data-channel-rows>${values.map((row,i)=>channelRow(kind,row,i)).join('')}</div><button type="button" class="secondary" data-channel-add="${kind}">${kind==='phones'?'+ Add phone number':'+ Add email address'}</button></fieldset>`;
}
export function bindChannels(form){form.addEventListener('click',event=>{const add=event.target.closest('[data-channel-add]'),remove=event.target.closest('[data-channel-remove]');if(add){const rows=add.closest('[data-channel-group]').querySelector('[data-channel-rows]');rows.insertAdjacentHTML('beforeend',channelRow(add.dataset.channelAdd));rows.lastElementChild.querySelector('[data-channel-label]').focus();}if(remove)remove.closest('[data-channel-row]').remove();});}
export function readChannels(form,kind){return [...form.querySelectorAll(`[data-channel-group="${kind}"] [data-channel-row]`)].map(row=>{const value=row.querySelector('[data-channel-value]').value.trim(),label=row.querySelector('[data-channel-label]').value.trim();return{label,[kind==='phones'?'number':'address']:value,...(kind==='phones'?Object.fromEntries([...row.querySelectorAll('[data-service]')].map(e=>[e.dataset.service,e.checked])):{})};}).filter(row=>row.number||row.address);}
export function roleNames(value){return splitChoices(value).map(v=>leadRoleChoices.find(([key])=>key===v)?.[1]||v).join(' · ');}
