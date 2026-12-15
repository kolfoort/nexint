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
  [nl?'Contactgegevens':'Contact details', ['contact_name','email','country','_company','company_name']],
  [nl?'Rollen en interesses':'Roles and interests', ['requester_role','product','quantity']],
  [nl?'Opvolging':'Follow-up', ['title','owner_id','source','status','notes']]
 ];
 return groups.map(([title,keys])=>`<section class="crm-editor-section"><h3>${title}</h3><div class="crm-form-grid">${keys.map(key=>{const f=defs.find(d=>d.key===key);return renderField({...f,label: ({_company:nl?'Bestaande relatie koppelen':'Link existing relationship',company_name:nl?'Bedrijfsnaam (indien niet gekoppeld)':'Company name (if not linked)',contact_name:nl?'Naam contactpersoon':'Contact name',title:nl?'Naam / interne referentie':'Name / internal reference'})[key]||f.label});}).join('')}</div></section>`).join('');
}
export const leadRoleChoices = [['buyer','Buyer'],['seller','Seller'],['broker','Broker'],['introducer','Introducer'],['investor','Investor'],['investment_banker','Investment banker'],['economist','Economist']];
export const leadProductChoices = [['EN590','EN590'],['Jet A-1','Jet A-1'],['Crude oil','Crude oil'],['D2 / D6','D2 / D6'],['LNG','LNG'],['LPG','LPG'],['Bitumen','Bitumen'],['Base oils','Base oils'],['Fertilizers','Fertilizers'],['Crypto','Crypto'],['PPP trading','PPP trading'],['Investment / financing','Investment / financing']];
