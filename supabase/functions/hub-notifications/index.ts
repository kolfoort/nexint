import {createClient} from 'https://esm.sh/@supabase/supabase-js@2.102.0';
import webpush from 'npm:web-push@3.6.7';
const db=createClient(Deno.env.get('SUPABASE_URL')!,Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,{auth:{persistSession:false}});
async function rpc(name:string,args:Record<string,unknown>={}){const r=await db.rpc(name,args);if(r.error)throw Error('Notification storage unavailable');return r.data;}
function safeEndpoint(endpoint:string){try{const u=new URL(endpoint);return u.protocol==='https:'&&!u.username&&!u.password&&!u.port&&(u.hostname==='fcm.googleapis.com'||u.hostname==='push.apple.com'||u.hostname.endsWith('.push.apple.com')||u.hostname==='push.services.mozilla.com'||u.hostname.endsWith('.push.services.mozilla.com'));}catch{return false;}}
const messages:Record<string,Record<string,string>>={en:{mail:'A new email is available.',quote:'A new commercial enquiry is available.',access:'A new access request is available.',upload:'A new document has been uploaded.',agreement:'An agreement needs your attention.'},nl:{mail:'Er is een nieuwe e-mail.',quote:'Er is een nieuwe commerciële aanvraag.',access:'Er is een nieuwe toegangsaanvraag.',upload:'Er is een nieuw document geüpload.',agreement:'Een overeenkomst vraagt je aandacht.'},de:{mail:'Eine neue E-Mail ist eingegangen.',quote:'Eine neue Geschäftsanfrage liegt vor.',access:'Eine neue Zugangsanfrage liegt vor.',upload:'Ein neues Dokument wurde hochgeladen.',agreement:'Eine Vereinbarung erfordert Ihre Aufmerksamkeit.'}};
Deno.serve(async(req:Request)=>{
 if(req.method!=='POST')return new Response('Method not allowed',{status:405});
 try{
  let cfg=await rpc('hub_push_worker_config');
  if(req.headers.get('x-hub-worker')!==cfg.token)return new Response('Unauthorized',{status:401});
  if(!cfg.vapid)cfg=await rpc('hub_push_worker_config',{p_keys:webpush.generateVAPIDKeys()});
  const jobs=await rpc('hub_push_claim');let delivered=0;
  await Promise.all(jobs.map(async(job:any)=>{
   let status=400;
   if(safeEndpoint(job.subscription.endpoint)&&['https://nexint.eu','https://hub.nexint.eu'].includes(job.origin)){
    const path=job.kind==='mail'?'#crm/inbox?notification='+encodeURIComponent(job.event_id):job.kind==='agreement'?'#agreements':job.kind==='access'?'#module/document-admin.html':job.kind==='quote'?'#module/quote-requests.html':'#documents';
    const payload={title:'Nexora Hub',body:(messages[job.language]||messages.en)[job.kind]||'New activity in Nexora Hub.',url:job.origin+'/workspace.html'+path,unread:job.unread};
    try{const r=await webpush.sendNotification(job.subscription,JSON.stringify(payload),{vapidDetails:{subject:'mailto:info@nexint.eu',...cfg.vapid},TTL:300,urgency:'normal',timeout:10000});status=r.statusCode;delivered++;}catch(e){status=Number(e.statusCode)||503;}
   }
   await rpc('hub_push_finish',{p_id:job.id,p_lease:job.lease,p_status:status});
  }));
  return Response.json({processed:jobs.length,delivered});
 }catch{return Response.json({error:'Notification delivery unavailable'},{status:503});}
});
