import {individualFields,isIndividual,individualParty,mountIdentity} from './individual-profile.js?v=20261029-whatsapp1';
import {mountLanguagePreference,getLanguage} from './portal-language.js?v=20261205-languagefix1';
import {mountCounterpartyRole} from './counterparty-role.js?v=20261029-reps1';
import {initSigningImages} from './signing-images.js?v=20261022-live2';
export const companyFields=[['B_COMPANY','Legal company name',100,true],['B_REGISTRATION','Company registration number',60,true],['B_ADDRESS','Registered address',150,true],['B_COUNTRY','Country of incorporation',60,true],['B_REPRESENTATIVE','Authorized representative',80,true],['B_TITLE','Position / title',80,true],['B_PHONE','Telephone',50,true],['B_WHATSAPP','WhatsApp number with country code',32,false],['B_EMAIL','Business email',100,true],['B_WEBSITE','Website',100,false]];
const $=id=>document.getElementById(id);
const element=(tag,text)=>{const e=document.createElement(tag);if(text!==undefined)e.textContent=text;return e;};
function fields(container,prefix,details={}){for(const [key,label,max,required] of (isIndividual(details)?individualFields:companyFields)){const wrap=element('div'),l=element('label',label+(required?'':' (optional)')),input=element('input');input.id=prefix+key;input.name=key;l.htmlFor=input.id;input.maxLength=max;input.required=required;input.value=details[key]||'';if(key==='B_EMAIL')input.type='email';if(key==='B_WHATSAPP'){input.type='tel';input.dir='ltr';input.placeholder='+31 …';input.pattern=String.raw`[+][0-9\x20\x28\x29\x2d]{5,31}`;}wrap.append(l,input);container.append(wrap);}}
export async function initCompanyProfile({db,member,check,action,message}){
 let profile=null;const listeners=[];
 const form=$('company-profile-form');fields($('company-profile-fields'),'company-');
 async function refresh(notify=false){
  const mapping=check(await db.from('portal_company_members').select('company_id').eq('user_id',member.user_id).maybeSingle());
  profile=mapping?check(await db.from('portal_companies').select('*').eq('id',mapping.company_id).single()):null;
  const d=profile?.details||{};$('company-profile-fields').replaceChildren();fields($('company-profile-fields'),'company-',d);for(const [key] of (isIndividual(d)?individualFields:companyFields))form.elements[key].value=d[key]||(key==='B_EMAIL'?member.email:'');
  $('company-profile-status').textContent=profile?(profile.status==='approved'?'Approved':'Pending review')+' · '+({en:'Profile version',es:'Versión del perfil',nl:'Profielversie',de:'Profilversion',ar:'إصدار الملف الشخصي'}[getLanguage()]||'Profile version')+' '+profile.version:'No company profile yet';
  $('company-profile-summary').textContent=profile?.details.B_COMPANY||'Your company details will be saved when you submit your MCNDA. You can also save them here first.';
  $('company-profile-stamp-note').textContent=profile?.details.B_STAMP_PATH?'A company stamp is saved privately and will be available when preparing your MCNDA.':'You can add your company stamp when preparing your MCNDA.';
  if(notify)for(const listener of listeners)await listener(profile);
 }
 form.addEventListener('submit',e=>{e.preventDefault();action($('company-profile-save'),async()=>{
  if(!form.reportValidity())return;
  const current=profile?.details||{},details=individualParty({...current,...Object.fromEntries((isIndividual(current)?individualFields:companyFields).map(([key])=>[key,form.elements[key].value.trim()]))});details.B_STAMP_PATH=profile?.details.B_STAMP_PATH||'';details.B_PROFILE_ID=profile?.id||'';
  const result=await db.rpc('save_my_company_profile',{p_details:details,p_expected_version:profile?.version||0});
  if(result.error){message('Unable to save. The company profile may have changed. Refresh the profile and try again.');return;}
  await refresh(true);message('Company profile saved. Changed details require Nexora approval. Existing documents remain unchanged.');
 });});
 $('company-profile-refresh').addEventListener('click',()=>action($('company-profile-refresh'),()=>refresh(true)));
 await refresh();
 const repPanel=element('section'),repHeading=element('h3','Company representatives & signing authority'),repLink=element('a','Manage representatives & signing authority');repLink.href='company-representatives.html';repLink.className='button secondary';repPanel.append(repHeading,repLink);form.parentElement.append(repPanel);
 const repContext=check(await db.rpc('company_representation_context'));
 for(const company of repContext.companies.filter(c=>c.representatives.some(r=>r.user_id===member.user_id&&r.active))){const item=element('p',company.details.B_COMPANY+' — '+company.representatives.filter(r=>r.active).map(r=>r.name+' ('+r.title+')').join(' · '));repPanel.prepend(item)}
 if(profile&&repContext.companies.some(c=>c.id===profile.id&&c.rule)){for(const control of form.elements)control.disabled=true;repPanel.prepend(element('p','Manage this shared company profile and its representatives in the workspace below. Personal signatures and login addresses remain separate.'));}

 if(isIndividual(profile?.details))await mountIdentity({db,container:form.parentElement,userId:member.user_id,message});
 mountLanguagePreference({db,container:form.parentElement,message});
 await mountCounterpartyRole({db,userId:member.user_id,container:form.parentElement,message,individual:isIndividual(profile?.details)});
 await initSigningImages({db,container:form.parentElement,message,onChange:()=>refresh(true)});
 return {getProfile:()=>profile,refresh,subscribe:listener=>listeners.push(listener)};
}
export {loadCompanyAdmin} from './company-management.js?v=20261029-reps1';
