import {getLanguage} from './portal-language.js?v=20261205-languagefix1';
import {mountMultiMCNDAList} from './mcnda-multi-list.js?v=20261111-visibility2';
import {loadClientRequests} from './client-requests.js?v=20261028-clientnav1';
import {mountMCNDAApprovals} from './mcnda-approval.js?v=20261029-whatsapp1';
import {loadJVClientSummary} from './jv-client-file.js?v=20261029-whatsapp1';
import {loadFCOClientSummary} from './fco-client-file.js?v=20261029-whatsapp1';
import {loadSPAClientSummary} from './spa-client-file.js?v=20261111-visibility2';
import {pdfBadge,previewButton,closePdfPreview} from './pdf-preview.js?v=20261022-viewrights1';
import {loadAssignedDocuments} from './shared-documents.js?v=20261022-viewrights1';
const $=id=>document.getElementById(id);
function el(tag,text,cls){const n=document.createElement(tag);if(text!==undefined)n.textContent=text;if(cls)n.className=cls;return n}
const check=r=>{if(r.error)throw r.error;return r.data};
export function initClientFile(){
 const tabs=[...document.querySelectorAll('[data-file-tab]')],names=new Set(tabs.map(x=>x.dataset.fileTab));
 const choose=(name,remember=false)=>{if(!names.has(name))return;document.querySelectorAll('[data-file-view]').forEach(x=>x.hidden=x.dataset.fileView!==name);tabs.forEach(x=>{x.classList.toggle('active',x.dataset.fileTab===name);x.setAttribute('aria-selected',String(x.dataset.fileTab===name))});if(remember)history.replaceState(null,'','#'+name)};
 document.querySelectorAll('[data-file-tab],[data-open-tab]').forEach(b=>b.addEventListener('click',()=>choose(b.dataset.fileTab||b.dataset.openTab,true)));
 const fromHash=()=>choose(location.hash.slice(1)||'overview');window.addEventListener('hashchange',fromHash);fromHash();
}
export async function loadClientFile({db,member,company}){
 const profile=company?.getProfile();
 const companyName=profile?.details?.B_COMPANY?.trim()||member.company_name||'Your client file.';
 $('client-file-title').textContent=companyName;document.title=companyName+' | Nexora International';
 await loadClientRequests({db,member});
 $('file-company-name').textContent=profile?.details.B_COMPANY||'Company profile';$('file-company-status').textContent=profile?(profile.status==='approved'?'Approved':'Pending review')+' · '+({en:'Profile version',es:'Versión del perfil',nl:'Profielversie',de:'Profilversion',ar:'إصدار الملف الشخصي'}[getLanguage()]||'Profile version')+' '+profile.version:'Complete your company details before signing assigned agreements.';
 const [requests,commissions,uploads,shared]=await Promise.all([db.from('portal_mcnda_assignments').select('*').eq('user_id',member.user_id).order('assigned_at',{ascending:false}),db.from('commission_agreements').select('id,status,transaction_code,data,version').eq('recipient',member.user_id).order('created_at',{ascending:false}),db.from('portal_submissions').select('id,title,status,storage_path,created_at').eq('user_id',member.user_id).order('created_at',{ascending:false}),loadAssignedDocuments(db,member.user_id,'id,title,storage_path')]);
 const nda=check(requests),fees=check(commissions),files=check(uploads),docs=shared;const tasks=$('file-tasks'),list=$('file-commission-list');tasks.replaceChildren();list.replaceChildren();
 const pending=nda.filter(r=>r.status==='assigned');const open=fees.filter(a=>a.status==='awaiting_client');tasks.append(el('p',pending.length+open.length?`${pending.length+open.length} agreement(s) awaiting your action.`:'No agreements currently require your signature.'));
 for(const a of fees){const row=el('div',undefined,'file-row');row.append(el('strong',a.data.title||'Commission agreement'),el('span',a.transaction_code+' · Version '+a.version+' · '+({draft:'Draft assigned for review',awaiting_client:'Awaiting your signature',awaiting_approval:'Awaiting Nexora approval',completed:'Completed',cancelled:'Cancelled'}[a.status]||a.status),'meta'));const link=el('a','Open agreement','button secondary');link.href='commission-agreements.html';row.append(link);list.append(row)}
 await loadSPAClientSummary({db,member,tasks,list,basePending:pending.length+open.length});
 await mountMCNDAApprovals({db,recipient:member.user_id,container:list,message:t=>{const node=$('status');node.hidden=false;node.textContent=t}});
 await loadJVClientSummary({db,member,tasks,list});
$('file-offer-list').replaceChildren();await loadFCOClientSummary({db,member,tasks,list:$('file-offer-list'),basePending:0});
 if(!fees.length)list.append(el('p','No commission agreements have been assigned to you.','file-empty'));
 const ndaDrafts=nda.filter(a=>a.status==='draft_review');if(ndaDrafts.length){tasks.append(el('p','MCNDA draft available for read-only review.'));const draftLink=el('a','View draft MCNDA','button secondary');draftLink.href='#nda-section';list.prepend(draftLink);}
 if(!nda.length)list.append(el('p','No legacy MCNDA form has been assigned.','file-empty'));else{const row=el('p',`${pending.length?'MCNDA assigned — complete the form below.':ndaDrafts.length?'MCNDA draft assigned — view only, not released for signature.':'Your previous MCNDA is retained below and in your documents.'}`);list.prepend(row)}
 await mountMultiMCNDAList({db,container:document.querySelector('[data-file-view="agreements"]'),userId:member.user_id,tasks});
 const recent=$('file-recent');recent.replaceChildren();for(const f of [...files.map(x=>({...x,bucket:'nexora-client-uploads'})),...docs.map(x=>({...x,bucket:'nexora-documents'}))].slice(0,6)){const row=el('div',undefined,'file-row');row.append(el('strong',f.title.replaceAll('_',' ')));if(f.status)row.append(el('span',f.status.replaceAll('_',' '),'meta'));const button=el('button','Download PDF','secondary');button.type='button';button.onclick=async()=>{button.disabled=true;try{const blob=check(await db.storage.from(f.bucket).download(f.storage_path)),url=URL.createObjectURL(blob),a=el('a');a.href=url;a.download=f.title.replace(/[^a-zA-Z0-9 ._-]/g,'_')+'.pdf';a.click();setTimeout(()=>URL.revokeObjectURL(url),10000)}finally{button.disabled=false}};if(f.can_download===false)row.append(el('span','Preview only','tag'));row.prepend(pdfBadge());const actions=el('div',undefined,'document-actions');actions.append(previewButton({db,bucket:f.bucket,path:f.storage_path,title:f.title,documentId:f.id,canDownload:f.can_download!==false}),...(f.can_download===false?[]:[button]));row.append(actions);recent.append(row)}if(!recent.childElementCount)recent.append(el('p','No documents in your client file yet.','file-empty'));
}
