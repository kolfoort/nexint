// Read-only Sent import. No SMTP, AI, draft editing, or IMAP writes.
import {inboxParsedText} from './inbox-text.js';
const ids=value=>Array.isArray(value)?value:typeof value==='string'?value.match(/<[^<>]+>/g)||[]:[];
const addresses=field=>(Array.isArray(field)?field:[field]).flatMap(v=>v?.value||[]).map(v=>String(v.address||'').toLowerCase()).filter(Boolean).slice(0,50);
export function sentParts(root){
 const result=[];let visited=0;
 function walk(node,depth=0){if(!node||depth>25||++visited>100)throw Error('SENT_MIME_STRUCTURE');const type=String(node.type||'').toLowerCase();if(node.disposition==='attachment'||node.dispositionParameters?.filename||node.parameters?.name||type==='message/rfc822')return;if(type.startsWith('multipart/')){for(const child of node.childNodes||[])walk(child,depth+1);return;}if(['text/plain','text/html'].includes(type)){const part=String(node.part||'1');if(!/^\d+(?:\.\d+)*$/.test(part))throw Error('SENT_MIME_PART');result.push({part,type,charset:node.parameters?.charset});}}
 walk(root);return result;
}
export async function sentText(client,uid,structure,parse){
 const plain=[],html=[];let total=0;
 const parts=sentParts(structure);const ordered=[...parts.filter(p=>p.type==='text/plain'),...parts.filter(p=>p.type==='text/html')];
 for(const part of ordered){
  if(part.type==='text/html'&&plain.join('\n').trim())break;
  let download;try{download=await client.download(String(uid),part.part,{uid:true,binary:true,chunkSize:65536});}catch(error){error.sentStage='download';throw error;}if(!download?.content)throw Error('SENT_TEXT_UNAVAILABLE');const chunks=[];
  try{for await(const chunk of download.content){total+=chunk.byteLength;if(total>1000000)throw Error('SENT_BODY_LIMIT');chunks.push(chunk);}}catch(error){download.content.destroy?.();throw error;}
  const bytes=new Uint8Array(chunks.reduce((n,c)=>n+c.byteLength,0));let at=0;for(const c of chunks){bytes.set(c,at);at+=c.byteLength;}const text=new TextDecoder('utf-8').decode(bytes);(part.type==='text/plain'?plain:html).push(text);
 }
 try{return await inboxParsedText({text:plain.join('\n\n'),html:html.join('\n\n')},parse);}catch(error){error.sentStage='text-conversion';throw error;}
}
export async function syncSentMailbox({mailbox,makeClient,parse,rpc,batchSize=10}){
 const client=makeClient(mailbox);let lock,folder='',validity='';
 try{
  await client.connect();const boxes=await client.list();const special=boxes.filter(b=>b.specialUse==='\\Sent');const fallback=boxes.filter(b=>/^(sent|sent messages|sent items|verzonden|verzonden items|verzonden berichten)$/i.test(b.path));const chosen=special.length===1?special[0]:special.length===0&&fallback.length===1?fallback[0]:null;if(!chosen)throw Error('SENT_FOLDER_NOT_IDENTIFIED');folder=chosen.path;
  lock=await client.getMailboxLock(folder,{readOnly:true});validity=String(client.mailbox.uidValidity);
  const present=await client.search({deleted:false},{uid:true});if(!Array.isArray(present)||present.length>200000||present.some(n=>!Number.isSafeInteger(n)||n<1))throw Error('SENT_SEARCH_INCOMPLETE');
  const known=new Set((await rpc('inbox_sent_known',{p_mailbox:mailbox,p_folder:folder,p_validity:validity})).map(Number));const pending=present.filter(uid=>!known.has(uid)).sort((a,b)=>b-a);let imported=0;
  for(const uid of pending.slice(0,batchSize)){
   const item=await client.fetchOne(String(uid),{headers:true,bodyStructure:true,size:true},{uid:true});if(!item?.headers||item.headers.byteLength>256000)throw Error('SENT_HEADERS_UNAVAILABLE');
   const m=await parse(item.headers,{skipTextToHtml:true});const from=addresses(m.from);let body='',bodyState='available';
   if(from.includes(mailbox)){try{body=await sentText(client,uid,item.bodyStructure,parse);}catch(error){
    bodyState='unavailable';
    if(Number.isSafeInteger(item.size)&&item.size>0&&item.size<=2000000){try{const raw=await client.fetchOne(String(uid),{source:true},{uid:true});if(!raw?.source||raw.source.byteLength!==item.size)throw Error('SENT_SOURCE_INCOMPLETE');body=await inboxParsedText(await parse(raw.source,{skipTextToHtml:true}),parse);bodyState='available';}catch{}}
    if(bodyState==='unavailable')console.warn(JSON.stringify({event:'sent_text_failed',stage:error.sentStage||'stream',code:/^[A-Z0-9_]{1,50}$/.test(error.code||'')?error.code:error.name||'TEXT',detail:error instanceof TypeError?String(error.message).slice(0,120):String(error.message||'').startsWith('SENT_')?error.message:'TEXT_IMPORT'}));
   }}
   const date=m.date instanceof Date&&!Number.isNaN(m.date.getTime())?m.date.toISOString():null;
   await rpc('inbox_store_sent',{p_mailbox:mailbox,p_folder:folder,p_validity:validity,p_uid:uid,p_message:{message_id:m.messageId||null,from:from[0]||'',to:addresses(m.to),cc:addresses(m.cc),bcc:addresses(m.bcc),subject:String(m.subject||'').slice(0,200),body,body_state:bodyState,sent_at:date,references:ids(m.references),in_reply_to:m.inReplyTo||null}});imported++;
  }
  await rpc('inbox_sent_checkpoint',{p_mailbox:mailbox,p_folder:folder,p_validity:validity,p_total:present.length,p_remaining:Math.max(0,pending.length-imported),p_error:null});return{imported,remaining:Math.max(0,pending.length-imported)};
 }catch(error){try{await rpc('inbox_sent_checkpoint',{p_mailbox:mailbox,p_folder:folder,p_validity:validity,p_total:null,p_remaining:null,p_error:'Sent synchronization needs attention'});}catch{}throw error;}
 finally{lock?.release();try{await client.logout();}catch{client.close?.();}}
}

// Quarantine an oversized MIME source without letting it block every later email.
// Header identity is captured before a failed stream can close the IMAP connection.
export async function parseInboxSourceSafely(client,uid,parse,parseSource){
 const header=await client.fetchOne(String(uid),{headers:true},{uid:true});
 if(!header?.headers||header.headers.byteLength>256000)throw Error('INBOX_HEADERS_UNAVAILABLE');
 const identity=await parse(header.headers,{skipTextToHtml:true});
 try{return await parseSource(client,uid,parse);}catch(error){
  if(!['BODY_SIZE_LIMIT','ATTACHMENT_SIZE_LIMIT','IMAP_SIZE_LIMIT'].includes(error?.code))throw error;
  return{...identity,text:'',html:'',attachments:[],manualSourceReview:true,cleanup:async()=>{}};
 }
}

// Recover only missing readable text. Large files stay untouched in the original mailbox.
export async function syncSourceRecovery({mailbox,makeClient,parse,rpc}){
 const candidates=await rpc('inbox_source_recovery_candidates',{p_mailbox:mailbox});if(!candidates.length)return {recovered:0};
 const client=makeClient(mailbox);let lock,recovered=0;
 try{await client.connect();lock=await client.getMailboxLock('INBOX',{readOnly:true});
 for(const row of candidates.slice(0,1)){let text=null,files=true;
 try{
 if(String(client.mailbox.uidValidity)!==row.uid_validity)throw Error('SOURCE_VALIDITY');
 const item=await client.fetchOne(String(row.imap_uid),{headers:true,bodyStructure:true},{uid:true});if(!item?.headers||item.headers.byteLength>256000)throw Error('SOURCE_HEADERS');const m=await parse(item.headers,{skipTextToHtml:true});
 if(m.messageId!==row.message_id||m.subject!==row.subject||m.from?.value?.length!==1||m.from.value[0].address?.toLowerCase()!==row.sender?.toLowerCase())throw Error('SOURCE_IDENTITY');
 let visited=0;const hasFiles=(node,depth=0)=>{if(!node||depth>25||++visited>100)throw Error('SOURCE_STRUCTURE');const type=String(node.type||'').toLowerCase();if(node.disposition==='attachment'||node.dispositionParameters?.filename||node.parameters?.name||type==='message/rfc822')return true;if(type.startsWith('multipart/'))return (node.childNodes||[]).some(n=>hasFiles(n,depth+1));return !['text/plain','text/html'].includes(type);};files=hasFiles(item.bodyStructure);
 const body=await sentText(client,row.imap_uid,item.bodyStructure,parse);if(!body.trim()||body.length>300000)throw Error('SOURCE_BODY_LIMIT');text=body;
 }catch{/* No source text, personal data or provider errors in logs. */}
 const done=await rpc('inbox_finish_source_recovery',{p_id:row.id,p_mailbox:mailbox,p_validity:row.uid_validity,p_uid:row.imap_uid,p_message_id:row.message_id,p_body:text,p_files:files});if(done)recovered++;
 }
 }finally{lock?.release();try{await client.logout()}catch{client.close?.()}}
 return {recovered};
}
