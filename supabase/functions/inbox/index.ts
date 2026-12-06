import {createClient} from 'npm:@supabase/supabase-js@2.102.0';
import {ImapFlow} from 'npm:imapflow@2.12.2';
import {simpleParser} from 'npm:mailparser@3.15.2';
import nodemailer from 'npm:nodemailer@10.6.3';
import {Buffer} from 'node:buffer';
import {INBOX_MAILBOX,inboxMail,intakeFlags,inboxAIRequest,parseInboxAI,inboxRewriteRequest,parseInboxRewrite,inboxEnvelope,inboxWithoutBcc,inboxProfile,inboxSignatureImage,inboxTranslationRequest,parseInboxTranslation} from '../../../inbox-core.js';
const url=Deno.env.get('SUPABASE_URL')!,secret=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,anon=Deno.env.get('SUPABASE_ANON_KEY')!;
const server=createClient(url,secret,{auth:{persistSession:false}}),bucket='nexora-inbox';
const smtpPassword=(mailbox=INBOX_MAILBOX)=>Deno.env.get(inboxProfile(mailbox).smtpSecret)||'';
const imap=(mailbox=INBOX_MAILBOX)=>new ImapFlow({host:'imap.transip.email',port:993,secure:true,auth:{user:mailbox,pass:Deno.env.get(inboxProfile(mailbox).imapSecret)||smtpPassword(mailbox)},logger:false,disableAutoIdle:true,connectionTimeout:10000,greetingTimeout:10000,socketTimeout:20000,tls:{minVersion:'TLSv1.2',rejectUnauthorized:true}});
const checked=(r:any)=>{if(r.error)throw Error('Inbox database operation unavailable');return r.data};
async function rpc(name:string,args:Record<string,unknown>={}){const r=await server.rpc(name,args);if(r.error){const e:any=Error('Inbox database operation unavailable');e.stage='rpc:'+name;e.code=/^[A-Z0-9_]+$/.test(r.error.code||'')?r.error.code:'RPC';throw e}return r.data}
async function ai(id:string){
 const key=Deno.env.get('OPENAI_API_KEY');if(!key)throw Error('AI not configured');
 const m=await rpc('inbox_claim_ai',{p_id:id});
 const r=await fetch('https://api.openai.com/v1/responses',{method:'POST',headers:{Authorization:'Bearer '+key,'Content-Type':'application/json'},body:JSON.stringify(inboxAIRequest(m,Deno.env.get('NEXORA_INBOX_AI_MODEL')||'gpt-6.2-sol')),signal:AbortSignal.timeout(45000),redirect:'error'});
 if(!r.ok)throw Error('AI request unavailable');const result=parseInboxAI(await r.json());
 await rpc('inbox_finish_ai',{p_id:id,p_lease:m.ai_lease,p_revision:m.revision,p_result:result});
}
function addresses(field:any){return (Array.isArray(field)?field:[field]).flatMap(x=>x?.value||[]).map((x:any)=>x.address?.toLowerCase()).filter(Boolean).slice(0,50)}
async function sync(mailbox=INBOX_MAILBOX){
 const cfg=await rpc('inbox_mailbox_context',{p_mailbox:mailbox});if(!cfg.sync_enabled)throw Error('Mailbox intake is disabled');
 const client=imap(mailbox);let phase='connect',lock:any=null,count=0,validity=cfg.uid_validity,highest=cfg.last_uid||0;
 try{
  await client.connect();phase='mailbox_open';lock=await client.getMailboxLock('INBOX',{readOnly:true});validity=String(client.mailbox.uidValidity);
  const same=validity===cfg.uid_validity,after=same?Number(cfg.last_uid):0;highest=after;
  phase='search';const ids=(await client.search(after?{uid:(after+1)+':*'}:{since:new Date(Date.now()-7*86400000)},{uid:true})||[]).filter((n:number)=>n>after).sort((a:number,b:number)=>a-b);
  // Initial import is recent mail only; all future batches advance in UID order.
  const selected=(after?ids:ids.slice(-25)).slice(0,10);
  const existingBucket=await server.storage.getBucket(bucket);if(existingBucket.error){const made=await server.storage.createBucket(bucket,{public:false,fileSizeLimit:15000000});if(made.error)throw Error('Private attachment storage unavailable')}
  for(const rawUid of selected){
   const uid=Number(rawUid);if(!Number.isSafeInteger(uid)||uid<1)throw Error('Invalid IMAP UID');phase='fetch';
   const envelope=await client.fetchOne(String(uid),{size:true},{uid:true});if(!envelope||envelope.size>20000000)throw Error('A message exceeds the intake size limit; manual review required');
   const raw=await client.fetchOne(String(uid),{source:true},{uid:true});if(!raw?.source)throw Error('Message source unavailable');
   phase='parse';const m=await simpleParser(raw.source,{skipHtmlToText:false,skipTextToHtml:true,skipImageLinks:true,maxHtmlLengthToParse:300000});
   const from=m.from?.value?.[0],sender=from?.address?.toLowerCase();if(!sender||/[\r\n]/.test(sender))throw Error('Message sender needs manual review');
   phase='classify';const flags=intakeFlags({mailbox,sender,replyTo:m.replyTo?.value?.[0]?.address,autoSubmitted:m.headers.get('auto-submitted'),precedence:m.headers.get('precedence'),subject:m.subject});
   phase='import';const id=await rpc('inbox_import_mailbox',{p_mailbox:mailbox,p_uid_validity:validity,p_uid:uid,p_sender:sender,p_name:from?.name||'',p_reply:m.replyTo?.value?.[0]?.address||null,p_subject:String(m.subject||'').slice(0,1000),p_body:String(m.text||'').slice(0,300000),p_message_id:m.messageId||null,p_received:(m.date||new Date()).toISOString(),p_flags:flags});
   await rpc('inbox_store_recipients',{p_id:id,p_to:addresses(m.to),p_cc:addresses(m.cc)});
   for(const a of m.attachments||[]){
    if(a.size>15000000)throw Error('Attachment requires manual review');
    const bytes=new Uint8Array(a.content),hash=Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',bytes))).map(x=>x.toString(16).padStart(2,'0')).join('');
    const name=String(a.filename||'attachment').slice(0,200),path=id+'/'+hash+'/'+name.replace(/[^\w.-]/g,'_');
    phase='attachment_upload';const stored=await server.storage.from(bucket).upload(path,bytes,{contentType:a.contentType||'application/octet-stream',upsert:true});if(stored.error)throw Error('Attachment storage unavailable');
    phase='attachment_index';await rpc('inbox_store_attachment',{p_message:id,p_name:name,p_mime:a.contentType||'application/octet-stream',p_bytes:bytes.byteLength,p_path:path,p_hash:hash});
   }
   highest=uid;phase='checkpoint';await rpc('inbox_mailbox_checkpoint',{p_mailbox:mailbox,p_validity:validity,p_uid:highest});count++;
  }
  phase='recipient_headers';for(const item of await rpc('inbox_mailbox_recipient_backfill',{p_mailbox:mailbox,p_validity:validity})){const raw=await client.fetchOne(String(item.uid),{headers:['To','Cc']},{uid:true});if(raw?.headers){const m=await simpleParser(raw.headers,{skipTextToHtml:true});await rpc('inbox_store_recipients',{p_id:item.id,p_to:addresses(m.to),p_cc:addresses(m.cc)})}}
  await rpc('inbox_mailbox_checkpoint',{p_mailbox:mailbox,p_validity:validity,p_uid:highest});
 }catch(error){let recorded=true;try{await rpc('inbox_mailbox_checkpoint',{p_mailbox:mailbox,p_validity:String(validity||''),p_uid:Number(highest)||0,p_error:'sync'})}catch{recorded=false}const e:any=Error('Mailbox sync needs attention; no email was sent');e.stage=(error as any)?.stage||phase;e.code=(error as any)?.code||'SYNC';e.checkpoint_recorded=recorded;throw e}
 finally{lock?.release();try{await client.logout()}catch{client.close()}}
 let drafts=0;if(Deno.env.get('OPENAI_API_KEY'))for(const id of await rpc('inbox_mailbox_ai_candidates',{p_mailbox:mailbox})){try{await ai(id);drafts++}catch{/* No source content or provider errors in logs. Draft remains unapproved. */}}
 return {imported:count,drafts,mailbox};
}
async function sendApproved(jobId:string,actor:string){
 const j=await rpc('inbox_claim_send',{p_id:jobId,p_actor:actor});let accepted=false,copy=false;
 try{
  const content=inboxMail(j.payload),profile=inboxProfile(j.payload.from);
  const composer=nodemailer.createTransport({streamTransport:true,buffer:true,newline:'windows'});
  const built=await composer.sendMail({from:profile.name+' <'+j.payload.from+'>',to:j.payload.to,cc:j.payload.cc||[],bcc:j.payload.bcc||[],...content,messageId:j.smtp_message_id,...(j.payload.in_reply_to?{inReplyTo:j.payload.in_reply_to,references:[j.payload.in_reply_to]}:{}),headers:{'X-Nexora-Approval':j.id,'X-Auto-Response-Suppress':'All'},attachments:inboxSignatureImage(j.payload)?[{filename:'jp-handtekening.png',content:Buffer.from(inboxSignatureImage(j.payload)!,'base64'),contentType:'image/png',contentDisposition:'inline',cid:'jp-handwritten@'+j.payload.from.split('@')[1]}]:[],disableFileAccess:true,disableUrlAccess:true});
  const recipients=inboxEnvelope(j.payload),wire=Buffer.from(inboxWithoutBcc(Buffer.from(built.message).toString('latin1')),'latin1');
  const transport=nodemailer.createTransport({host:'smtp.transip.email',port:465,secure:true,auth:{user:j.payload.from,pass:smtpPassword(j.payload.from)},logger:false,debug:false,connectionTimeout:10000,greetingTimeout:10000,socketTimeout:15000,tls:{minVersion:'TLSv1.2',rejectUnauthorized:true}});
  try{const sent=await transport.sendMail({envelope:{from:j.payload.from,to:recipients},raw:wire});if(sent.accepted?.length!==recipients.length||sent.rejected?.length)throw Error('Not all SMTP recipients accepted; do not retry automatically');accepted=true}finally{transport.close()}
  // Failure to save Sent must NEVER trigger a second SMTP transmission.
  const client=imap(j.payload.from);try{await client.connect();const boxes=await client.list(),sent=boxes.find((x:any)=>x.specialUse==='\\Sent');if(sent){await client.append(sent.path,Buffer.from(built.message),['\\Seen']);copy=true}}catch{/* Visible in audit; do not retry SMTP. */}finally{try{await client.logout()}catch{client.close()}}
  await rpc('inbox_finish_send',{p_id:j.id,p_lease:j.lease,p_sent:true,p_copy:copy});return {sent:true,sent_copy_saved:copy};
 }catch{
  await rpc('inbox_finish_send',{p_id:j.id,p_lease:j.lease,p_sent:accepted,p_copy:copy});
  if(accepted)return {sent:true,sent_copy_saved:copy};
  throw Error('Delivery uncertain; inspect Sent and SMTP delivery before any further action. No automatic retry.');
 }
}
Deno.serve(async req=>{
 const origin=req.headers.get('origin'),allowed=['https://nexint.eu','https://www.nexint.eu'];
 const headers={'Access-Control-Allow-Origin':origin&&allowed.includes(origin)?origin:allowed[0],'Access-Control-Allow-Headers':'authorization,apikey,content-type,x-client-info,x-portal-authorization','Access-Control-Allow-Methods':'POST,OPTIONS','Cache-Control':'no-store','Vary':'Origin'};
 const reply=(status:number,body:unknown)=>Response.json(body,{status,headers});
 if(origin&&!allowed.includes(origin))return reply(403,{error:'Origin not allowed'});if(req.method==='OPTIONS')return new Response(null,{status:204,headers});if(req.method!=='POST')return reply(405,{error:'POST required'});
 let b:any;try{const text=await req.text();if(text.length>22000)return reply(413,{error:'Too large'});b=JSON.parse(text)}catch{return reply(400,{error:'Invalid request'})}
 const mailbox=typeof b.mailbox==='string'?b.mailbox:INBOX_MAILBOX;try{inboxProfile(mailbox)}catch{return reply(400,{error:'Unknown mailbox'})}
 if(b.action==='sync'&&typeof b.worker_token==='string'){
  if(origin||b.worker_token.length>100||!await rpc('inbox_claim_mailbox_worker',{p_token:b.worker_token,p_mailbox:mailbox}))return reply(403,{error:'Worker token unavailable'});
  try{return reply(200,await sync(mailbox))}catch(e){return reply(502,{error:'Intake sync needs attention. No email was sent.',stage:(e as any).stage||'start',code:(e as any).code||'SYNC',checkpoint_recorded:(e as any).checkpoint_recorded??false})}
 }
 const jwt=req.headers.get('x-portal-authorization')?.replace(/^Bearer /i,'');if(!jwt)return reply(401,{error:'Sign in required'});
 const {data:{user},error}=await server.auth.getUser(jwt);if(error||!user)return reply(401,{error:'Sign in required'});
 const caller=createClient(url,anon,{global:{headers:{Authorization:'Bearer '+jwt}},auth:{persistSession:false}}),security=await caller.rpc('my_portal_security');
 if(security.error||!security.data?.active||!security.data?.allowed)return reply(403,{error:'Active account with MFA required'});
 const cfg=await rpc('inbox_mailbox_context',{p_mailbox:mailbox}),owner=cfg.approver===user.id&&security.data.admin;
 try{
  if(b.action==='health'){if(!owner)return reply(403,{error:'JP approval account required'});return reply(200,{mailbox,mail_configured:!!smtpPassword(mailbox),ai_configured:!!Deno.env.get('OPENAI_API_KEY'),sync_enabled:cfg.sync_enabled,send_enabled:cfg.send_enabled,approval_required:true,initial_scope:'Last 7 days, maximum 25 messages; inbox only'})}
  if(b.action==='attachment'){
   const path=checked(await caller.rpc('inbox_attachment_path',{p_attachment:b.id}));const file=await server.storage.from(bucket).createSignedUrl(path,60,{download:true});return reply(200,{url:checked(file).signedUrl});
  }
  if(b.action==='translate'){
   if(typeof b.id!=='string'||!['source','reply'].includes(b.kind)||!['nl','en','de','es','ar'].includes(b.language))return reply(400,{error:'Translation context required'});
   const record=checked(await caller.rpc('inbox_prepare_translation',{p_message:b.id,p_kind:b.kind,p_language:b.language,p_working:b.working||null,p_retry:b.retry===true}));
   if(record.state==='ready')return reply(200,{...record,sent:false});
   if(record.state!=='claimed')return reply(200,{state:record.state,sent:false});
   try{
    const key=Deno.env.get('OPENAI_API_KEY');if(!key)throw Error('AI unavailable');
    const response=await fetch('https://api.openai.com/v1/responses',{method:'POST',headers:{Authorization:'Bearer '+key,'Content-Type':'application/json'},body:JSON.stringify(inboxTranslationRequest(record,Deno.env.get('NEXORA_INBOX_AI_MODEL')||'gpt-6.2-sol')),signal:AbortSignal.timeout(45000),redirect:'error'});
    if(!response.ok)throw Error('Translation unavailable');const result=parseInboxTranslation(await response.json());
    await rpc('inbox_finish_translation',{p_id:record.id,p_lease:record.lease,p_result:result});return reply(200,{state:'ready',result,sent:false});
   }catch{await rpc('inbox_finish_translation',{p_id:record.id,p_lease:record.lease,p_result:null,p_error:true});return reply(502,{error:'Translation unavailable. Original and reply unchanged. Nothing sent.'})}
  }
  if(!owner)return reply(403,{error:'Only JP can process intake or approve replies'});
  if(['send','draft','rewrite'].includes(b.action)){const dossier=checked(await caller.rpc('inbox_message',{p_id:b.id}));if(dossier.message?.mailbox!==mailbox)return reply(409,{error:'Message belongs to a different mailbox'})}
  if(b.action==='rewrite'){
   const key=Deno.env.get('OPENAI_API_KEY');if(!key)return reply(503,{error:'AI not configured'});
   if(typeof b.request_id!=='string'||!/^[0-9a-f-]{36}$/i.test(b.request_id)||typeof b.id!=='string'||typeof b.instruction!=='string'||b.instruction.trim().length<1||b.instruction.length>2000||!Number.isInteger(b.revision))return reply(400,{error:'Current draft and instruction required'});
   const requested=checked(await caller.rpc('inbox_request_rewrite',{p_request:b.request_id,p_message:b.id,p_revision:b.revision,p_instruction:b.instruction,p_working:b.working}));
   if(requested.state==='ready')return reply(200,{rewrite:requested.id,result:requested.result,sent:false});
   if(requested.state!=='queued')return reply(409,{error:'Rewrite already processing or finished; check versions'});
   const record=await rpc('inbox_claim_rewrite',{p_id:requested.id,p_actor:user.id});
   try{
    const response=await fetch('https://api.openai.com/v1/responses',{method:'POST',headers:{Authorization:'Bearer '+key,'Content-Type':'application/json'},body:JSON.stringify(inboxRewriteRequest(record,Deno.env.get('NEXORA_INBOX_AI_MODEL')||'gpt-6.2-sol')),signal:AbortSignal.timeout(45000),redirect:'error'});
    if(!response.ok)throw Error('provider');const result=parseInboxRewrite(await response.json());
    await rpc('inbox_finish_rewrite',{p_id:record.id,p_lease:record.lease,p_result:result});
    return reply(200,{rewrite:record.id,result,sent:false,applied:false});
   }catch{
    await rpc('inbox_finish_rewrite',{p_id:record.id,p_lease:record.lease,p_result:null,p_error:'provider'});
    return reply(502,{error:'Rewrite unavailable. Your original draft is preserved. No email was sent.'});
   }
  }
  if(b.action==='sync')return reply(200,await sync(mailbox));
  if(b.action==='draft'){checked(await caller.rpc('inbox_message',{p_id:b.id}));await ai(b.id);return reply(200,{draft:true,sent:false})}
  if(b.action==='send'){
   if(b.confirm!==true||!Number.isInteger(b.revision))return reply(400,{error:'Explicit approval of the saved version required'});
   if(!smtpPassword(mailbox)||!cfg.send_enabled)return reply(409,{error:'Draft-only mode: sending disabled'});
   const job=checked(await caller.rpc('inbox_approve_send',{p_id:b.id,p_revision:b.revision,p_confirm:true}));return reply(200,await sendApproved(job.id,user.id));
  }
  return reply(400,{error:'Unknown action'});
 }catch{return reply(409,{error:b.action==='send'?'Sending not confirmed. Refresh the dossier and inspect delivery status before retrying.':'Action unavailable. Check configuration and refresh. No email was sent.'})}
});
