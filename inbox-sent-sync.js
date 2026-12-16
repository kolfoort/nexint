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
 for(const part of sentParts(structure)){
  const download=await client.download(String(uid),part.part,{uid:true,binary:true,chunkSize:65536});if(!download?.content)throw Error('SENT_TEXT_UNAVAILABLE');const chunks=[];
  try{for await(const chunk of download.content){total+=chunk.byteLength;if(total>1000000)throw Error('SENT_BODY_LIMIT');chunks.push(chunk);}}catch(error){download.content.destroy?.();throw error;}
  const bytes=new Uint8Array(chunks.reduce((n,c)=>n+c.byteLength,0));let at=0;for(const c of chunks){bytes.set(c,at);at+=c.byteLength;}let text;try{text=new TextDecoder(download.meta?.charset||part.charset||'utf-8').decode(bytes);}catch{text=new TextDecoder().decode(bytes);}(part.type==='text/plain'?plain:html).push(text);
 }
 return inboxParsedText({text:plain.join('\n\n'),html:html.join('\n\n')},parse);
}
export async function syncSentMailbox({mailbox,makeClient,parse,rpc,batchSize=10}){
 const client=makeClient(mailbox);let lock,folder='',validity='';
 try{
  await client.connect();const boxes=await client.list();const special=boxes.filter(b=>b.specialUse==='\\Sent');const fallback=boxes.filter(b=>/^(sent|sent messages|sent items|verzonden|verzonden items|verzonden berichten)$/i.test(b.path));const chosen=special.length===1?special[0]:special.length===0&&fallback.length===1?fallback[0]:null;if(!chosen)throw Error('SENT_FOLDER_NOT_IDENTIFIED');folder=chosen.path;
  lock=await client.getMailboxLock(folder,{readOnly:true});validity=String(client.mailbox.uidValidity);
  const present=await client.search({deleted:false},{uid:true});if(!Array.isArray(present)||present.length>200000||present.some(n=>!Number.isSafeInteger(n)||n<1))throw Error('SENT_SEARCH_INCOMPLETE');
  const known=new Set((await rpc('inbox_sent_known',{p_mailbox:mailbox,p_folder:folder,p_validity:validity})).map(Number));const pending=present.filter(uid=>!known.has(uid)).sort((a,b)=>b-a);let imported=0;
  for(const uid of pending.slice(0,batchSize)){
   const item=await client.fetchOne(String(uid),{headers:true,bodyStructure:true},{uid:true});if(!item?.headers||item.headers.byteLength>256000)throw Error('SENT_HEADERS_UNAVAILABLE');
   const m=await parse(item.headers,{skipTextToHtml:true});const from=addresses(m.from);let body='',bodyState='available';
   if(from.includes(mailbox)){try{body=await sentText(client,uid,item.bodyStructure,parse);}catch{bodyState='unavailable';}}
   const date=m.date instanceof Date&&!Number.isNaN(m.date.getTime())?m.date.toISOString():null;
   await rpc('inbox_store_sent',{p_mailbox:mailbox,p_folder:folder,p_validity:validity,p_uid:uid,p_message:{message_id:m.messageId||null,from:from[0]||'',to:addresses(m.to),cc:addresses(m.cc),bcc:addresses(m.bcc),subject:String(m.subject||'').slice(0,200),body,body_state:bodyState,sent_at:date,references:ids(m.references),in_reply_to:m.inReplyTo||null}});imported++;
  }
  await rpc('inbox_sent_checkpoint',{p_mailbox:mailbox,p_folder:folder,p_validity:validity,p_total:present.length,p_remaining:Math.max(0,pending.length-imported),p_error:null});return{imported,remaining:Math.max(0,pending.length-imported)};
 }catch(error){try{await rpc('inbox_sent_checkpoint',{p_mailbox:mailbox,p_folder:folder,p_validity:validity,p_total:null,p_remaining:null,p_error:'Sent synchronization needs attention'});}catch{}throw error;}
 finally{lock?.release();try{await client.logout();}catch{client.close?.();}}
}
