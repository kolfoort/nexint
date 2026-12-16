// Prepare a first draft only for an empty, unchanged reply. Never approve or send.
export const AUTO_DRAFT_INSTRUCTION='[AUTO_INITIAL_DRAFT] Draft a complete professional reply to the received email. Address the actual questions and requests. Ask only necessary questions where information is missing. Do not invent prices, quantities, availability, checks or commitments. Preserve the selected reply language. End with a courteous closing but no signature.';
const sameDraft=(a,b)=>['to','subject','body','language','assigned'].every(k=>(a?.[k]??null)===(b?.[k]??null))&&['cc','bcc'].every(k=>JSON.stringify(a?.[k]||[])===JSON.stringify(b?.[k]||[]));
const check=r=>{if(r.error)throw r.error;return r.data};
export async function prepareInboxAutoDraft({message,working,db,edge,isCurrent,actor=''}){
 const versions=check(await db.rpc('inbox_rewrite_versions',{p_message:message.id}))||[];
 if(!isCurrent())return null;
 const matching=versions.find(v=>v.source_revision===message.revision&&v.instruction===AUTO_DRAFT_INSTRUCTION&&sameDraft(v.working_draft,working));
 let version=matching;
 if(!version){
  const material=JSON.stringify([actor,message.id,message.revision,['to','subject','body','language','assigned','cc','bcc'].map(k=>working[k]??null)]);
  const bytes=new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(material))).slice(0,16);bytes[6]=(bytes[6]&15)|64;bytes[8]=(bytes[8]&63)|128;const hex=Array.from(bytes,b=>b.toString(16).padStart(2,'0')).join('');const requestId=hex.slice(0,8)+'-'+hex.slice(8,12)+'-'+hex.slice(12,16)+'-'+hex.slice(16,20)+'-'+hex.slice(20);
  if(!isCurrent())return null;
  const response=await edge('rewrite',{id:message.id,revision:message.revision,request_id:requestId,instruction:AUTO_DRAFT_INSTRUCTION,working});
  if(!isCurrent())return null;
  const rows=check(await db.rpc('inbox_rewrite_versions',{p_message:message.id}))||[];
  version=rows.find(v=>v.id===response.rewrite);
 }
 for(let attempt=0;version&&['queued','processing'].includes(version.state)&&attempt<30&&isCurrent();attempt++){await new Promise(resolve=>setTimeout(resolve,2000));if(!isCurrent())return null;const rows=check(await db.rpc('inbox_rewrite_versions',{p_message:message.id}))||[];version=rows.find(v=>v.id===version.id);}
 if(!version||version.state!=='ready'||!isCurrent())return null;
 const revision=check(await db.rpc('inbox_apply_rewrite',{p_id:version.id,p_revision:message.revision}));
 return {revision,result:version.result};
}
